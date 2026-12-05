defmodule SignDocsBrasil.Envelopes do
  @moduledoc """
  Envelopes: vários signatários sobre o mesmo documento, em modo `PARALLEL`
  ou `SEQUENTIAL`.

  Fluxo: `create/3` com `totalSigners` e o documento, depois um
  `add_session/4` por signatário (`signerIndex` de 1 a `totalSigners`). Cada
  `add_session/4` devolve `url` + `clientSecret` daquele signatário, que são a
  credencial dele: não registre em log nem mostre a outra pessoa.
  """

  use SignDocsBrasil.Resource

  @doc """
  Cria um envelope (`POST /v1/envelopes`). Idempotente.

  Obrigatórios: `signingMode` (`"PARALLEL"` | `"SEQUENTIAL"`), `totalSigners`
  e `document` (`%{content: base64, filename: ...}`). Com `owner`, cada
  signatário recebe o convite por e-mail da SignDocs.
  """
  @spec create(Client.t(), map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def create(client, params, opts \\ []) when is_map(params) do
    HTTP.request(client, :post, "/v1/envelopes", json: params, idempotent: true, opts: opts)
  end

  @doc """
  Adiciona um signatário (`POST /v1/envelopes/{id}/sessions`).

  Obrigatórios: `signer`, `policy` e `signerIndex`. Idempotente, e a chave
  deve ser **diferente para cada signatário**: a API guarda a resposta por
  chave + path, e todos os signatários do envelope compartilham o path. O
  padrão (uma chave nova por chamada) já faz isso; se passar
  `:idempotency_key`, derive-a do signatário.
  """
  @spec add_session(Client.t(), String.t(), map(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def add_session(client, envelope_id, params, opts \\ []) when is_map(params) do
    HTTP.request(client, :post, "/v1/envelopes/#{HTTP.seg(envelope_id)}/sessions",
      json: params,
      idempotent: true,
      opts: opts
    )
  end

  @doc "Detalhes do envelope e resumo das sessões (`GET /v1/envelopes/{id}`)."
  @spec get(Client.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get(client, envelope_id, opts \\ []) do
    HTTP.request(client, :get, "/v1/envelopes/#{HTTP.seg(envelope_id)}", opts: opts)
  end

  @doc """
  Cancela o envelope e as sessões pendentes (`POST /v1/envelopes/{id}/cancel`).
  Assinaturas já concluídas são preservadas (`preservedSignedCount`).
  Repetir devolve `alreadyCancelled: true`.
  """
  @spec cancel(Client.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def cancel(client, envelope_id, opts \\ []) do
    HTTP.request(client, :post, "/v1/envelopes/#{HTTP.seg(envelope_id)}/cancel", opts: opts)
  end

  @doc """
  Gera (ou recupera) o PDF com o carimbo combinado de todas as assinaturas
  (`POST /v1/envelopes/{id}/combined-stamp`). Devolve `downloadUrl` (expira em
  `expiresIn` segundos).
  """
  @spec combined_stamp(Client.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def combined_stamp(client, envelope_id, opts \\ []) do
    HTTP.request(client, :post, "/v1/envelopes/#{HTTP.seg(envelope_id)}/combined-stamp",
      opts: opts
    )
  end

  defbang(:create, 3, 1)
  defbang(:add_session, 4, 1)
  defbang(:get, 3, 1)
  defbang(:cancel, 3, 1)
  defbang(:combined_stamp, 3, 1)
end
