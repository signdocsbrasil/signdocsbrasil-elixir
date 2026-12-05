# Changelog

Todas as mudanças relevantes deste projeto são registradas aqui. O formato segue
[Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/) e o projeto usa
[Versionamento Semântico](https://semver.org/lang/pt-BR/).

## [0.1.0] - não lançada

### Adicionado

- Cliente `SignDocsBrasil.Client` com ambientes `:hml` (padrão) e `:prod`,
  `client_secret` ou `private_key_jwt` (ES256 com `:public_key`, sem dependência extra).
- Token OAuth2 `client_credentials` em cache ETS por `client_id` + URL + escopos,
  renovado 30 s antes de expirar, com uma única requisição de token por vez e
  renovação automática em `401`.
- Novas tentativas em `429` (com `Retry-After`), `502`, `503`, `504` e falhas de
  rede, com backoff exponencial e jitter, só para requisições idempotentes ou com
  `X-Idempotency-Key` (ou erros marcados `retryable: true`).
- `X-Idempotency-Key` automático (UUID v4) nas criações.
- Erros RFC 7807 em `%SignDocsBrasil.Error{}`; variantes `!` em todas as funções.
- Recursos: `SigningSessions`, `Envelopes`, `Transactions`, `Documents`, `Verify`,
  `Webhooks`, `Users`, `Health`, com streams de paginação.
- `SignDocsBrasil.Webhook.verify/4` (HMAC-SHA256, tolerância de timestamp,
  comparação em tempo constante).
