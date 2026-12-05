defmodule SignDocsBrasil.MixProject do
  use Mix.Project

  @version "0.1.0"
  @source_url "https://github.com/signdocsbrasil/signdocsbrasil-elixir"

  def project do
    [
      app: :signdocs_brasil,
      version: @version,
      elixir: "~> 1.15",
      start_permanent: Mix.env() == :prod,
      elixirc_paths: elixirc_paths(Mix.env()),
      deps: deps(),
      description: "SDK oficial em Elixir da API de assinatura eletrônica SignDocs Brasil.",
      package: package(),
      docs: docs(),
      name: "SignDocsBrasil",
      source_url: @source_url
    ]
  end

  def application do
    [
      extra_applications: [:logger, :crypto, :public_key],
      mod: {SignDocsBrasil.Application, []}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      {:req, "~> 0.5"},
      {:jason, "~> 1.4"},
      {:plug, "~> 1.15", only: :test},
      {:ex_doc, "~> 0.34", only: :dev, runtime: false},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false}
    ]
  end

  defp package do
    [
      name: "signdocs_brasil",
      licenses: ["MIT"],
      links: %{
        "GitHub" => @source_url,
        "Documentação da API" => "https://docs.signdocs.com.br"
      },
      files: ~w(lib mix.exs README.md CHANGELOG.md LICENSE .formatter.exs)
    ]
  end

  defp docs do
    [
      main: "readme",
      source_ref: "v#{@version}",
      extras: ["README.md", "CHANGELOG.md", "LICENSE"],
      groups_for_modules: [
        Recursos: [
          SignDocsBrasil.SigningSessions,
          SignDocsBrasil.Envelopes,
          SignDocsBrasil.Transactions,
          SignDocsBrasil.Documents,
          SignDocsBrasil.Verify,
          SignDocsBrasil.Webhooks,
          SignDocsBrasil.Users,
          SignDocsBrasil.Health
        ],
        Núcleo: [
          SignDocsBrasil.Client,
          SignDocsBrasil.Error,
          SignDocsBrasil.Webhook,
          SignDocsBrasil.TokenCache
        ]
      ]
    ]
  end
end
