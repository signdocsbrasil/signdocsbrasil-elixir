defmodule SignDocsBrasil.Application do
  @moduledoc false
  use Application

  @impl true
  def start(_type, _args) do
    children = [SignDocsBrasil.TokenCache]
    Supervisor.start_link(children, strategy: :one_for_one, name: SignDocsBrasil.Supervisor)
  end
end
