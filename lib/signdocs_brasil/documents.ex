defmodule SignDocsBrasil.Documents do
  @moduledoc """
  Envio do documento de uma transação: inline em base64 (`upload/4`) ou, para
  arquivos grandes (> 5 MB), pelo fluxo pré-assinado `presign/4` →
  `put_presigned/4` → `confirm/4`.
  """

  use SignDocsBrasil.Resource

  @doc """
  Envia o documento em base64 (`POST /v1/transactions/{id}/document`).

  `params`: `%{content: Base.encode64(pdf), filename: "contrato.pdf"}`.
  """
  @spec upload(Client.t(), String.t(), map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def upload(client, transaction_id, params, opts \\ []) when is_map(params) do
    HTTP.request(client, :post, "/v1/transactions/#{HTTP.seg(transaction_id)}/document",
      json: params,
      opts: opts
    )
  end

  @doc """
  Pede uma URL pré-assinada (`POST /v1/transactions/{id}/document/presign`).

  `params`: `%{contentType: "application/pdf", filename: "contrato.pdf"}`.
  Devolve `uploadUrl`, `uploadToken`, `contentType`, `expiresIn`...
  """
  @spec presign(Client.t(), String.t(), map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def presign(client, transaction_id, params, opts \\ []) when is_map(params) do
    HTTP.request(client, :post, "/v1/transactions/#{HTTP.seg(transaction_id)}/document/presign",
      json: params,
      opts: opts
    )
  end

  @doc """
  Envia os bytes do arquivo para a `uploadUrl` devolvida por `presign/4`
  (HTTP `PUT`, com o `contentType` da resposta, sem o token da API).
  """
  @spec put_presigned(Client.t(), map(), iodata(), keyword()) :: :ok | {:error, Error.t()}
  def put_presigned(client, %{"uploadUrl" => url} = presign, data, opts \\ []) do
    headers = [{"content-type", presign["contentType"] || "application/octet-stream"}]

    case HTTP.raw_request(client, :put, url,
           body: data,
           headers: headers,
           timeout: Keyword.get(opts, :timeout)
         ) do
      {:ok, %{status: status}} when status in 200..299 -> :ok
      {:ok, %{status: status, body: body}} -> {:error, Error.from_response(status, body)}
      {:error, _} = err -> err
    end
  end

  @doc """
  Confirma o upload pré-assinado (`POST /v1/transactions/{id}/document/confirm`).
  `upload_token` é o `uploadToken` de `presign/4`.
  """
  @spec confirm(Client.t(), String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def confirm(client, transaction_id, upload_token, opts \\ []) when is_binary(upload_token) do
    HTTP.request(client, :post, "/v1/transactions/#{HTTP.seg(transaction_id)}/document/confirm",
      json: %{uploadToken: upload_token},
      opts: opts
    )
  end

  defbang(:upload, 4, 1)
  defbang(:presign, 4, 1)
  defbang(:confirm, 4, 1)
end
