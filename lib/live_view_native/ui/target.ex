defmodule LiveViewNative.UI.Target do
  @moduledoc """
  The platform an app is running on, or being built for.

  The targets are `:web`, `:linux`, `:windows`, `:macos`, `:android` and
  `:ios` (`all/0`). Each belongs to one family (`family/1`): `:web`,
  `:desktop` or `:mobile`.

  `current/0` reads `Application.get_env(:live_view_native, :target)`. That
  key is written by `mix ui.run` and by the `sys.config` of a release built
  with `mix ui.package`. When it is unset the target is `:web`, so an app
  started with `mix phx.server`, `iex -S mix` or `mix test` behaves exactly
  as before.

  ## Who may use it

  This module is for the framework, the platform shells and optional
  overrides. **A screen or component must not branch on it.** Screens adapt
  to the window size and the input type (`LiveViewNative.UI.Adaptive`), never
  to the platform name. Any override that does read the target must have a
  working default for every other target. `mix ui.check` (R-094) will
  enforce this rule.

  ## Examples

      iex> LiveViewNative.UI.Target.all()
      [:web, :linux, :windows, :macos, :android, :ios]

      iex> LiveViewNative.UI.Target.family(:macos)
      :desktop

      iex> LiveViewNative.UI.Target.parse("ios")
      {:ok, :ios}

      iex> LiveViewNative.UI.Target.parse("tv")
      {:error, "unknown platform \\"tv\\"; valid platforms are: web, linux, windows, macos, android, ios"}
  """

  @type t :: :web | :linux | :windows | :macos | :android | :ios
  @type family :: :web | :desktop | :mobile

  @all [:web, :linux, :windows, :macos, :android, :ios]
  @names Enum.map(@all, &{Atom.to_string(&1), &1})
  @valid "valid platforms are: " <> Enum.map_join(@all, ", ", &Atom.to_string/1)

  @doc "Returns every target, in a fixed order."
  @spec all() :: [t(), ...]
  def all, do: @all

  @doc """
  Returns the running target.

  It is `Application.get_env(:live_view_native, :target)`, or `:web` when the
  key is unset. A configured value outside `all/0` raises `ArgumentError`,
  so a misconfigured app fails loudly instead of running as the Web.
  """
  @spec current() :: t()
  def current do
    case Application.get_env(:live_view_native, :target, :web) do
      target when target in @all ->
        target

      other ->
        raise ArgumentError,
              "config :live_view_native, :target is #{inspect(other)}; " <>
                "expected one of #{inspect(@all)}"
    end
  end

  @doc """
  Returns the family of a target: `:web`, `:desktop` or `:mobile`.

  Any argument outside `all/0` raises `FunctionClauseError`.
  """
  @spec family(t()) :: family()
  def family(:web), do: :web
  def family(target) when target in [:linux, :windows, :macos], do: :desktop
  def family(target) when target in [:android, :ios], do: :mobile

  @doc "Returns the family of `current/0`."
  @spec family() :: family()
  def family, do: family(current())

  @doc """
  Turns a platform name from the command line into a target.

  The match is exact and case-sensitive. The message of an error lists every
  valid platform. No atom is ever created from the input.
  """
  @spec parse(term()) :: {:ok, t()} | {:error, String.t()}
  def parse(name) when is_binary(name) do
    case List.keyfind(@names, name, 0) do
      {_, target} -> {:ok, target}
      nil -> {:error, "unknown platform #{inspect(name)}; " <> @valid}
    end
  end

  def parse(_other), do: {:error, "expected a platform name; " <> @valid}
end
