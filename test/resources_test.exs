defmodule SignDocsBrasil.ResourcesTest do
  use ExUnit.Case, async: true

  import SignDocsBrasil.TestSupport

  alias SignDocsBrasil.{
    Documents,
    Envelopes,
    Error,
    Health,
    SigningSessions,
    Transactions,
    Users,
    Verify,
    Webhooks
  }

  @uuid ~r/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/

  defp reply(status, body), do: fn conn, _ -> json(conn, status, body) end

  defp only_request,
    do:
      (
        assert [r] = requests()
        r
      )

  defp body_of(r), do: Jason.decode!(r.body)

  describe "Transactions" do
    test "create: corpo e cabeçalhos da fixture" do
      fx = fixture("transactions-create")
      stub(fn conn, _ -> from_fixture(conn, "transactions-create") end)

      assert {:ok, %{"transactionId" => _}} = Transactions.create(new_client(), fx["input"])
      r = only_request()
      assert r.method == "POST" and r.path == "/v1/transactions"
      assert r.headers["content-type"] =~ "application/json"
      assert r.headers["x-idempotency-key"] =~ @uuid
      assert body_of(r) == fx["expected_request"]["body"]
    end

    test "create: chave de idempotência explícita" do
      stub(reply(201, %{}))
      Transactions.create(new_client(), %{}, idempotency_key: "minha-chave")
      assert only_request().headers["x-idempotency-key"] == "minha-chave"
    end

    test "list: query da fixture" do
      fx = fixture("transactions-list")
      stub(fn conn, _ -> from_fixture(conn, "transactions-list") end)

      assert {:ok, %{"transactions" => _}} =
               Transactions.list(new_client(), status: "COMPLETED", limit: 2)

      r = only_request()
      assert r.path == "/v1/transactions"
      assert r.query == fx["expected_request"]["query"]
    end

    test "stream segue nextToken" do
      stub(fn conn, _ ->
        case conn.query_params["nextToken"] do
          nil ->
            json(conn, 200, %{
              "transactions" => [%{"id" => 1}, %{"id" => 2}],
              "nextToken" => "p2",
              "count" => 2
            })

          "p2" ->
            json(conn, 200, %{"transactions" => [%{"id" => 3}], "count" => 1})
        end
      end)

      assert Transactions.stream(new_client(), limit: 2) |> Enum.map(& &1["id"]) == [1, 2, 3]
    end

    test "get, cancel (DELETE), finalize, download e evidence" do
      stub(fn conn, _ ->
        case {conn.method, conn.request_path} do
          {"DELETE", _} -> from_fixture(conn, "transactions-cancel")
          {"GET", "/v1/transactions/tx-uuid-001/evidence"} -> from_fixture(conn, "evidence-get")
          _ -> json(conn, 200, %{"ok" => conn.request_path})
        end
      end)

      c = new_client()
      assert {:ok, _} = Transactions.get(c, "tx-uuid-001")
      assert {:ok, %{"status" => "CANCELLED"}} = Transactions.cancel(c, "tx-uuid-001")
      assert {:ok, _} = Transactions.finalize(c, "tx-uuid-001")
      assert {:ok, _} = Transactions.download(c, "tx-uuid-001")
      assert {:ok, %{"evidenceId" => _}} = Transactions.evidence(c, "tx-uuid-001")

      assert Enum.map(requests(), &{&1.method, &1.path}) == [
               {"GET", "/v1/transactions/tx-uuid-001"},
               {"DELETE", "/v1/transactions/tx-uuid-001"},
               {"POST", "/v1/transactions/tx-uuid-001/finalize"},
               {"GET", "/v1/transactions/tx-uuid-001/download"},
               {"GET", "/v1/transactions/tx-uuid-001/evidence"}
             ]
    end

    test "ids são codificados no path" do
      stub(reply(200, %{}))
      Transactions.get(new_client(), "../x y")
      assert only_request().path == "/v1/transactions/..%2Fx%20y"
    end
  end

  describe "Documents" do
    test "upload inline (fixture)" do
      fx = fixture("documents-upload")
      stub(fn conn, _ -> from_fixture(conn, "documents-upload") end)
      %{"transactionId" => tx, "content" => content, "filename" => fname} = fx["input"]

      assert {:ok, %{"documentHash" => _}} =
               Documents.upload(new_client(), tx, %{content: content, filename: fname})

      r = only_request()
      assert r.path == fx["expected_request"]["path"]
      assert body_of(r) == fx["expected_request"]["body"]
      refute Map.has_key?(r.headers, "x-idempotency-key")
    end

    test "presign → PUT no S3 → confirm" do
      stub(fn conn, _ ->
        case conn.request_path do
          "/v1/transactions/tx/document/presign" ->
            json(conn, 200, %{
              "uploadUrl" => "https://s3.test/bucket/key?X-Amz-Signature=abc",
              "uploadToken" => "up-tok",
              "s3Key" => "k",
              "expiresIn" => 300,
              "contentType" => "application/pdf",
              "instructions" => "PUT"
            })

          "/bucket/key" ->
            Plug.Conn.send_resp(conn, 200, "")

          "/v1/transactions/tx/document/confirm" ->
            json(conn, 200, %{"transactionId" => "tx", "status" => "DOCUMENT_UPLOADED"})
        end
      end)

      c = new_client()

      {:ok, presign} =
        Documents.presign(c, "tx", %{contentType: "application/pdf", filename: "a.pdf"})

      assert :ok = Documents.put_presigned(c, presign, "%PDF-1.4")
      assert {:ok, %{"status" => "DOCUMENT_UPLOADED"}} = Documents.confirm(c, "tx", "up-tok")

      [p, put, conf] = requests()
      assert body_of(p) == %{"contentType" => "application/pdf", "filename" => "a.pdf"}
      assert put.method == "PUT" and put.body == "%PDF-1.4"
      assert put.headers["content-type"] == "application/pdf"
      refute Map.has_key?(put.headers, "authorization")
      assert body_of(conf) == %{"uploadToken" => "up-tok"}
    end
  end

  describe "SigningSessions" do
    test "create com owner: corpo repassado, chave de idempotência gerada" do
      stub(
        reply(201, %{
          "sessionId" => "ss-1",
          "url" => "https://sign.test/s/ss-1",
          "clientSecret" => "ss_secret_x",
          "inviteSent" => true
        })
      )

      params = %{
        purpose: "DOCUMENT_SIGNATURE",
        policy: %{profile: "CLICK_ONLY"},
        signer: %{
          name: "Maria",
          email: "maria@example.com",
          userExternalId: "u-1",
          cpf: "52998224725"
        },
        document: %{content: "JVBERi0=", filename: "c.pdf"},
        owner: %{email: "rh@example.com", name: "RH"}
      }

      assert {:ok, %{"inviteSent" => true} = s} = SigningSessions.create(new_client(), params)
      r = only_request()
      assert r.method == "POST" and r.path == "/v1/signing-sessions"
      assert r.headers["x-idempotency-key"] =~ @uuid
      assert body_of(r)["owner"] == %{"email" => "rh@example.com", "name" => "RH"}
      assert body_of(r)["signer"]["userExternalId"] == "u-1"
      assert SigningSessions.signing_url(s) == "https://sign.test/s/ss-1?cs=ss_secret_x"
    end

    test "status, get, cancel, link" do
      stub(fn conn, _ -> json(conn, 200, %{"path" => conn.request_path}) end)
      c = new_client()
      SigningSessions.status(c, "ss")
      SigningSessions.get(c, "ss")
      SigningSessions.cancel(c, "ss")
      SigningSessions.link(c, "ss")

      assert Enum.map(requests(), &{&1.method, &1.path}) == [
               {"GET", "/v1/signing-sessions/ss/status"},
               {"GET", "/v1/signing-sessions/ss"},
               {"POST", "/v1/signing-sessions/ss/cancel"},
               {"POST", "/v1/signing-sessions/ss/link"}
             ]
    end

    test "list exige status (padrão ACTIVE) e pagina por cursor" do
      stub(fn conn, _ ->
        case conn.query_params["cursor"] do
          nil -> json(conn, 200, %{"sessions" => [%{"sessionId" => "a"}], "nextCursor" => "c2"})
          "c2" -> json(conn, 200, %{"sessions" => [%{"sessionId" => "b"}]})
        end
      end)

      c = new_client()
      assert {:ok, _} = SigningSessions.list(c)
      assert only_request().query == %{"status" => "ACTIVE"}

      ids =
        SigningSessions.stream(c, status: "COMPLETED", limit: 1) |> Enum.map(& &1["sessionId"])

      assert ids == ["a", "b"]

      assert Enum.map(requests(), & &1.query) == [
               %{"status" => "COMPLETED", "limit" => "1"},
               %{"status" => "COMPLETED", "limit" => "1", "cursor" => "c2"}
             ]
    end

    test "stream levanta erro de página" do
      stub(fn conn, _ -> from_fixture(conn, "error-403") end)
      assert_raise Error, fn -> SigningSessions.stream(new_client()) |> Enum.to_list() end
    end

    test "resend_invite: corpo opcional e chave nova por chamada" do
      stub(reply(200, %{"sessionId" => "ss", "resentAt" => "2026-12-05T00:00:00Z"}))
      c = new_client()
      assert {:ok, _} = SigningSessions.resend_invite(c, "ss")
      assert {:ok, _} = SigningSessions.resend_invite(c, "ss", %{deliverVia: ["email"]})
      [a, b] = requests()
      assert a.path == "/v1/signing-sessions/ss/resend-invite"
      assert body_of(a) == %{}
      assert body_of(b) == %{"deliverVia" => ["email"]}
      assert a.headers["x-idempotency-key"] != b.headers["x-idempotency-key"]
    end

    test "wait_for_completion consulta até sair de ACTIVE" do
      stub(
        sequence([
          reply(200, %{"sessionId" => "ss", "transactionId" => "tx", "status" => "ACTIVE"}),
          reply(200, %{"sessionId" => "ss", "transactionId" => "tx", "status" => "ACTIVE"}),
          reply(200, %{
            "sessionId" => "ss",
            "transactionId" => "tx",
            "status" => "COMPLETED",
            "evidenceId" => "ev"
          })
        ])
      )

      assert {:ok, %{"status" => "COMPLETED", "evidenceId" => "ev"}} =
               SigningSessions.wait_for_completion(new_client(), "ss", poll_interval: 1_000)

      assert slept() == [1_000, 1_000]
    end

    test "wait_for_completion: prazo esgotado" do
      stub(reply(200, %{"sessionId" => "ss", "transactionId" => "tx", "status" => "ACTIVE"}))

      assert {:error, %Error{kind: :timeout}} =
               SigningSessions.wait_for_completion(new_client(), "ss", timeout: 0)
    end
  end

  describe "Envelopes" do
    test "create + duas add_session com chaves distintas" do
      stub(fn conn, _ ->
        case conn.request_path do
          "/v1/envelopes" ->
            json(conn, 201, %{"envelopeId" => "env-1", "status" => "CREATED"})

          "/v1/envelopes/env-1/sessions" ->
            json(conn, 201, %{"sessionId" => "s", "url" => "u", "clientSecret" => "cs"})
        end
      end)

      c = new_client()

      {:ok, env} =
        Envelopes.create(c, %{
          signingMode: "SEQUENTIAL",
          totalSigners: 2,
          document: %{content: "JVBERi0=", filename: "c.pdf"}
        })

      for i <- 1..2 do
        {:ok, _} =
          Envelopes.add_session(c, env["envelopeId"], %{
            signerIndex: i,
            policy: %{profile: "CLICK_ONLY"},
            signer: %{name: "S#{i}", userExternalId: "u#{i}", cpf: "52998224725"}
          })
      end

      [create, s1, s2] = requests()
      assert body_of(create)["totalSigners"] == 2
      assert create.headers["x-idempotency-key"] =~ @uuid
      assert body_of(s1)["signerIndex"] == 1 and body_of(s2)["signerIndex"] == 2
      assert s1.headers["x-idempotency-key"] != s2.headers["x-idempotency-key"]
    end

    test "get, cancel (sem corpo) e combined_stamp" do
      stub(fn conn, _ -> json(conn, 200, %{"envelopeId" => "env-1"}) end)
      c = new_client()
      Envelopes.get(c, "env-1")
      Envelopes.cancel(c, "env-1")
      Envelopes.combined_stamp(c, "env-1")
      [g, x, s] = requests()
      assert {g.method, g.path} == {"GET", "/v1/envelopes/env-1"}
      assert {x.method, x.path, x.body} == {"POST", "/v1/envelopes/env-1/cancel", ""}
      assert {s.method, s.path} == {"POST", "/v1/envelopes/env-1/combined-stamp"}
    end
  end

  describe "Verify" do
    test "evidence é pública (fixture)" do
      fx = fixture("verification-verify")
      stub(fn conn, _ -> from_fixture(conn, "verification-verify") end)

      assert {:ok, %{"evidenceId" => "ev-uuid-001"}} =
               Verify.evidence(new_client(), "ev-uuid-001")

      [r] = requests(include_token: true)
      assert r.path == fx["expected_request"]["path"]
      refute Map.has_key?(r.headers, "authorization")
    end

    test "downloads e envelope são públicos" do
      stub(reply(200, %{}))
      c = new_client()
      Verify.downloads(c, "ev")
      Verify.envelope(c, "env")

      assert Enum.map(requests(include_token: true), & &1.path) == [
               "/v1/verify/ev/downloads",
               "/v1/verify/envelope/env"
             ]
    end

    test "document: autenticado, com chave UUID v4" do
      stub(reply(200, %{"signed" => true}))
      assert {:ok, _} = Verify.document(new_client(), %{content: "JVBERi0=", validate: true})
      r = only_request()
      assert r.headers["authorization"] =~ "Bearer "
      assert r.headers["x-idempotency-key"] =~ @uuid
      assert body_of(r) == %{"content" => "JVBERi0=", "validate" => true}
    end
  end

  describe "Webhooks" do
    test "create (fixture) sem chave de idempotência" do
      fx = fixture("webhooks-register")
      stub(fn conn, _ -> from_fixture(conn, "webhooks-register") end)
      assert {:ok, %{"secret" => _}} = Webhooks.create(new_client(), fx["input"])
      r = only_request()
      assert {r.method, r.path} == {"POST", "/v1/webhooks"}
      assert body_of(r) == fx["expected_request"]["body"]
      refute Map.has_key?(r.headers, "x-idempotency-key")
    end

    test "list, delete (204, fixture) e test" do
      stub(fn conn, _ ->
        case conn.method do
          "DELETE" -> from_fixture(conn, "webhooks-delete")
          "GET" -> json(conn, 200, %{"webhooks" => [], "count" => 0})
          "POST" -> json(conn, 200, %{"deliveryId" => "d"})
        end
      end)

      c = new_client()
      assert {:ok, %{"count" => 0}} = Webhooks.list(c)
      assert {:ok, nil} = Webhooks.delete(c, "wh-uuid-001")
      assert {:ok, _} = Webhooks.test(c, "wh-uuid-001")

      assert Enum.map(requests(), &{&1.method, &1.path}) == [
               {"GET", "/v1/webhooks"},
               {"DELETE", "/v1/webhooks/wh-uuid-001"},
               {"POST", "/v1/webhooks/wh-uuid-001/test"}
             ]
    end
  end

  describe "Users e Health" do
    test "enroll (PUT), get_enrollment, delete_enrollment" do
      stub(fn conn, _ -> from_fixture(conn, "users-enroll") end)
      c = new_client()

      assert {:ok, %{"enrolled" => true}} =
               Users.enroll(c, "user-ext-001", %{image: "b64", cpf: "52998224725"})

      Users.get_enrollment(c, "user-ext-001")
      Users.delete_enrollment(c, "user-ext-001")
      [p, g, d] = requests()
      assert {p.method, p.path} == {"PUT", "/v1/users/user-ext-001/enrollment"}
      assert body_of(p) == %{"image" => "b64", "cpf" => "52998224725"}
      assert {g.method, d.method} == {"GET", "DELETE"}
    end

    test "health history repassa period" do
      stub(reply(200, %{}))
      assert {:ok, _} = Health.history(new_client(), period: "7d")
      [r] = requests(include_token: true)
      assert {r.path, r.query} == {"/health/history", %{"period" => "7d"}}
    end
  end
end
