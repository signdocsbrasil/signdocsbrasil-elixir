defmodule SignDocsBrasil.UUID do
  @moduledoc false
  # UUID versão 4 (aleatório), usado em X-Idempotency-Key e no jti do JWT.

  @spec v4() :: String.t()
  def v4 do
    <<a::48, _::4, b::12, _::2, c::62>> = :crypto.strong_rand_bytes(16)
    <<a::48, 4::4, b::12, 2::2, c::62>> |> Base.encode16(case: :lower) |> format()
  end

  defp format(<<a::binary-8, b::binary-4, c::binary-4, d::binary-4, e::binary-12>>),
    do: Enum.join([a, b, c, d, e], "-")
end
