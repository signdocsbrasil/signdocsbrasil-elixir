defmodule SignDocsBrasil.ErrorTest do
  use ExUnit.Case, async: true

  import SignDocsBrasil.TestSupport
  alias SignDocsBrasil.{Error, Transactions}

  for name <-
        ~w(error-400 error-401 error-403 error-404 error-409 error-422 error-429 error-500 error-503 error-503-timestamp) do
    test "fixture #{name} vira %Error{} com os campos do ProblemDetail" do
      fx = fixture(unquote(name))
      body = fx["response"]["body"]
      stub(fn conn, _ -> from_fixture(conn, unquote(name)) end)

      assert {:error, %Error{} = e} =
               Transactions.get(new_client(max_retries: 0), "tx")

      assert e.kind == :api
      assert e.status == fx["response"]["status"]
      assert e.type == body["type"]
      assert e.title == body["title"]
      assert e.detail == body["detail"]
      assert e.code == body["code"]
      assert e.retryable == (body["retryable"] == true)
      assert Exception.message(e) =~ "HTTP #{e.status}"

      if ra = get_in(fx, ["expected_error", "retryAfterSeconds"]), do: assert(e.retry_after == ra)
    end
  end

  test "campos extras ficam em :extra" do
    e =
      Error.from_response(422, %{"type" => "t", "title" => "x", "status" => 422, "errors" => [1]})

    assert e.extra == %{"errors" => [1]}
  end

  test "corpo não-JSON" do
    stub(fn conn, _ -> Plug.Conn.send_resp(conn, 404, "not here") end)

    assert {:error, %Error{status: 404, detail: "not here", title: "HTTP 404"}} =
             Transactions.get(new_client(), "tx")
  end

  test "variante ! levanta a exceção" do
    stub(fn conn, _ -> from_fixture(conn, "error-404") end)
    err = assert_raise Error, fn -> Transactions.get!(new_client(), "tx") end
    assert err.status == 404
  end

  test "variante ! devolve o mapa" do
    stub(fn conn, _ -> from_fixture(conn, "transactions-get") end)
    assert %{"transactionId" => _} = Transactions.get!(new_client(), "tx-uuid-001")
  end
end
