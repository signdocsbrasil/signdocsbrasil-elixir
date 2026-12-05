# SignDocs Brasil para Elixir

> Official Elixir SDK for the SignDocs Brasil e-signature API (OAuth2, signing sessions, envelopes, transactions, webhooks).

SDK oficial em Elixir da API de assinatura eletrônica [SignDocs Brasil](https://signdocs.com.br).
Cuida do token OAuth2 (com cache e renovação), das novas tentativas em erros
transitórios, da idempotência nas criações e da verificação de webhooks.

- Documentação da API: <https://docs.signdocs.com.br>
- Ambientes: homologação `https://api-hml.signdocs.com.br` (padrão do SDK) e produção `https://api.signdocs.com.br`

## Instalação

```elixir
def deps do
  [
    {:signdocs_brasil, "~> 0.1"}
  ]
end
```

Requer Elixir 1.15+ e OTP 25+. Dependências: `req` e `jason`. O modo
`private_key_jwt` (ES256) usa só `:public_key`/`:crypto` do OTP, sem
dependência extra.

## Configuração

```elixir
client =
  SignDocsBrasil.new(
    client_id: System.fetch_env!("SIGNDOCS_CLIENT_ID"),
    client_secret: System.fetch_env!("SIGNDOCS_CLIENT_SECRET"),
    environment: :hml          # :hml (padrão) ou :prod
  )
```

Com chave privada (`private_key_jwt`, ES256) no lugar do segredo:

```elixir
client =
  SignDocsBrasil.new(
    client_id: "...",
    private_key: File.read!("signdocs-ec-p256.pem"),
    kid: "minha-chave-1",
    environment: :prod
  )
```

Outras opções: `:base_url`, `:scopes`, `:timeout` (ms, padrão 30 000),
`:connect_timeout`, `:max_retries` (padrão 5) e `:req_options` (repassadas ao
`Req`). Veja `SignDocsBrasil.Client`. Guarde as credenciais em variáveis de
ambiente ou num cofre de segredos; `inspect/1` do cliente não mostra o segredo
nem a chave.

## Convenções

- Toda função devolve `{:ok, resultado}` ou `{:error, %SignDocsBrasil.Error{}}`
  e tem uma variante `!` que devolve o resultado e levanta o erro.
- **Requisições**: mapas com os nomes de campo da API (camelCase), chaves atom
  ou string, sem conversão. O contrato é o da especificação OpenAPI.
- **Respostas**: mapas com **chaves string**, como a API devolve
  (`session["clientSecret"]`). O SDK não cria atoms a partir de dados da rede.
- Erros RFC 7807 viram `%SignDocsBrasil.Error{status, type, title, detail, code, retryable}`.
  Trate por `code` quando houver.

### O que o SDK faz por você

- **Token**: `POST /oauth2/token` (`client_credentials`), em cache por
  `client_id` + URL + escopos, compartilhado no nó e renovado 30 s antes de
  expirar. Um `401` invalida o token, busca outro e repete a chamada uma vez.
- **Novas tentativas**: em `429` (respeita `Retry-After`), `502`, `503`, `504` e
  falhas de rede, com backoff exponencial e jitter (no máximo 60 s no total).
  Só em requisições idempotentes (`GET`, `PUT`, `DELETE`) ou `POST` com
  `X-Idempotency-Key`, ou quando a API marca o erro com `retryable: true`.
- **Idempotência**: criações (`SigningSessions.create`, `Envelopes.create`,
  `Envelopes.add_session`, `Transactions.create`, `SigningSessions.resend_invite`,
  `Verify.document`) enviam um UUID v4 em `X-Idempotency-Key`, o mesmo em todas
  as tentativas. Passe `idempotency_key: "..."` para usar a sua.

## Exemplos

### Sessão de assinatura com convite por e-mail

Com `owner`, a própria SignDocs envia o convite para `signer.email` (quando
diferente de `owner.email`) e avisa o solicitante a cada assinatura concluída.

```elixir
pdf = File.read!("contrato.pdf")

{:ok, session} =
  SignDocsBrasil.SigningSessions.create(client, %{
    purpose: "DOCUMENT_SIGNATURE",
    policy: %{profile: "CLICK_ONLY"},
    signer: %{
      name: "Maria Souza",
      email: "maria@example.com",
      cpf: "52998224725",
      userExternalId: "cliente-123"
    },
    document: %{content: Base.encode64(pdf), filename: "contrato.pdf"},
    owner: %{email: "juridico@suaempresa.com.br", name: "Jurídico"},
    locale: "pt-BR",
    expiresInMinutes: 1440
  })

session["sessionId"]   # guarde para acompanhar
session["inviteSent"]  # true quando a SignDocs enviou o e-mail
```

> [!WARNING]
> **`url` + `clientSecret` são a credencial do signatário.** Quem tiver o link
> (`{url}?cs={clientSecret}`, montado por `SignDocsBrasil.SigningSessions.signing_url/1`)
> assina no lugar dele. Não registre esses valores em log, não os grave em
> texto aberto, não os mostre a ninguém além do próprio signatário. O mesmo
> vale para as respostas de `Envelopes.add_session`, `SigningSessions.link` e
> `SigningSessions.resend_invite`.

Sem `owner`, nenhum e-mail sai: entregue você mesmo o link ao signatário, por
um canal dele:

```elixir
link = SignDocsBrasil.SigningSessions.signing_url(session)
```

### Acompanhar até concluir (polling)

```elixir
case SignDocsBrasil.SigningSessions.wait_for_completion(client, session["sessionId"],
       poll_interval: 5_000,
       timeout: 600_000
     ) do
  {:ok, %{"status" => "COMPLETED", "evidenceId" => evidence_id}} -> {:assinado, evidence_id}
  {:ok, %{"status" => other}} -> {:encerrada, other}           # CANCELLED, EXPIRED, FAILED
  {:error, %SignDocsBrasil.Error{kind: :timeout}} -> :ainda_pendente
end
```

Em produção prefira webhooks (`SIGNING_SESSION.COMPLETED`); o polling serve
para scripts e testes.

### Baixar o PDF assinado

```elixir
{:ok, urls} = SignDocsBrasil.Transactions.download(client, session["transactionId"])

# URL pré-assinada, expira em urls["expiresIn"] segundos; não leva o token da API
signed_pdf = Req.get!(urls["signedUrl"]).body
File.write!("contrato-assinado.pdf", signed_pdf)
```

Para documentos que não são PDF, a assinatura vem separada em `urls["signatureUrl"]` (`.p7s`).

### Envelope com dois signatários

```elixir
alias SignDocsBrasil.Envelopes

{:ok, envelope} =
  Envelopes.create(client, %{
    signingMode: "SEQUENTIAL",          # ou "PARALLEL"
    totalSigners: 2,
    document: %{content: Base.encode64(pdf), filename: "contrato.pdf"},
    owner: %{email: "juridico@suaempresa.com.br", name: "Jurídico"}
  })

signers = [
  %{name: "Maria Souza", email: "maria@example.com", cpf: "52998224725", userExternalId: "maria"},
  %{name: "João Lima", email: "joao@example.com", cpf: "11144477735", userExternalId: "joao"}
]

sessions =
  for {signer, index} <- Enum.with_index(signers, 1) do
    Envelopes.add_session!(client, envelope["envelopeId"], %{
      signerIndex: index,
      signer: signer,
      policy: %{profile: "CLICK_ONLY"}
    })
  end

# Depois que todos assinarem:
{:ok, %{"status" => "COMPLETED"}} = Envelopes.get(client, envelope["envelopeId"])
{:ok, stamp} = Envelopes.combined_stamp(client, envelope["envelopeId"])
File.write!("contrato-envelope.pdf", Req.get!(stamp["downloadUrl"]).body)
```

Cada `add_session` gera a sua própria chave de idempotência. Se passar
`idempotency_key:`, use uma **diferente por signatário**: a API guarda a
resposta por chave e caminho, e todos os signatários do envelope usam o
mesmo caminho.

### Listar com paginação

```elixir
SignDocsBrasil.SigningSessions.stream(client, status: "COMPLETED", limit: 50)
|> Stream.map(& &1["sessionId"])
|> Enum.take(200)

{:ok, page} = SignDocsBrasil.Transactions.list(client, status: "COMPLETED", limit: 25)
{:ok, next} = SignDocsBrasil.Transactions.list(client, status: "COMPLETED", nextToken: page["nextToken"])
```

### Webhooks

```elixir
{:ok, webhook} =
  SignDocsBrasil.Webhooks.create(client, %{
    url: "https://suaempresa.com.br/webhooks/signdocs",
    events: ["SIGNING_SESSION.COMPLETED", "ENVELOPE.ALL_SIGNED"]
  })

webhook["secret"]  # devolvido uma única vez: guarde num cofre de segredos
```

Verificação da entrega (cabeçalhos `X-SignDocs-Signature` e `X-SignDocs-Timestamp`, HMAC-SHA256
sobre `"{timestamp}.{corpo bruto}"`, tolerância padrão de 300 s, comparação em
tempo constante):

```elixir
SignDocsBrasil.Webhook.verify(raw_body, signature, timestamp, secret)
# => true | false
```

Use o **corpo bruto** da requisição. Com Plug/Phoenix, guarde-o com um
`:body_reader` no `Plug.Parsers`:

```elixir
defmodule MyAppWeb.CacheBodyReader do
  def read_body(conn, opts) do
    {:ok, body, conn} = Plug.Conn.read_body(conn, opts)
    {:ok, body, Plug.Conn.assign(conn, :raw_body, body)}
  end
end

# no endpoint:
plug Plug.Parsers,
  parsers: [:json],
  json_decoder: Jason,
  body_reader: {MyAppWeb.CacheBodyReader, :read_body, []}

# no controller:
def signdocs(conn, params) do
  [signature] = Plug.Conn.get_req_header(conn, "x-signdocs-signature")
  [timestamp] = Plug.Conn.get_req_header(conn, "x-signdocs-timestamp")
  secret = Application.fetch_env!(:my_app, :signdocs_webhook_secret)

  if SignDocsBrasil.Webhook.verify(conn.assigns.raw_body, signature, timestamp, secret) do
    # processe params["eventType"] de forma idempotente, usando params["id"]
    send_resp(conn, 200, "ok")
  else
    send_resp(conn, 401, "assinatura inválida")
  end
end
```

### Tratamento de erros

```elixir
case SignDocsBrasil.Transactions.get(client, "tx-inexistente") do
  {:ok, tx} -> tx
  {:error, %SignDocsBrasil.Error{status: 404}} -> nil
  {:error, %SignDocsBrasil.Error{code: "TIMESTAMP_UNAVAILABLE", retry_after: s}} -> {:tente_em, s}
  {:error, %SignDocsBrasil.Error{kind: kind} = e} when kind in [:transport, :timeout] -> raise e
end
```

## Recursos disponíveis

| Módulo | Funções |
|---|---|
| `SignDocsBrasil.SigningSessions` | `create`, `status`, `get`, `list`, `stream`, `cancel`, `resend_invite`, `link`, `wait_for_completion`, `signing_url` |
| `SignDocsBrasil.Envelopes` | `create`, `add_session`, `get`, `cancel`, `combined_stamp` |
| `SignDocsBrasil.Transactions` | `create`, `get`, `list`, `stream`, `cancel`, `finalize`, `download`, `evidence` |
| `SignDocsBrasil.Documents` | `upload`, `presign`, `put_presigned`, `confirm` |
| `SignDocsBrasil.Verify` | `evidence`, `downloads`, `envelope`, `document` |
| `SignDocsBrasil.Webhooks` | `create`, `list`, `delete`, `test` |
| `SignDocsBrasil.Webhook` | `verify`, `sign` |
| `SignDocsBrasil.Users` | `enroll`, `get_enrollment`, `delete_enrollment` |
| `SignDocsBrasil.Health` | `check`, `history` |

`Verify.document/3` exige o escopo `verification:write`, fora dos escopos
padrão: crie o cliente com `scopes: SignDocsBrasil.Client.default_scopes() ++ ["verification:write"]`.

## Desenvolvimento

```sh
mix deps.get
mix test
mix format --check-formatted
mix credo --strict
mix docs
```

Os testes usam `Req.Test` e as fixtures JSON compartilhadas com os demais SDKs
oficiais (`test/fixtures`).

## Licença

MIT. Veja [LICENSE](LICENSE).
