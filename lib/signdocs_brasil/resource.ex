defmodule SignDocsBrasil.Resource do
  @moduledoc false
  # Gera as variantes `!` das funções dos recursos.

  defmacro __using__(_) do
    quote do
      import SignDocsBrasil.Resource, only: [defbang: 2, defbang: 3]
      alias SignDocsBrasil.{Client, Error, HTTP}
    end
  end

  @doc false
  defmacro defbang(name, arity, optional \\ 0) do
    for a <- (arity - optional)..arity do
      args = Macro.generate_arguments(a, __CALLER__.module)
      bang = :"#{name}!"

      doc =
        "Igual a `#{name}/#{a}`, mas devolve o mapa diretamente e levanta `SignDocsBrasil.Error` em caso de erro."

      quote do
        @doc unquote(doc)
        def unquote(bang)(unquote_splicing(args)) do
          SignDocsBrasil.Resource.unwrap!(unquote(name)(unquote_splicing(args)))
        end
      end
    end
  end

  @doc false
  def unwrap!({:ok, value}), do: value
  def unwrap!({:error, %SignDocsBrasil.Error{} = e}), do: raise(e)
end
