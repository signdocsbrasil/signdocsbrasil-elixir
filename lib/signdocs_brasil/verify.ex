defmodule SignDocsBrasil.Verify do
  @moduledoc """
  Verificação de evidências e documentos.

  `evidence/3`, `downloads/3` e `envelope/3` são rotas públicas: não enviam
  token. `document/3` exige o escopo `verification:write` (inclua em `:scopes`
  ao criar o cliente).
  """

  use SignDocsBrasil.Resource

  @doc "Verifica uma evidência pelo `evidenceId` (`GET /v1/verify/{evidenceId}`). Pública."
  @spec evidence(Client.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def evidence(client, evidence_id, opts \\ []) do
    HTTP.request(client, :get, "/v1/verify/#{HTTP.seg(evidence_id)}", auth: false, opts: opts)
  end

  @doc """
  URLs de download dos artefatos da evidência
  (`GET /v1/verify/{evidenceId}/downloads`). Pública.
  """
  @spec downloads(Client.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def downloads(client, evidence_id, opts \\ []) do
    HTTP.request(client, :get, "/v1/verify/#{HTTP.seg(evidence_id)}/downloads",
      auth: false,
      opts: opts
    )
  end

  @doc "Verifica um envelope (`GET /v1/verify/envelope/{envelopeId}`). Pública."
  @spec envelope(Client.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def envelope(client, envelope_id, opts \\ []) do
    HTTP.request(client, :get, "/v1/verify/envelope/#{HTTP.seg(envelope_id)}",
      auth: false,
      opts: opts
    )
  end

  @doc """
  Informa se um PDF contém assinaturas e, com `validate: true`, se são válidas
  na ICP-Brasil (`POST /v1/verify/document`).

  `params`: `%{content: base64}` mais, opcionalmente, `filename`, `validate`,
  `checkRevocation` e `signerCpf` (exige `validate: true`). Idempotente; a
  chave precisa ser UUID v4 ou v7 (o padrão gerado é v4). Use como chave apenas
  um UUID aleatório, nunca dado pessoal.
  """
  @spec document(Client.t(), map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def document(client, params, opts \\ []) when is_map(params) do
    HTTP.request(client, :post, "/v1/verify/document", json: params, idempotent: true, opts: opts)
  end

  defbang(:evidence, 3, 1)
  defbang(:downloads, 3, 1)
  defbang(:envelope, 3, 1)
  defbang(:document, 3, 1)
end
