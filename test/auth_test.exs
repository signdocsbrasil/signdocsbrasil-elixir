defmodule SignDocsBrasil.AuthTest do
  use ExUnit.Case, async: true

  import SignDocsBrasil.TestSupport
  alias SignDocsBrasil.{Auth, Error, Health, TokenCache, Transactions}

  defp ok_handler(conn, _body), do: json(conn, 200, %{"ok" => true})

  test "pedido de token idêntico à fixture (form-encoded)" do
    fx = fixture("token-client-secret")
    input = fx["input"]

    stub(&ok_handler/2,
      token: fn conn, _ ->
        json(conn, 200, fx["response"]["body"])
      end
    )

    client =
      new_client(
        client_id: input["clientId"],
        client_secret: input["clientSecret"],
        scopes: input["scopes"]
      )

    TokenCache.invalidate(Auth.cache_key(client))

    assert {:ok, _} = Transactions.get(client, "tx-1")
    [token_req, api_req] = requests(include_token: true)

    assert token_req.method == "POST"
    assert token_req.path == fx["expected_request"]["path"]
    assert token_req.headers["content-type"] =~ "application/x-www-form-urlencoded"
    assert token_req.body == fx["expected_request"]["body"]
    assert api_req.headers["authorization"] == "Bearer " <> fx["response"]["body"]["access_token"]
    assert api_req.headers["user-agent"] == SignDocsBrasil.user_agent()
  end

  test "token é reaproveitado entre chamadas (cache)" do
    counter = stub(&ok_handler/2)
    client = new_client()

    for _ <- 1..3, do: assert({:ok, _} = Transactions.get(client, "tx"))
    assert :counters.get(counter, 1) == 1

    # outro cliente com as mesmas credenciais compartilha o cache
    assert {:ok, _} = Transactions.get(%{client | timeout: 5_000}, "tx")
    assert :counters.get(counter, 1) == 1
  end

  test "escopos diferentes usam entradas de cache diferentes" do
    counter = stub(&ok_handler/2)
    client = new_client()
    assert {:ok, _} = Transactions.get(client, "tx")
    assert {:ok, _} = Transactions.get(%{client | scopes: ["transactions:read"]}, "tx")
    assert :counters.get(counter, 1) == 2
  end

  test "renova 30 s antes de expirar" do
    counter = stub(&ok_handler/2, expires_in: 25)
    client = new_client()
    assert {:ok, _} = Transactions.get(client, "tx")
    assert {:ok, _} = Transactions.get(client, "tx")
    assert :counters.get(counter, 1) == 2
  end

  test "chave de cache igual à do SDK Python (sha256, escopos ordenados)" do
    k1 = TokenCache.derive_key("cid", "https://api.test/", ["b", "a"])
    k2 = TokenCache.derive_key("cid", "https://api.test", ["a", "b"])
    assert k1 == k2

    expected =
      :crypto.hash(:sha256, "cid|https://api.test|a b")
      |> Base.encode16(case: :lower)
      |> binary_part(0, 32)

    assert k1 == "signdocs.oauth." <> expected
  end

  test "401 invalida o token, renova e repete uma vez" do
    handler =
      sequence([
        fn conn, _ -> problem(conn, 401, fixture("error-401")["response"]["body"]) end,
        &ok_handler/2
      ])

    counter = stub(handler)
    client = new_client()

    assert {:ok, %{"ok" => true}} = Transactions.get(client, "tx")
    assert :counters.get(counter, 1) == 2
    [first, second] = requests()
    assert first.headers["authorization"] == "Bearer token-1"
    assert second.headers["authorization"] == "Bearer token-2"
  end

  test "401 persistente: só uma renovação, depois erro" do
    counter = stub(fn conn, _ -> problem(conn, 401, fixture("error-401")["response"]["body"]) end)
    client = new_client()

    assert {:error, %Error{kind: :api, status: 401}} = Transactions.get(client, "tx")
    assert :counters.get(counter, 1) == 2
    assert length(requests()) == 2
  end

  test "falha no endpoint de token vira erro :authentication" do
    stub(&ok_handler/2,
      token: fn conn, _ ->
        problem(conn, 401, %{"type" => "about:blank", "title" => "Unauthorized", "status" => 401})
      end
    )

    assert {:error, %Error{kind: :authentication, status: 401}} =
             Transactions.get(new_client(), "tx")

    assert requests() == []
  end

  test "rotas públicas não pedem token" do
    stub(fn conn, _ -> from_fixture(conn, "health-check") end)
    assert {:ok, %{"status" => _}} = Health.check(new_client())
    [req] = requests(include_token: true)
    assert req.path == "/health"
    refute Map.has_key?(req.headers, "authorization")
  end

  test "chamadas concorrentes fazem um só pedido de token" do
    counter = stub(&ok_handler/2)
    client = new_client()

    1..10
    |> Enum.map(fn _ -> Task.async(fn -> Transactions.get(client, "tx") end) end)
    |> Enum.each(fn t -> assert {:ok, _} = Task.await(t) end)

    assert :counters.get(counter, 1) == 1
  end

  describe "private_key_jwt (ES256)" do
    setup do
      key = :public_key.generate_key({:namedCurve, :secp256r1})
      pem = :public_key.pem_encode([:public_key.pem_entry_encode(:ECPrivateKey, key)])
      {:ok, key: key, pem: pem}
    end

    test "envia client_assertion ES256 válida", %{key: key, pem: pem} do
      fx = fixture("token-private-key-jwt")
      parent = self()

      stub(&ok_handler/2,
        token: fn conn, body ->
          send(parent, {:token_form, URI.decode_query(body)})
          json(conn, 200, fx["response"]["body"])
        end
      )

      client = new_client(client_secret: nil, private_key: pem, kid: "kid-1")
      assert {:ok, _} = Transactions.get(client, "tx")

      assert_received {:token_form, form}
      assert form["grant_type"] == "client_credentials"
      assert form["client_id"] == client.client_id

      assert form["client_assertion_type"] ==
               "urn:ietf:params:oauth:client-assertion-type:jwt-bearer"

      refute Map.has_key?(form, "client_secret")

      [h, p, s] = String.split(form["client_assertion"], ".")
      header = h |> Base.url_decode64!(padding: false) |> Jason.decode!()
      claims = p |> Base.url_decode64!(padding: false) |> Jason.decode!()
      assert header == %{"alg" => "ES256", "typ" => "JWT", "kid" => "kid-1"}
      assert claims["iss"] == client.client_id
      assert claims["sub"] == client.client_id
      assert claims["aud"] == "https://api.test/oauth2/token"
      assert claims["exp"] - claims["iat"] == 300
      assert claims["jti"] =~ ~r/^[0-9a-f-]{36}$/

      <<r::256, sv::256>> = Base.url_decode64!(s, padding: false)
      der = :public_key.der_encode(:"ECDSA-Sig-Value", {:"ECDSA-Sig-Value", r, sv})
      public = {{:ECPoint, elem(key, 4)}, elem(key, 3)}
      assert :public_key.verify(h <> "." <> p, :sha256, der, public)
    end

    test "PEM inválido vira erro :authentication" do
      stub(&ok_handler/2)
      client = new_client(client_secret: nil, private_key: "nada", kid: "k")
      assert {:error, %Error{kind: :authentication}} = Transactions.get(client, "tx")
    end
  end
end
