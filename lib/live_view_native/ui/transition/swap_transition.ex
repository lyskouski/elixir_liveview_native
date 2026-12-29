defmodule LiveViewNative.UI.Transition.SwapTransition do
  @moduledoc """
  The new screen swaps in, an approximation of Kivy's `SwapTransition`.

  Fields:

    * `:duration` - milliseconds, an integer from `0` to `5000`. Defaults
      to `400` (Kivy's `0.4` s).

  Kivy moves both screens. Here only the entering screen animates: it
  scales up from 92 % and fades in. On the Web it renders the classes
  `lvn-transition lvn-transition--swap`
  (`LiveViewNative.UI.HTMLRenderer.transition_classes/1`). See
  `LiveViewNative.UI.Transition` for the accessibility notes.
  """

  defstruct duration: 400

  @typedoc "A swap-in."
  @type t :: %__MODULE__{duration: 0..5000}

  @doc """
  Returns a `SwapTransition`.

      iex> LiveViewNative.UI.Transition.SwapTransition.new()
      %LiveViewNative.UI.Transition.SwapTransition{duration: 400}

  Options: `:duration`. Raises `ArgumentError` for an unknown option, a
  `:duration` that is not an integer from `0` to `5000`, or a value that
  is not a keyword list.
  """
  @spec new(keyword()) :: t()
  def new(opts \\ []), do: LiveViewNative.UI.Transition.__new__(__MODULE__, opts)
end
