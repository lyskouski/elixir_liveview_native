defmodule LiveViewNative.UI.Transition.NoTransition do
  @moduledoc """
  A screen switch with no motion, like Kivy's `NoTransition`. The new
  screen appears at once.

  Fields:

    * `:duration` - always `0`.

  This is the default of `LiveViewNative.UI.ScreenManager` and
  `LiveViewNative.UI.ScreenHost`, so a host without a `:transition`
  option renders no transition class. See `LiveViewNative.UI.Transition`
  for the accessibility notes.
  """

  defstruct duration: 0

  @typedoc "A transition without motion."
  @type t :: %__MODULE__{duration: 0}

  @doc """
  Returns a `NoTransition`.

  Accepts `duration: 0` only, because a "no transition" that lasts is a
  contradiction.

      iex> LiveViewNative.UI.Transition.NoTransition.new()
      %LiveViewNative.UI.Transition.NoTransition{duration: 0}

  Raises `ArgumentError` for an unknown option, a `:duration` other than
  `0`, or a value that is not a keyword list.
  """
  @spec new(keyword()) :: t()
  def new(opts \\ []), do: LiveViewNative.UI.Transition.__new__(__MODULE__, opts)
end
