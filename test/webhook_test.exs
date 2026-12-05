defmodule SignDocsBrasil.WebhookTest do
  use ExUnit.Case, async: true

  import SignDocsBrasil.TestSupport
  alias SignDocsBrasil.Webhook

  setup do
    {:ok,
     valid: fixture("webhook-verify-valid")["input"],
     expired: fixture("webhook-verify-expired")["input"]}
  end

  defp signed(%{"body" => b, "timestamp" => t, "secret" => s}), do: Webhook.sign(b, t, s)

  test "assinatura válida (fixture)", %{valid: v} do
    now = String.to_integer(v["timestamp"])
    assert Webhook.verify(v["body"], signed(v), v["timestamp"], v["secret"], now: now)
    assert Webhook.verify(v["body"], signed(v), v["timestamp"], v["secret"], now: now + 300)
  end

  test "HMAC igual ao cálculo de referência", %{valid: v} do
    expected =
      :crypto.mac(:hmac, :sha256, v["secret"], v["timestamp"] <> "." <> v["body"])
      |> Base.encode16(case: :lower)

    assert signed(v) == expected
  end

  test "timestamp expirado é recusado mesmo com HMAC válido (fixture)", %{valid: v, expired: e} do
    now = String.to_integer(v["timestamp"])
    refute Webhook.verify(e["body"], signed(e), e["timestamp"], e["secret"], now: now)
    refute Webhook.verify(v["body"], signed(v), v["timestamp"], v["secret"], now: now + 301)
  end

  test "tolerância configurável", %{expired: e} do
    now = String.to_integer(e["timestamp"]) + 1_000
    refute Webhook.verify(e["body"], signed(e), e["timestamp"], e["secret"], now: now)

    assert Webhook.verify(e["body"], signed(e), e["timestamp"], e["secret"],
             now: now,
             tolerance: 1_000
           )
  end

  test "usa o relógio atual por padrão" do
    ts = System.system_time(:second)
    assert Webhook.verify("{}", Webhook.sign("{}", ts, "s"), Integer.to_string(ts), "s")

    refute Webhook.verify(
             "{}",
             Webhook.sign("{}", ts - 3_600, "s"),
             Integer.to_string(ts - 3_600),
             "s"
           )
  end

  test "corpo, segredo ou assinatura adulterados", %{valid: v} do
    now = String.to_integer(v["timestamp"])
    sig = signed(v)
    refute Webhook.verify(v["body"] <> " ", sig, v["timestamp"], v["secret"], now: now)
    refute Webhook.verify(v["body"], sig, v["timestamp"], "outro", now: now)
    refute Webhook.verify(v["body"], String.upcase(sig), v["timestamp"], v["secret"], now: now)

    refute Webhook.verify(v["body"], binary_part(sig, 0, 10), v["timestamp"], v["secret"],
             now: now
           )

    refute Webhook.verify(v["body"], "", v["timestamp"], v["secret"], now: now)
  end

  test "cabeçalhos ausentes ou malformados", %{valid: v} do
    now = String.to_integer(v["timestamp"])
    refute Webhook.verify(v["body"], nil, v["timestamp"], v["secret"], now: now)
    refute Webhook.verify(v["body"], signed(v), nil, v["secret"], now: now)
    refute Webhook.verify(v["body"], signed(v), "abc", v["secret"], now: now)
    refute Webhook.verify(v["body"], signed(v), "12.5", v["secret"], now: now)
  end
end
