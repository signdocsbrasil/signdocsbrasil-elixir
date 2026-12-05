defmodule SignDocsBrasil.Error do
  @moduledoc """
  Erro devolvido (ou levantado, nas variantes `!`) pelas funções do SDK.

  Erros da API seguem o RFC 7807 (Problem Details). Os campos `type`, `title`,
  `status`, `detail`, `instance`, `code` e `retryable` vêm do corpo da resposta;
  outros campos do problema ficam em `extra` (mapa com chaves string).

  O campo `kind` diz a origem do erro:

    * `:api` - a API respondeu com status de erro (4xx/5xx).
    * `:authentication` - falha ao obter o token em `POST /oauth2/token`.
    * `:transport` - falha de rede (conexão recusada, DNS, TLS...).
    * `:timeout` - tempo esgotado (requisição ou espera de `wait_for_completion`).

  Prefira tratar erros por `code` (ex.: `"TIMESTAMP_UNAVAILABLE"`) em vez de
  interpretar `detail`, que é texto para pessoas.
  """

  @known ~w(type title status detail instance code retryable)

  defexception kind: :api,
               status: nil,
               type: nil,
               title: nil,
               detail: nil,
               instance: nil,
               code: nil,
               retryable: false,
               retry_after: nil,
               extra: %{},
               reason: nil,
               message: nil

  @type kind :: :api | :authentication | :transport | :timeout

  @type t :: %__MODULE__{
          kind: kind(),
          status: integer() | nil,
          type: String.t() | nil,
          title: String.t() | nil,
          detail: String.t() | nil,
          instance: String.t() | nil,
          code: String.t() | nil,
          retryable: boolean(),
          retry_after: non_neg_integer() | nil,
          extra: map(),
          reason: term(),
          message: String.t() | nil
        }

  @impl true
  def message(%__MODULE__{message: msg}) when is_binary(msg), do: msg

  def message(%__MODULE__{kind: :api} = e) do
    base = "HTTP #{e.status}: #{e.detail || e.title}"
    if e.code, do: base <> " (#{e.code})", else: base
  end

  def message(%__MODULE__{} = e), do: "#{e.kind}: #{inspect(e.reason)}"

  @doc """
  Constrói um erro `:api` a partir do status, do corpo (já decodificado ou
  texto) e do valor de `Retry-After` em segundos.
  """
  @spec from_response(integer(), term(), non_neg_integer() | nil) :: t()
  def from_response(status, body, retry_after \\ nil)

  def from_response(status, %{"type" => _} = body, retry_after) do
    %__MODULE__{
      kind: :api,
      status: int_or(body["status"], status),
      type: body["type"],
      title: body["title"],
      detail: body["detail"],
      instance: body["instance"],
      code: if(is_binary(body["code"]), do: body["code"]),
      retryable: body["retryable"] == true,
      retry_after: retry_after,
      extra: Map.drop(body, @known)
    }
  end

  def from_response(status, body, retry_after) do
    %__MODULE__{
      kind: :api,
      status: status,
      type: "https://api.signdocs.com.br/errors/#{status}",
      title: "HTTP #{status}",
      detail: if(is_binary(body) and body != "", do: body),
      retry_after: retry_after,
      extra: if(is_map(body), do: body, else: %{})
    }
  end

  defp int_or(v, _default) when is_integer(v), do: v
  defp int_or(_, default), do: default
end
