defmodule SignDocsBrasil.Transactions do
  @moduledoc """
  API de transações: controle etapa a etapa da assinatura. Para o caso comum
  prefira `SignDocsBrasil.SigningSessions`.
  """

  use SignDocsBrasil.Resource

  @doc """
  Cria uma transação (`POST /v1/transactions`). Idempotente.

  Obrigatórios: `purpose`, `policy` e `signer`. O documento pode ir inline em
  `document` ou depois, via `SignDocsBrasil.Documents`.
  """
  @spec create(Client.t(), map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def create(client, params, opts \\ []) when is_map(params) do
    HTTP.request(client, :post, "/v1/transactions", json: params, idempotent: true, opts: opts)
  end

  @doc "Detalhes da transação (`GET /v1/transactions/{id}`)."
  @spec get(Client.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get(client, transaction_id, opts \\ []) do
    HTTP.request(client, :get, "/v1/transactions/#{HTTP.seg(transaction_id)}", opts: opts)
  end

  @list_filters [
    :status,
    :userExternalId,
    :documentGroupId,
    :startDate,
    :endDate,
    :limit,
    :nextToken
  ]

  @doc """
  Lista transações (`GET /v1/transactions`).

  Filtros (opções): `:status`, `:userExternalId`, `:documentGroupId`,
  `:startDate`, `:endDate` (ISO 8601), `:limit` (1-100) e `:nextToken`.
  """
  @spec list(Client.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def list(client, opts \\ []) do
    query = for k <- @list_filters, do: {k, Keyword.get(opts, k)}
    HTTP.request(client, :get, "/v1/transactions", query: query, opts: opts)
  end

  @doc """
  `Stream` preguiçoso com todas as transações (segue `nextToken`). Aceita os
  filtros de `list/2`. Levanta `SignDocsBrasil.Error` se uma página falhar.
  """
  @spec stream(Client.t(), keyword()) :: Enumerable.t()
  def stream(client, opts \\ []) do
    SignDocsBrasil.Pagination.stream(
      fn token -> list(client, Keyword.put(opts, :nextToken, token)) end,
      "transactions",
      "nextToken",
      Keyword.get(opts, :nextToken)
    )
  end

  @doc "Cancela uma transação não finalizada (`DELETE /v1/transactions/{id}`)."
  @spec cancel(Client.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def cancel(client, transaction_id, opts \\ []) do
    HTTP.request(client, :delete, "/v1/transactions/#{HTTP.seg(transaction_id)}", opts: opts)
  end

  @doc """
  Finaliza a transação e gera o pacote de evidências
  (`POST /v1/transactions/{id}/finalize`). Devolve o `evidenceId`.
  """
  @spec finalize(Client.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def finalize(client, transaction_id, opts \\ []) do
    HTTP.request(client, :post, "/v1/transactions/#{HTTP.seg(transaction_id)}/finalize",
      opts: opts
    )
  end

  @doc """
  URLs pré-assinadas do documento original e do assinado
  (`GET /v1/transactions/{id}/download`): `originalUrl`, `signedUrl` e, para
  documentos não PDF, `signatureUrl` (`.p7s`). Expiram em `expiresIn` segundos.
  Baixe com qualquer cliente HTTP, sem o token da API.
  """
  @spec download(Client.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def download(client, transaction_id, opts \\ []) do
    HTTP.request(client, :get, "/v1/transactions/#{HTTP.seg(transaction_id)}/download",
      opts: opts
    )
  end

  @doc "Pacote de evidências da transação (`GET /v1/transactions/{id}/evidence`)."
  @spec evidence(Client.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def evidence(client, transaction_id, opts \\ []) do
    HTTP.request(client, :get, "/v1/transactions/#{HTTP.seg(transaction_id)}/evidence",
      opts: opts
    )
  end

  defbang(:create, 3, 1)
  defbang(:get, 3, 1)
  defbang(:list, 2, 1)
  defbang(:cancel, 3, 1)
  defbang(:finalize, 3, 1)
  defbang(:download, 3, 1)
  defbang(:evidence, 3, 1)
end
