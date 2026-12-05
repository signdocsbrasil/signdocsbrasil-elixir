defmodule SignDocsBrasil.VersionTest do
  use ExUnit.Case, async: true

  test "a versão vem do mix.exs e não está duplicada" do
    mix_exs = File.read!(Path.expand("../mix.exs", __DIR__))
    [_, version] = Regex.run(~r/@version "([^"]+)"/, mix_exs)

    assert SignDocsBrasil.version() == version
    assert SignDocsBrasil.user_agent() == "signdocs-brasil-elixir/" <> version
  end

  test "não há outro literal de versão em lib/" do
    version = SignDocsBrasil.version()

    hits =
      Path.wildcard(Path.expand("../lib/**/*.ex", __DIR__))
      |> Enum.filter(&String.contains?(File.read!(&1), ~s("#{version}")))

    assert hits == []
  end
end
