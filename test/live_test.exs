defmodule SignDocsBrasil.LiveTest do
  # Teste de fumaça contra a homologação. Excluído por padrão; rode com
  #   SIGNDOCS_CLIENT_ID=... SIGNDOCS_CLIENT_SECRET=... mix test --only live
  # Só faz chamadas sem efeito externo: token, lista de webhooks, criação de
  # sessão SEM `owner` (nenhum e-mail é enviado), status e cancelamento.
  # Nunca imprime url nem clientSecret.
  use ExUnit.Case, async: false

  alias SignDocsBrasil.{SigningSessions, Webhooks}

  @moduletag :live

  setup_all do
    client =
      SignDocsBrasil.new(
        client_id: System.fetch_env!("SIGNDOCS_CLIENT_ID"),
        client_secret: System.fetch_env!("SIGNDOCS_CLIENT_SECRET"),
        environment: :hml
      )

    {:ok, client: client}
  end

  test "token + lista de webhooks", %{client: client} do
    assert {:ok, %{"webhooks" => hooks, "count" => count}} = Webhooks.list(client)
    assert is_list(hooks) and is_integer(count)
  end

  test "cria sessão sem owner, consulta e cancela", %{client: client} do
    {:ok, session} =
      SigningSessions.create(client, %{
        purpose: "DOCUMENT_SIGNATURE",
        policy: %{profile: "CLICK_ONLY"},
        signer: %{
          name: "Teste SDK Elixir",
          email: "teste-elixir@example.com",
          cpf: "52998224725",
          userExternalId: "sdk-elixir-smoke"
        },
        document: %{content: Base.encode64(pdf()), filename: "smoke-elixir.pdf"},
        metadata: %{source: "signdocsbrasil-elixir smoke test"},
        expiresInMinutes: 30
      })

    id = session["sessionId"]
    assert is_binary(id)
    assert is_binary(session["url"]) and is_binary(session["clientSecret"])
    refute session["inviteSent"] == true

    try do
      assert {:ok, %{"status" => "ACTIVE", "sessionId" => ^id}} =
               SigningSessions.status(client, id)
    after
      assert {:ok, %{"status" => "CANCELLED"}} = SigningSessions.cancel(client, id)
    end

    assert {:ok, %{"status" => "CANCELLED"}} = SigningSessions.status(client, id)
    IO.puts("\n[live] sessão #{id} criada, consultada e cancelada")
  end

  # PDF mínimo de uma página, com xref correta.
  defp pdf do
    content = "BT /F1 18 Tf 72 720 Td (SignDocs Brasil - teste do SDK Elixir) Tj ET"

    objects = [
      "<< /Type /Catalog /Pages 2 0 R >>",
      "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
      "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>",
      "<< /Length #{byte_size(content)} >>\nstream\n#{content}\nendstream",
      "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
    ]

    header = "%PDF-1.4\n"

    {body, offsets} =
      objects
      |> Enum.with_index(1)
      |> Enum.reduce({header, []}, fn {obj, i}, {acc, offs} ->
        {acc <> "#{i} 0 obj\n#{obj}\nendobj\n", [byte_size(acc) | offs]}
      end)

    xref_at = byte_size(body)

    xref =
      "xref\n0 #{length(objects) + 1}\n0000000000 65535 f \n" <>
        Enum.map_join(Enum.reverse(offsets), fn o ->
          String.pad_leading(Integer.to_string(o), 10, "0") <> " 00000 n \n"
        end)

    body <>
      xref <>
      "trailer\n<< /Size #{length(objects) + 1} /Root 1 0 R >>\nstartxref\n#{xref_at}\n%%EOF\n"
  end
end
