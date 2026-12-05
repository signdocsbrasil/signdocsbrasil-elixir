defmodule SignDocsBrasil.SigningSessions do
  @moduledoc """
  Sessões de assinatura (Assinatura Expressa): uma chamada cria transação,
  etapas, documento e link de assinatura.

  > #### Credencial do signatário {: .warning}
  >
  > A resposta de `create/3` (e de `link/3`, `resend_invite/4` e
  > `SignDocsBrasil.Envelopes.add_session/4`) traz `url` e `clientSecret`. Juntos
  > (`{url}?cs={clientSecret}`, veja `signing_url/1`) eles **são a credencial do
  > signatário**: quem tiver o link assina no lugar dele. Entregue somente ao
  > signatário, nunca registre em log, nunca exiba a outra pessoa.

  Com `owner` na criação, a própria SignDocs envia o convite por e-mail para
  `signer.email` (quando diferente de `owner.email`) e avisa o solicitante a
  cada assinatura concluída. Sem `owner`, nenhum e-mail é enviado: você entrega
  o link pelos seus canais.
  """

  use SignDocsBrasil.Resource

  @terminal ~w(COMPLETED CANCELLED EXPIRED FAILED)

  @doc """
  Cria uma sessão (`POST /v1/signing-sessions`). Idempotente: envia
  `X-Idempotency-Key` (gerada se `:idempotency_key` não for passada).

  Campos obrigatórios: `purpose`, `policy` (`%{profile: ...}`) e `signer`
  (`name`, `userExternalId` e `cpf` ou `cnpj`).
  """
  @spec create(Client.t(), map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def create(client, params, opts \\ []) when is_map(params) do
    HTTP.request(client, :post, "/v1/signing-sessions",
      json: params,
      idempotent: true,
      opts: opts
    )
  end

  @doc "Status atual da sessão (`GET /v1/signing-sessions/{id}/status`)."
  @spec status(Client.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def status(client, session_id, opts \\ []) do
    HTTP.request(client, :get, "/v1/signing-sessions/#{HTTP.seg(session_id)}/status", opts: opts)
  end

  @doc """
  Dados completos da sessão (`GET /v1/signing-sessions/{id}`), os mesmos que a
  tela de assinatura usa.
  """
  @spec get(Client.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get(client, session_id, opts \\ []) do
    HTTP.request(client, :get, "/v1/signing-sessions/#{HTTP.seg(session_id)}", opts: opts)
  end

  @doc """
  Lista sessões por status (`GET /v1/signing-sessions`).

  Opções: `:status` (padrão `"ACTIVE"`; a API exige um), `:limit` (1-100),
  `:cursor` (o `nextCursor` da página anterior) e `:timeout`. Para percorrer
  todas as páginas use `stream/2`.
  """
  @spec list(Client.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def list(client, opts \\ []) do
    query = [
      status: Keyword.get(opts, :status, "ACTIVE"),
      limit: Keyword.get(opts, :limit),
      cursor: Keyword.get(opts, :cursor)
    ]

    HTTP.request(client, :get, "/v1/signing-sessions", query: query, opts: opts)
  end

  @doc """
  `Stream` preguiçoso com todas as sessões (segue `nextCursor`). Aceita as
  mesmas opções de `list/2`. Levanta `SignDocsBrasil.Error` se uma página falhar.
  """
  @spec stream(Client.t(), keyword()) :: Enumerable.t()
  def stream(client, opts \\ []) do
    SignDocsBrasil.Pagination.stream(
      fn cursor -> list(client, Keyword.put(opts, :cursor, cursor)) end,
      "sessions",
      "nextCursor",
      Keyword.get(opts, :cursor)
    )
  end

  @doc "Cancela uma sessão ativa (`POST /v1/signing-sessions/{id}/cancel`)."
  @spec cancel(Client.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def cancel(client, session_id, opts \\ []) do
    HTTP.request(client, :post, "/v1/signing-sessions/#{HTTP.seg(session_id)}/cancel", opts: opts)
  end

  @doc """
  Reenvia o convite de uma sessão `ACTIVE`
  (`POST /v1/signing-sessions/{id}/resend-invite`).

  `params` é opcional: `%{deliverVia: ["email", "whatsapp"]}`; vazio reenvia
  pelos canais gravados na criação. A API gera um link novo e limita a um
  reenvio por minuto por sessão (`409` antes disso). Idempotente: use uma chave
  nova para cada reenvio pretendido (o padrão gera uma por chamada).
  """
  @spec resend_invite(Client.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def resend_invite(client, session_id, params \\ %{}, opts \\ []) when is_map(params) do
    HTTP.request(client, :post, "/v1/signing-sessions/#{HTTP.seg(session_id)}/resend-invite",
      json: params,
      idempotent: true,
      opts: opts
    )
  end

  @doc """
  Emite um link de assinatura novo para uma sessão `ACTIVE`
  (`POST /v1/signing-sessions/{id}/link`), sem consumir cota.

  Autoriza o **tenant**, não o usuário final: se vários usuários seus
  compartilham o tenant, confirme antes que quem pede o link é o signatário.
  """
  @spec link(Client.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def link(client, session_id, opts \\ []) do
    HTTP.request(client, :post, "/v1/signing-sessions/#{HTTP.seg(session_id)}/link", opts: opts)
  end

  @doc """
  Consulta o status a cada `:poll_interval` ms (padrão `3_000`) até a sessão
  sair de `ACTIVE` ou passar `:timeout` ms (padrão `300_000`).

  Devolve `{:ok, status}` com o último status (`COMPLETED`, `CANCELLED`,
  `EXPIRED` ou `FAILED`), `{:error, %Error{kind: :timeout}}` se o prazo acabar,
  ou o erro da consulta. Em produção prefira webhooks (`SIGNING_SESSION.*`).
  """
  @spec wait_for_completion(Client.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def wait_for_completion(client, session_id, opts \\ []) do
    interval = Keyword.get(opts, :poll_interval, 3_000)
    deadline = System.monotonic_time(:millisecond) + Keyword.get(opts, :timeout, 300_000)
    poll(client, session_id, interval, deadline)
  end

  defp poll(client, session_id, interval, deadline) do
    case status(client, session_id) do
      {:ok, %{"status" => s} = result} when s in @terminal ->
        {:ok, result}

      {:ok, _active} ->
        remaining = deadline - System.monotonic_time(:millisecond)

        if remaining <= 0 do
          {:error,
           %Error{
             kind: :timeout,
             reason: :wait_for_completion,
             message: "a sessão #{session_id} não terminou dentro do prazo"
           }}
        else
          client.sleep_fun.(min(interval, remaining))
          poll(client, session_id, interval, deadline)
        end

      {:error, _} = err ->
        err
    end
  end

  @doc """
  Monta o link entregue ao signatário: `{url}?cs={clientSecret}` (a `url`
  sozinha não abre). Aceita a resposta de `create/3`, `link/3`,
  `resend_invite/4` ou `SignDocsBrasil.Envelopes.add_session/4`.

  O resultado é uma credencial: não registre em log.
  """
  @spec signing_url(map()) :: String.t()
  def signing_url(%{"url" => url, "clientSecret" => cs}) when is_binary(url) and is_binary(cs) do
    url
    |> URI.parse()
    |> URI.append_query(URI.encode_query(%{"cs" => cs}))
    |> URI.to_string()
  end

  defbang(:create, 3, 1)
  defbang(:status, 3, 1)
  defbang(:get, 3, 1)
  defbang(:list, 2, 1)
  defbang(:cancel, 3, 1)
  defbang(:resend_invite, 4, 2)
  defbang(:link, 3, 1)
  defbang(:wait_for_completion, 3, 1)
end
