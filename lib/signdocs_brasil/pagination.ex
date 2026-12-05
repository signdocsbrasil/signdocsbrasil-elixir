defmodule SignDocsBrasil.Pagination do
  @moduledoc false
  # Stream genérico sobre listagens paginadas por cursor/token.

  @spec stream(
          (String.t() | nil -> {:ok, map()} | {:error, SignDocsBrasil.Error.t()}),
          String.t(),
          String.t(),
          String.t() | nil
        ) :: Enumerable.t()
  def stream(fetch_page, items_key, cursor_key, first_cursor) do
    Stream.resource(
      fn -> {:cont, first_cursor} end,
      fn
        :halt ->
          {:halt, :halt}

        {:cont, cursor} ->
          case fetch_page.(cursor) do
            {:ok, page} -> {Map.get(page, items_key) || [], next_state(page, cursor_key)}
            {:error, err} -> raise err
          end
      end,
      fn _ -> :ok end
    )
  end

  defp next_state(page, cursor_key) do
    case Map.get(page, cursor_key) do
      next when is_binary(next) and next != "" -> {:cont, next}
      _ -> :halt
    end
  end
end
