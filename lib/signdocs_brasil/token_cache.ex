defmodule SignDocsBrasil.TokenCache do
  @moduledoc """
  Cache de tokens de acesso OAuth2, compartilhado por todos os processos do nó.

  Os tokens ficam numa tabela ETS pertencente a este processo (iniciado pela
  aplicação `:signdocs_brasil`). A chave é derivada de `client_id`, URL base e
  escopos (ordenados) e passa por SHA-256, como nos demais SDKs oficiais, para
  que a chave não revele o client ID.

  Um token é renovado 30 segundos antes de expirar. Quando vários processos
  encontram o token vencido ao mesmo tempo, só um faz a requisição de token
  (lock por chave via `:global.trans/4`, restrito ao nó local); os demais
  reaproveitam o resultado.
  """

  use GenServer

  @table :signdocs_brasil_tokens
  @refresh_skew_ms 30_000

  @doc false
  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @impl true
  def init(nil) do
    :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])
    {:ok, nil}
  end

  @doc """
  Chave de cache: `"signdocs.oauth."` + 32 primeiros hex do SHA-256 de
  `client_id|base_url|escopos ordenados`.
  """
  @spec derive_key(String.t(), String.t(), [String.t()]) :: String.t()
  def derive_key(client_id, base_url, scopes) do
    material =
      Enum.join(
        [client_id, String.trim_trailing(base_url, "/"), Enum.join(Enum.sort(scopes), " ")],
        "|"
      )

    digest = :crypto.hash(:sha256, material) |> Base.encode16(case: :lower)
    "signdocs.oauth." <> binary_part(digest, 0, 32)
  end

  @doc """
  Devolve um token válido para `key`, chamando `fetch_fun` se não houver um.

  `fetch_fun` deve devolver `{:ok, access_token, expires_in_seconds}` ou
  `{:error, reason}`.
  """
  @spec fetch(String.t(), (-> {:ok, String.t(), number()} | {:error, term()})) ::
          {:ok, String.t()} | {:error, term()}
  def fetch(key, fetch_fun) do
    case lookup(key) do
      {:ok, token} ->
        {:ok, token}

      :miss ->
        :global.trans({{__MODULE__, key}, self()}, fn -> locked_fetch(key, fetch_fun) end, [
          node()
        ])
    end
  end

  # Dentro do lock: outro processo pode ter acabado de renovar.
  defp locked_fetch(key, fetch_fun) do
    case lookup(key) do
      {:ok, token} -> {:ok, token}
      :miss -> do_fetch(key, fetch_fun)
    end
  end

  @doc "Remove o token de `key` (próxima chamada busca um novo)."
  @spec invalidate(String.t()) :: :ok
  def invalidate(key) do
    :ets.delete(@table, key)
    :ok
  end

  @doc "Remove todos os tokens em cache."
  @spec clear() :: :ok
  def clear do
    :ets.delete_all_objects(@table)
    :ok
  end

  defp lookup(key) do
    now = System.monotonic_time(:millisecond)

    case :ets.lookup(@table, key) do
      [{^key, token, expires_at}] when now < expires_at - @refresh_skew_ms -> {:ok, token}
      _ -> :miss
    end
  end

  defp do_fetch(key, fetch_fun) do
    case fetch_fun.() do
      {:ok, token, expires_in} ->
        expires_at = System.monotonic_time(:millisecond) + round(expires_in * 1000)
        :ets.insert(@table, {key, token, expires_at})
        {:ok, token}

      {:error, _} = err ->
        err
    end
  end
end
