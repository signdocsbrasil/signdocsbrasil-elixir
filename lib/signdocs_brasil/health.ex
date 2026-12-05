defmodule SignDocsBrasil.Health do
  @moduledoc "Disponibilidade da API (rotas públicas, sem token)."

  use SignDocsBrasil.Resource

  @doc "Saúde atual (`GET /health`)."
  @spec check(Client.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def check(client, opts \\ []) do
    HTTP.request(client, :get, "/health", auth: false, opts: opts)
  end

  @doc "Histórico de saúde (`GET /health/history`). Opção `:period` repassada à API."
  @spec history(Client.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def history(client, opts \\ []) do
    HTTP.request(client, :get, "/health/history",
      auth: false,
      query: [period: Keyword.get(opts, :period)],
      opts: opts
    )
  end

  defbang(:check, 2, 1)
  defbang(:history, 2, 1)
end
