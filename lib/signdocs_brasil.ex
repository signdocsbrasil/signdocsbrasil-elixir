defmodule SignDocsBrasil do
  @moduledoc """
  SDK oficial em Elixir da API de assinatura eletrônica **SignDocs Brasil**.

      client = SignDocsBrasil.new(client_id: "...", client_secret: "...", environment: :hml)
      {:ok, session} = SignDocsBrasil.SigningSessions.create(client, %{...})

  ## Convenções

    * Todas as funções recebem o `SignDocsBrasil.Client` como primeiro argumento
      e devolvem `{:ok, resultado}` ou `{:error, %SignDocsBrasil.Error{}}`. Cada
      uma tem uma variante `!` que devolve o resultado e levanta o erro.
    * **Requisições** são mapas com os nomes de campo da API (camelCase), com
      chaves atom ou string: `%{signer: %{userExternalId: "u-1"}}` ou
      `%{"signer" => %{"userExternalId" => "u-1"}}`. O SDK não renomeia nem
      valida campos: o contrato é o da especificação OpenAPI.
    * **Respostas** são mapas decodificados do JSON com **chaves string**,
      exatamente como a API devolve (`session["clientSecret"]`). Não criamos
      atoms a partir de dados da rede.
    * Opções por chamada (último argumento): `:timeout` (ms) e, nas rotas que
      aceitam idempotência, `:idempotency_key`. Sem ela, o SDK gera um UUID v4
      por chamada, mantido em todas as novas tentativas automáticas.

  ## Recursos

    * `SignDocsBrasil.SigningSessions` - Assinatura Expressa.
    * `SignDocsBrasil.Envelopes` - vários signatários no mesmo documento.
    * `SignDocsBrasil.Transactions` - API de transações (controle fino).
    * `SignDocsBrasil.Documents` - upload inline ou pré-assinado.
    * `SignDocsBrasil.Verify` - verificação pública e de PDFs.
    * `SignDocsBrasil.Webhooks` e `SignDocsBrasil.Webhook` (verificação de assinatura).
    * `SignDocsBrasil.Users` - cadastro biométrico.
    * `SignDocsBrasil.Health`.
  """

  @version Mix.Project.config()[:version]

  @doc "Versão do SDK (lida do `mix.exs` em tempo de compilação)."
  @spec version() :: String.t()
  def version, do: @version

  @doc "Valor do cabeçalho `User-Agent` enviado em toda requisição."
  @spec user_agent() :: String.t()
  def user_agent, do: "signdocs-brasil-elixir/" <> @version

  @doc "Cria um cliente. Veja `SignDocsBrasil.Client` para as opções."
  @spec new(keyword()) :: SignDocsBrasil.Client.t()
  defdelegate new(opts), to: SignDocsBrasil.Client
end
