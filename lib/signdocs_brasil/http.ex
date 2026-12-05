defmodule SignDocsBrasil.HTTP do
  @moduledoc false
  # Camada HTTP interna: autenticação Bearer, idempotência, novas tentativas
  # com backoff exponencial + jitter, renovação do token em 401 e conversão de
  # respostas de erro em %SignDocsBrasil.Error{}.

  alias SignDocsBrasil.{Auth, Client, Error, UUID}

  @retry_statuses [429, 502, 503, 504]
  @safe_methods [:get, :head, :put, :delete, :options]

  @type result :: {:ok, term()} | {:error, Error.t()}

  @doc """
  Requisição completa à API.

  Opções internas (definidas pelos recursos):
    * `:json` - corpo JSON.
    * `:query` - parâmetros de query (valores `nil` são omitidos).
    * `:auth` - `false` para rotas públicas (padrão `true`).
    * `:idempotent` - `true` quando a rota aceita `X-Idempotency-Key`; uma
      chave UUID v4 é gerada se o chamador não passar `:idempotency_key`.
    * `:opts` - opções do chamador (`:idempotency_key`, `:timeout`).
  """
  @spec request(Client.t(), atom(), String.t(), keyword()) :: result()
  def request(%Client{} = client, method, path, opts \\ []) do
    user_opts = Keyword.get(opts, :opts, [])

    headers =
      if Keyword.get(opts, :idempotent, false) do
        key = Keyword.get(user_opts, :idempotency_key) || UUID.v4()
        [{"x-idempotency-key", key}]
      else
        []
      end

    retry_allowed? = method in @safe_methods or headers != []

    req_opts =
      [headers: headers, timeout: Keyword.get(user_opts, :timeout)]
      |> put_if(:json, Keyword.get(opts, :json))
      |> put_if(:params, clean_query(Keyword.get(opts, :query)))

    state = %{
      client: client,
      method: method,
      path: path,
      req_opts: req_opts,
      auth?: Keyword.get(opts, :auth, true),
      retry_allowed?: retry_allowed?,
      refreshed?: false,
      attempt: 0,
      slept: 0
    }

    loop(state)
  end

  defp loop(state) do
    case send_once(state) do
      {:ok, %{status: 401}} when state.auth? and not state.refreshed? ->
        Auth.invalidate(state.client)
        loop(%{state | refreshed?: true})

      {:ok, %{status: 204}} ->
        {:ok, nil}

      {:ok, %{status: status, body: body}} when status in 200..299 ->
        {:ok, body}

      {:ok, %{status: status, body: body, headers: headers}} ->
        handle_error_status(state, Error.from_response(status, body, retry_after(headers)))

      {:error, %Error{} = err} ->
        handle_failure(state, err)
    end
  end

  defp handle_error_status(state, %Error{status: status} = err) do
    # 429 sempre pode ser repetido: a API recusa antes de gravar qualquer coisa.
    if status in @retry_statuses and (state.retry_allowed? or err.retryable or status == 429),
      do: maybe_retry(state, err, err.retry_after),
      else: {:error, err}
  end

  defp handle_failure(%{retry_allowed?: true} = state, %Error{kind: kind} = err)
       when kind in [:transport, :timeout],
       do: maybe_retry(state, err, nil)

  defp handle_failure(_state, err), do: {:error, err}

  defp maybe_retry(%{client: client} = state, err, retry_after) do
    delay = delay_ms(client, state.attempt, retry_after)

    if state.attempt < client.max_retries and state.slept + delay <= client.max_retry_duration do
      client.sleep_fun.(delay)
      loop(%{state | attempt: state.attempt + 1, slept: state.slept + delay})
    else
      {:error, err}
    end
  end

  @doc false
  def delay_ms(_client, _attempt, retry_after) when is_integer(retry_after),
    do: retry_after * 1000

  def delay_ms(%Client{} = c, attempt, nil) do
    jitter = if c.retry_base_delay > 0, do: :rand.uniform(c.retry_base_delay + 1) - 1, else: 0
    min(c.retry_base_delay * Integer.pow(2, attempt) + jitter, c.max_retry_delay)
  end

  defp send_once(%{auth?: true} = state) do
    with {:ok, token} <- Auth.access_token(state.client) do
      opts =
        Keyword.update!(state.req_opts, :headers, &[{"authorization", "Bearer " <> token} | &1])

      raw_request(state.client, state.method, state.path, opts)
    end
  end

  defp send_once(state), do: raw_request(state.client, state.method, state.path, state.req_opts)

  @doc """
  Uma única requisição HTTP, sem autenticação nem novas tentativas. `path`
  pode ser uma URL absoluta (ex.: URL pré-assinada do S3).
  """
  @spec raw_request(Client.t(), atom(), String.t(), keyword()) ::
          {:ok, %{status: integer(), headers: map(), body: term()}} | {:error, Error.t()}
  def raw_request(%Client{} = client, method, path, opts \\ []) do
    {timeout, opts} = Keyword.pop(opts, :timeout)
    {headers, opts} = Keyword.pop(opts, :headers, [])
    {decode?, opts} = Keyword.pop(opts, :decode, true)

    target =
      if String.starts_with?(path, ["http://", "https://"]),
        do: [url: path],
        else: [base_url: client.base_url, url: path]

    req =
      Req.new(
        [
          method: method,
          headers:
            [{"user-agent", SignDocsBrasil.user_agent()}, {"accept", "application/json"}] ++
              headers,
          receive_timeout: timeout || client.timeout,
          connect_options: [timeout: client.connect_timeout],
          retry: false,
          redirect: false,
          decode_body: false
        ] ++ target ++ opts
      )
      |> Req.merge(client.req_options)

    case Req.request(req) do
      {:ok, %Req.Response{status: status, headers: resp_headers, body: body}} ->
        body = if decode?, do: decode(resp_headers, body), else: body
        {:ok, %{status: status, headers: resp_headers, body: body}}

      {:error, exception} ->
        {:error, transport_error(exception)}
    end
  end

  defp transport_error(%{reason: :timeout} = e),
    do: %Error{kind: :timeout, reason: :timeout, message: "timeout: " <> Exception.message(e)}

  defp transport_error(e) when is_exception(e),
    do: %Error{kind: :transport, reason: Map.get(e, :reason, e), message: Exception.message(e)}

  defp transport_error(other), do: %Error{kind: :transport, reason: other}

  defp decode(headers, body) when is_binary(body) and body != "" do
    if json?(headers) do
      case Jason.decode(body) do
        {:ok, decoded} -> decoded
        {:error, _} -> body
      end
    else
      body
    end
  end

  defp decode(_headers, body), do: body

  defp json?(headers) do
    headers
    |> header_values("content-type")
    |> Enum.any?(&String.contains?(&1, "json"))
  end

  @doc false
  @spec retry_after(map() | list()) :: non_neg_integer() | nil
  def retry_after(headers) do
    case header_values(headers, "retry-after") do
      [value | _] ->
        case Integer.parse(String.trim(value)) do
          {n, ""} when n >= 0 -> n
          _ -> nil
        end

      [] ->
        nil
    end
  end

  defp header_values(headers, name) when is_map(headers) do
    Enum.flat_map(headers, fn {k, v} ->
      if String.downcase(k) == name, do: List.wrap(v), else: []
    end)
  end

  defp header_values(headers, name) when is_list(headers) do
    for {k, v} <- headers, String.downcase(k) == name, do: v
  end

  @doc "Codifica um identificador para uso seguro como segmento de path."
  @spec seg(String.t()) :: String.t()
  def seg(id) when is_binary(id) and id != "", do: URI.encode(id, &URI.char_unreserved?/1)

  def seg(id), do: raise(ArgumentError, "identificador inválido: #{inspect(id)}")

  defp clean_query(nil), do: nil

  defp clean_query(query) do
    case for({k, v} <- query, not is_nil(v), do: {to_string(k), to_string(v)}) do
      [] -> nil
      list -> list
    end
  end

  defp put_if(opts, _key, nil), do: opts
  defp put_if(opts, key, value), do: Keyword.put(opts, key, value)
end
