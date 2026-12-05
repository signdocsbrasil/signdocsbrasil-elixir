defmodule SignDocsBrasil.Webhooks do
  @moduledoc """
  Cadastro de webhooks. Para validar as entregas recebidas, veja
  `SignDocsBrasil.Webhook.verify/5`.

  `create/3` não é repetido automaticamente em erros transitórios: a rota não
  aceita `X-Idempotency-Key`, e repetir poderia cadastrar o webhook duas vezes.
  """

  use SignDocsBrasil.Resource

  @doc """
  Cadastra um webhook (`POST /v1/webhooks`).

  `params`: `%{url: "https://...", events: ["SIGNING_SESSION.COMPLETED", ...]}`.
  A resposta traz `secret`, devolvido **uma única vez**: guarde-o num cofre
  de segredos; ele valida as entregas.
  """
  @spec create(Client.t(), map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def create(client, params, opts \\ []) when is_map(params) do
    HTTP.request(client, :post, "/v1/webhooks", json: params, opts: opts)
  end

  @doc ~s|Lista os webhooks do tenant (`GET /v1/webhooks`): `%{"webhooks" => [...], "count" => n}`.|
  @spec list(Client.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def list(client, opts \\ []) do
    HTTP.request(client, :get, "/v1/webhooks", opts: opts)
  end

  @doc "Remove um webhook (`DELETE /v1/webhooks/{id}`). Devolve `{:ok, nil}` (HTTP 204)."
  @spec delete(Client.t(), String.t(), keyword()) :: {:ok, nil} | {:error, Error.t()}
  def delete(client, webhook_id, opts \\ []) do
    HTTP.request(client, :delete, "/v1/webhooks/#{HTTP.seg(webhook_id)}", opts: opts)
  end

  @doc "Dispara uma entrega de teste (`POST /v1/webhooks/{id}/test`)."
  @spec test(Client.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def test(client, webhook_id, opts \\ []) do
    HTTP.request(client, :post, "/v1/webhooks/#{HTTP.seg(webhook_id)}/test", opts: opts)
  end

  defbang(:create, 3, 1)
  defbang(:list, 2, 1)
  defbang(:delete, 3, 1)
  defbang(:test, 3, 1)
end
