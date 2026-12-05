defmodule SignDocsBrasil.RetryTest do
  use ExUnit.Case, async: true

  import SignDocsBrasil.TestSupport
  alias SignDocsBrasil.{Error, HTTP, SigningSessions, Transactions}

  defp ok(conn, _), do: json(conn, 200, %{"ok" => true})
  defp fail(name), do: fn conn, _ -> from_fixture(conn, name) end

  test "GET: 503 e depois 200" do
    stub(sequence([fail("error-503"), ok_fun()]))
    assert {:ok, %{"ok" => true}} = Transactions.get(new_client(), "tx")
    assert length(requests()) == 2
    assert length(slept()) == 1
  end

  test "429 respeita Retry-After (fixture)" do
    stub(sequence([fail("error-429"), ok_fun()]))
    assert {:ok, _} = Transactions.get(new_client(), "tx")
    assert slept() == [5_000]
  end

  test "502 e 504 também são repetidos" do
    stub(sequence([status_fun(502), status_fun(504), ok_fun()]))
    assert {:ok, _} = Transactions.get(new_client(), "tx")
    assert length(requests()) == 3
  end

  test "500 não é repetido" do
    stub(fail("error-500"))
    assert {:error, %Error{status: 500}} = Transactions.get(new_client(), "tx")
    assert length(requests()) == 1
  end

  test "esgota max_retries e devolve o último erro" do
    stub(fail("error-503"))
    assert {:error, %Error{status: 503}} = Transactions.get(new_client(max_retries: 2), "tx")
    assert length(requests()) == 3
  end

  test "POST sem chave de idempotência não é repetido" do
    stub(fail("error-503"))
    assert {:error, %Error{status: 503}} = SigningSessions.cancel(new_client(), "ss-1")
    assert length(requests()) == 1
    assert slept() == []
  end

  test "429 em POST sem chave é repetido (a API recusa antes de gravar)" do
    stub(sequence([fail("error-429"), ok_fun()]))
    assert {:ok, _} = SigningSessions.cancel(new_client(), "ss-1")
    assert length(requests()) == 2
  end

  test "POST com chave é repetido mantendo a mesma chave" do
    stub(
      sequence([
        fail("error-503"),
        status_fun(429),
        fn conn, _ -> json(conn, 201, %{"sessionId" => "ss"}) end
      ])
    )

    assert {:ok, %{"sessionId" => "ss"}} =
             SigningSessions.create(new_client(), %{purpose: "DOCUMENT_SIGNATURE"})

    keys = requests() |> Enum.map(& &1.headers["x-idempotency-key"]) |> Enum.uniq()
    assert [key] = keys
    assert key =~ ~r/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/
  end

  test "problema com retryable: true é repetido mesmo sem chave (fixture TIMESTAMP_UNAVAILABLE)" do
    stub(sequence([fail("error-503-timestamp"), ok_fun()]))
    assert {:ok, _} = SigningSessions.cancel(new_client(), "ss-1")
    assert slept() == [30_000]
  end

  test "Retry-After acima do orçamento total devolve o erro sem esperar" do
    stub(fn conn, _ ->
      problem(conn, 429, %{"type" => "t", "title" => "x", "status" => 429}, %{
        "retry-after" => "120"
      })
    end)

    assert {:error, %Error{status: 429, retry_after: 120}} = Transactions.get(new_client(), "tx")
    assert slept() == []
  end

  test "erro de transporte em GET é repetido" do
    stub(sequence([fn conn, _ -> Req.Test.transport_error(conn, :econnrefused) end, ok_fun()]))
    assert {:ok, _} = Transactions.get(new_client(), "tx")
    assert length(requests()) == 2
  end

  test "erro de transporte em POST sem chave não é repetido" do
    stub(fn conn, _ -> Req.Test.transport_error(conn, :econnrefused) end)

    assert {:error, %Error{kind: :transport, reason: :econnrefused}} =
             SigningSessions.cancel(new_client(), "ss")

    assert length(requests()) == 1
  end

  test "timeout vira erro :timeout" do
    stub(fn conn, _ -> Req.Test.transport_error(conn, :timeout) end)
    assert {:error, %Error{kind: :timeout}} = Transactions.get(new_client(max_retries: 0), "tx")
  end

  test "backoff exponencial com jitter e teto" do
    c = new_client(retry_base_delay: 1_000, max_retry_delay: 30_000)

    for attempt <- 0..3 do
      d = HTTP.delay_ms(c, attempt, nil)
      base = 1_000 * Integer.pow(2, attempt)
      assert d >= base and d <= base + 1_000
    end

    assert HTTP.delay_ms(c, 10, nil) == 30_000
    assert HTTP.delay_ms(c, 0, 7) == 7_000
  end

  defp ok_fun, do: &ok/2

  defp status_fun(status),
    do: fn conn, _ ->
      problem(conn, status, %{"type" => "t", "title" => "x", "status" => status})
    end
end
