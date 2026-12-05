defmodule SignDocsBrasil.Auth do
  @moduledoc false
  # OAuth2 client_credentials em POST /oauth2/token, com client_secret ou
  # private_key_jwt (ES256, implementado com :public_key/:crypto, sem dependência
  # externa).

  alias SignDocsBrasil.{Client, Error, HTTP, TokenCache}

  @p256 {1, 2, 840, 10_045, 3, 1, 7}
  @assertion_type "urn:ietf:params:oauth:client-assertion-type:jwt-bearer"

  @spec cache_key(Client.t()) :: String.t()
  def cache_key(%Client{} = c), do: TokenCache.derive_key(c.client_id, c.base_url, c.scopes)

  @spec access_token(Client.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def access_token(%Client{} = client) do
    TokenCache.fetch(cache_key(client), fn -> fetch_token(client) end)
  end

  @spec invalidate(Client.t()) :: :ok
  def invalidate(%Client{} = client), do: TokenCache.invalidate(cache_key(client))

  @doc false
  def token_url(%Client{base_url: base}), do: base <> "/oauth2/token"

  @doc false
  def fetch_token(%Client{} = client) do
    with {:ok, form} <- build_form(client) do
      case HTTP.raw_request(client, :post, "/oauth2/token", form: form) do
        {:ok, %{status: 200, body: %{"access_token" => token, "expires_in" => exp}}}
        when is_binary(token) and is_number(exp) ->
          {:ok, token, exp}

        {:ok, %{status: status, body: body, headers: headers}} ->
          err = Error.from_response(status, body, HTTP.retry_after(headers))
          {:error, %{err | kind: :authentication}}

        {:error, %Error{} = err} ->
          {:error, err}
      end
    end
  end

  defp build_form(%Client{client_secret: secret} = c) when is_binary(secret) and secret != "" do
    {:ok,
     [
       grant_type: "client_credentials",
       client_id: c.client_id,
       client_secret: secret,
       scope: Enum.join(c.scopes, " ")
     ]}
  end

  defp build_form(%Client{} = c) do
    case build_assertion(c) do
      {:ok, jwt} ->
        {:ok,
         [
           grant_type: "client_credentials",
           client_id: c.client_id,
           client_assertion_type: @assertion_type,
           client_assertion: jwt,
           scope: Enum.join(c.scopes, " ")
         ]}

      {:error, reason} ->
        {:error,
         %Error{
           kind: :authentication,
           reason: reason,
           message: "não foi possível assinar a asserção JWT: #{inspect(reason)}"
         }}
    end
  end

  @doc false
  # Monta a asserção JWT ES256 (RFC 7523) como os SDKs Python/TypeScript:
  # iss = sub = client_id, aud = URL do token, exp = iat + 300, jti aleatório.
  def build_assertion(%Client{} = c, now \\ System.system_time(:second)) do
    header = %{"alg" => "ES256", "typ" => "JWT", "kid" => c.kid}

    claims = %{
      "iss" => c.client_id,
      "sub" => c.client_id,
      "aud" => token_url(c),
      "iat" => now,
      "exp" => now + 300,
      "jti" => SignDocsBrasil.UUID.v4()
    }

    signing_input = b64(Jason.encode!(header)) <> "." <> b64(Jason.encode!(claims))

    with {:ok, key} <- decode_ec_key(c.private_key) do
      der = :public_key.sign(signing_input, :sha256, key)
      {:"ECDSA-Sig-Value", r, s} = :public_key.der_decode(:"ECDSA-Sig-Value", der)
      sig = <<r::unsigned-big-integer-size(256), s::unsigned-big-integer-size(256)>>
      {:ok, signing_input <> "." <> b64(sig)}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  defp decode_ec_key(pem) when is_binary(pem) do
    case :public_key.pem_decode(pem) do
      [entry | _] ->
        key = :public_key.pem_entry_decode(entry)

        cond do
          not (is_tuple(key) and elem(key, 0) == :ECPrivateKey) ->
            {:error, :not_an_ec_private_key}

          elem(key, 3) == {:namedCurve, @p256} ->
            {:ok, key}

          true ->
            {:error, :unsupported_curve_es256_requires_p256}
        end

      [] ->
        {:error, :invalid_pem}
    end
  end

  defp decode_ec_key(_), do: {:error, :missing_private_key}

  defp b64(bin), do: Base.url_encode64(bin, padding: false)
end
