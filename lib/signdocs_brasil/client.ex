defmodule SignDocsBrasil.Client do
  @moduledoc """
  Configuração de um cliente da API SignDocs Brasil.

  Crie com `SignDocsBrasil.new/1` (ou `SignDocsBrasil.Client.new/1`) e passe a
  struct como primeiro argumento das funções dos recursos.

  ## Opções

    * `:client_id` (obrigatório) - client ID OAuth2.
    * `:client_secret` - segredo OAuth2 (modo `client_secret`).
    * `:private_key` - chave privada EC P-256 em PEM (modo `private_key_jwt`,
      ES256). Exige `:kid`. Mutuamente exclusiva com `:client_secret`.
    * `:kid` - identificador da chave pública cadastrada.
    * `:environment` - `:hml` (padrão) ou `:prod`.
    * `:base_url` - URL base explícita; tem precedência sobre `:environment`.
    * `:scopes` - escopos OAuth2. Padrão: `#{inspect(["transactions:read", "transactions:write", "steps:write", "evidence:read", "webhooks:write"])}`.
      Para `SignDocsBrasil.Verify.document/3` inclua `"verification:write"`.
    * `:timeout` - tempo máximo de espera da resposta, em ms. Padrão `30_000`.
    * `:connect_timeout` - tempo máximo de conexão, em ms. Padrão `10_000`.
    * `:max_retries` - novas tentativas para erros transitórios. Padrão `5`.
    * `:req_options` - opções extras repassadas ao `Req` (ex.: `plug:` em testes).

  A struct não exibe `:client_secret` nem `:private_key` em `inspect/1`.
  """

  @environments %{
    prod: "https://api.signdocs.com.br",
    hml: "https://api-hml.signdocs.com.br"
  }

  @default_scopes [
    "transactions:read",
    "transactions:write",
    "steps:write",
    "evidence:read",
    "webhooks:write"
  ]

  @derive {Inspect, except: [:client_secret, :private_key, :sleep_fun]}
  @enforce_keys [:client_id, :base_url]
  defstruct client_id: nil,
            client_secret: nil,
            private_key: nil,
            kid: nil,
            base_url: nil,
            scopes: @default_scopes,
            timeout: 30_000,
            connect_timeout: 10_000,
            max_retries: 5,
            retry_base_delay: 1_000,
            max_retry_delay: 30_000,
            max_retry_duration: 60_000,
            req_options: [],
            sleep_fun: &Process.sleep/1

  @type t :: %__MODULE__{
          client_id: String.t(),
          client_secret: String.t() | nil,
          private_key: String.t() | nil,
          kid: String.t() | nil,
          base_url: String.t(),
          scopes: [String.t()],
          timeout: pos_integer(),
          connect_timeout: pos_integer(),
          max_retries: non_neg_integer(),
          retry_base_delay: non_neg_integer(),
          max_retry_delay: non_neg_integer(),
          max_retry_duration: non_neg_integer(),
          req_options: keyword(),
          sleep_fun: (non_neg_integer() -> any())
        }

  @doc "URLs base conhecidas por ambiente."
  @spec environments() :: %{atom() => String.t()}
  def environments, do: @environments

  @doc "Escopos OAuth2 pedidos por padrão."
  @spec default_scopes() :: [String.t()]
  def default_scopes, do: @default_scopes

  @doc """
  Cria e valida um cliente. Levanta `ArgumentError` se a configuração for inválida.
  """
  @spec new(keyword()) :: t()
  def new(opts) when is_list(opts) do
    validate_credentials!(opts)

    fields =
      opts
      |> Keyword.drop([:environment, :base_url])
      |> Keyword.put(:base_url, resolve_base_url!(opts))

    known = Map.keys(%__MODULE__{client_id: "", base_url: ""}) -- [:__struct__]

    case Keyword.keys(fields) -- known do
      [] -> struct!(__MODULE__, fields)
      unknown -> raise ArgumentError, "opções desconhecidas: #{inspect(unknown)}"
    end
  end

  defp validate_credentials!(opts) do
    unless present?(opts[:client_id]), do: raise(ArgumentError, ":client_id é obrigatório")

    case {present?(opts[:client_secret]), present?(opts[:private_key]), present?(opts[:kid])} do
      {true, true, _} ->
        raise ArgumentError, "use :client_secret OU :private_key + :kid, não ambos"

      {true, false, _} ->
        :ok

      {false, true, true} ->
        :ok

      {false, true, false} ->
        raise ArgumentError, ":kid é obrigatório quando :private_key é usado"

      _ ->
        raise ArgumentError, "informe :client_secret ou :private_key + :kid"
    end
  end

  defp resolve_base_url!(opts) do
    url = opts[:base_url]
    env = Keyword.get(opts, :environment, :hml)

    cond do
      present?(url) ->
        String.trim_trailing(url, "/")

      not is_nil(url) ->
        raise ArgumentError, ":base_url inválida: #{inspect(url)}"

      Map.has_key?(@environments, env) ->
        Map.fetch!(@environments, env)

      true ->
        raise ArgumentError, ":environment deve ser :hml ou :prod, recebido: #{inspect(env)}"
    end
  end

  defp present?(v), do: is_binary(v) and v != ""
end
