defmodule SignDocsBrasil.Webhook do
  @moduledoc """
  Verificação da assinatura das entregas de webhook.

  Cada entrega traz os cabeçalhos `X-SignDocs-Signature` (HMAC-SHA256 em hexadecimal
  minúsculo) e `X-SignDocs-Timestamp` (segundos Unix). A entrada assinada é
  `"{timestamp}.{corpo bruto}"` e a chave é o `secret` devolvido no cadastro
  do webhook. Entregas com timestamp fora da tolerância (padrão 300 s) são
  recusadas, o que impede a reapresentação de entregas antigas.

  **Use o corpo bruto**, exatamente como chegou: decodificar e recodificar o
  JSON muda os bytes e invalida a assinatura.

  ## Exemplo com Plug (sem dependência do SDK em Plug)

  O `Plug.Parsers` consome o corpo; guarde a cópia bruta com um `:body_reader`:

      # endpoint.ex / router
      plug Plug.Parsers,
        parsers: [:json],
        json_decoder: Jason,
        body_reader: {MyAppWeb.CacheBodyReader, :read_body, []}

      defmodule MyAppWeb.CacheBodyReader do
        def read_body(conn, opts) do
          {:ok, body, conn} = Plug.Conn.read_body(conn, opts)
          {:ok, body, Plug.Conn.assign(conn, :raw_body, body)}
        end
      end

      # controller
      def signdocs(conn, params) do
        [signature] = Plug.Conn.get_req_header(conn, "x-signdocs-signature")
        [timestamp] = Plug.Conn.get_req_header(conn, "x-signdocs-timestamp")
        secret = Application.fetch_env!(:my_app, :signdocs_webhook_secret)

        if SignDocsBrasil.Webhook.verify(conn.assigns.raw_body, signature, timestamp, secret) do
          # processe params["eventType"] de forma idempotente (use params["id"])
          send_resp(conn, 200, "ok")
        else
          send_resp(conn, 401, "assinatura inválida")
        end
      end
  """

  @default_tolerance 300

  @doc """
  Devolve `true` se a assinatura confere e o timestamp está dentro da
  tolerância; `false` em qualquer outro caso (inclusive cabeçalhos ausentes
  ou malformados).

  Opções:
    * `:tolerance` - idade máxima do timestamp, em segundos (padrão `300`).
    * `:now` - "agora" em segundos Unix (útil em testes).

  A comparação é feita em tempo constante (`:crypto.hash_equals/2`).
  """
  @spec verify(binary(), binary() | nil, binary() | integer() | nil, binary(), keyword()) ::
          boolean()
  def verify(body, signature, timestamp, secret, opts \\ [])

  def verify(body, signature, timestamp, secret, opts)
      when is_binary(body) and is_binary(signature) and is_binary(secret) do
    tolerance = Keyword.get(opts, :tolerance, @default_tolerance)
    now = Keyword.get_lazy(opts, :now, fn -> System.system_time(:second) end)

    with {:ok, ts} <- parse_timestamp(timestamp),
         true <- abs(now - ts) <= tolerance do
      expected = sign(body, ts, secret)
      byte_size(expected) == byte_size(signature) and :crypto.hash_equals(expected, signature)
    else
      _ -> false
    end
  end

  def verify(_body, _signature, _timestamp, _secret, _opts), do: false

  @doc """
  Calcula a assinatura hexadecimal de `body` para `timestamp`. Útil para
  testes da sua própria rota de webhook.
  """
  @spec sign(binary(), integer() | binary(), binary()) :: String.t()
  def sign(body, timestamp, secret) do
    :crypto.mac(:hmac, :sha256, secret, "#{timestamp}.#{body}")
    |> Base.encode16(case: :lower)
  end

  defp parse_timestamp(ts) when is_integer(ts), do: {:ok, ts}

  defp parse_timestamp(ts) when is_binary(ts) do
    case Integer.parse(String.trim(ts)) do
      {n, ""} -> {:ok, n}
      _ -> :error
    end
  end

  defp parse_timestamp(_), do: :error
end
