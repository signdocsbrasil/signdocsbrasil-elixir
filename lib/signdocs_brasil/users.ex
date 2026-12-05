defmodule SignDocsBrasil.Users do
  @moduledoc """
  Cadastro biométrico (imagem de referência) de usuários, por `userExternalId`.
  """

  use SignDocsBrasil.Resource

  @doc """
  Cadastra ou substitui a imagem de referência
  (`PUT /v1/users/{userExternalId}/enrollment`).

  `params`: `%{image: base64, cpf: "..."}` e, opcionalmente, `source` e
  `dryRun`.
  """
  @spec enroll(Client.t(), String.t(), map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def enroll(client, user_external_id, params, opts \\ []) when is_map(params) do
    HTTP.request(client, :put, "/v1/users/#{HTTP.seg(user_external_id)}/enrollment",
      json: params,
      opts: opts
    )
  end

  @doc "Situação do cadastro (`GET /v1/users/{userExternalId}/enrollment`)."
  @spec get_enrollment(Client.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get_enrollment(client, user_external_id, opts \\ []) do
    HTTP.request(client, :get, "/v1/users/#{HTTP.seg(user_external_id)}/enrollment", opts: opts)
  end

  @doc "Remove o cadastro (`DELETE /v1/users/{userExternalId}/enrollment`)."
  @spec delete_enrollment(Client.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def delete_enrollment(client, user_external_id, opts \\ []) do
    HTTP.request(client, :delete, "/v1/users/#{HTTP.seg(user_external_id)}/enrollment",
      opts: opts
    )
  end

  defbang(:enroll, 4, 1)
  defbang(:get_enrollment, 3, 1)
  defbang(:delete_enrollment, 3, 1)
end
