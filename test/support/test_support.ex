defmodule SignDocsBrasil.TestSupport do
  @moduledoc false
  # Utilitários de teste: fixtures compartilhadas, cliente apontando para um
  # stub Req.Test e helpers de resposta.

  import Plug.Conn

  @stub SignDocsBrasil.Stub
  @fixtures Path.expand("../fixtures", __DIR__)

  def fixture(name),
    do: @fixtures |> Path.join(name <> ".json") |> File.read!() |> Jason.decode!()

  @doc "Cliente com client_id único (isola o cache de tokens) e sleep instrumentado."
  def new_client(opts \\ []) do
    test_pid = self()

    [
      client_id: "cid_#{System.unique_integer([:positive])}",
      client_secret: "sk_test_supersecret",
      base_url: "https://api.test",
      req_options: [plug: {Req.Test, @stub}],
      retry_base_delay: 0,
      sleep_fun: fn ms -> send(test_pid, {:slept, ms}) end
    ]
    |> Keyword.merge(opts)
    |> SignDocsBrasil.new()
  end

  @doc """
  Instala o stub. `handler.(conn, body)` responde às rotas da API; a rota de
  token responde `token-N` (N = contagem de tokens emitidos), a menos que
  `:token` seja dado. Cada requisição é enviada ao processo de teste como
  `{:request, map}`.
  """
  def stub(handler, opts \\ []) do
    test_pid = self()
    counter = :counters.new(1, [:atomics])
    expires_in = Keyword.get(opts, :expires_in, 900)

    token_handler =
      Keyword.get(opts, :token, fn conn, _body ->
        :counters.add(counter, 1, 1)
        n = :counters.get(counter, 1)

        json(conn, 200, %{
          "access_token" => "token-#{n}",
          "token_type" => "Bearer",
          "expires_in" => expires_in,
          "scope" => "transactions:read"
        })
      end)

    Req.Test.stub(@stub, fn conn ->
      {:ok, body, conn} = read_body(conn)
      conn = fetch_query_params(conn)

      send(
        test_pid,
        {:request,
         %{
           method: conn.method,
           path: conn.request_path,
           query: conn.query_params,
           headers: Map.new(conn.req_headers),
           body: body
         }}
      )

      if conn.request_path == "/oauth2/token",
        do: token_handler.(conn, body),
        else: handler.(conn, body)
    end)

    counter
  end

  @doc "Respostas em sequência: cada chamada consome a próxima função da lista."
  def sequence(handlers) do
    {:ok, agent} = Agent.start_link(fn -> handlers end)

    fn conn, body ->
      h =
        Agent.get_and_update(agent, fn
          [last] -> {last, [last]}
          [h | rest] -> {h, rest}
        end)

      h.(conn, body)
    end
  end

  def json(conn, status, data) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(data))
  end

  def problem(conn, status, data, headers \\ %{}) do
    conn =
      Enum.reduce(headers, conn, fn {k, v}, c -> put_resp_header(c, String.downcase(k), v) end)

    conn
    |> put_resp_content_type("application/problem+json")
    |> send_resp(status, Jason.encode!(data))
  end

  @doc "Responde com a resposta de uma fixture (status, cabeçalhos e corpo)."
  def from_fixture(conn, name) do
    %{"response" => resp} = fixture(name)
    headers = Map.drop(resp["headers"] || %{}, ["Content-Type"])

    case resp do
      %{"status" => 204} ->
        send_resp(conn, 204, "")

      %{"status" => status, "body" => body} ->
        ctype = get_in(resp, ["headers", "Content-Type"]) || "application/json"

        conn =
          Enum.reduce(headers, conn, fn {k, v}, c -> put_resp_header(c, String.downcase(k), v) end)

        conn |> put_resp_header("content-type", ctype) |> send_resp(status, Jason.encode!(body))
    end
  end

  @doc "Coleta as mensagens {:request, _} já recebidas (exceto token, se pedido)."
  def requests(opts \\ []) do
    drain([])
    |> then(fn reqs ->
      if Keyword.get(opts, :include_token, false),
        do: reqs,
        else: Enum.reject(reqs, &(&1.path == "/oauth2/token"))
    end)
  end

  defp drain(acc) do
    receive do
      {:request, r} -> drain([r | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  def slept do
    receive do
      {:slept, ms} -> [ms | slept()]
    after
      0 -> []
    end
  end
end
