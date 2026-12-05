defmodule SignDocsBrasil.ClientTest do
  use ExUnit.Case, async: true

  alias SignDocsBrasil.Client

  test "HML é o ambiente padrão" do
    c = SignDocsBrasil.new(client_id: "a", client_secret: "b")
    assert c.base_url == "https://api-hml.signdocs.com.br"
  end

  test "ambiente :prod e base_url explícita" do
    assert SignDocsBrasil.new(client_id: "a", client_secret: "b", environment: :prod).base_url ==
             "https://api.signdocs.com.br"

    assert SignDocsBrasil.new(client_id: "a", client_secret: "b", base_url: "https://x.test/").base_url ==
             "https://x.test"
  end

  test "valida credenciais" do
    assert_raise ArgumentError, ~r/client_id/, fn -> Client.new(client_secret: "b") end
    assert_raise ArgumentError, ~r/client_secret/, fn -> Client.new(client_id: "a") end
    assert_raise ArgumentError, ~r/kid/, fn -> Client.new(client_id: "a", private_key: "pem") end

    assert_raise ArgumentError, ~r/ambos/, fn ->
      Client.new(client_id: "a", client_secret: "b", private_key: "pem", kid: "k")
    end

    assert_raise ArgumentError, ~r/environment/, fn ->
      Client.new(client_id: "a", client_secret: "b", environment: :dev)
    end

    assert_raise ArgumentError, ~r/desconhecidas/, fn ->
      Client.new(client_id: "a", client_secret: "b", foo: 1)
    end
  end

  test "inspect não mostra segredos" do
    c = SignDocsBrasil.new(client_id: "a", client_secret: "super-secreto")
    refute inspect(c) =~ "super-secreto"
    c = SignDocsBrasil.new(client_id: "a", private_key: "-----BEGIN PEM-----", kid: "k")
    refute inspect(c) =~ "BEGIN"
  end

  test "escopos padrão iguais aos do SDK Python" do
    assert Client.default_scopes() ==
             ~w(transactions:read transactions:write steps:write evidence:read webhooks:write)
  end
end
