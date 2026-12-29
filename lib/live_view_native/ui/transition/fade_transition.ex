defmodule LiveViewNative.UI.Transition.FadeTransition do
  @moduledoc """
  The new screen fades in, like Kivy's `FadeTransition`.

  Fields:

    * `:duration` - milliseconds, an integer from `0` to `5000`. Defaults
      to `400` (Kivy's `0.4` s).

  On the Web it renders the classes `lvn-transition lvn-transition--fade`
  (`LiveViewNative.UI.HTMLRenderer.transition_classes/1`). The opacity
  rises once from `0` to `1` with no intermediate step, so nothing
  flashes (WCAG 2.3.1). See `LiveViewNative.UI.Transition` for the other
  accessibility notes.
  """

  defstruct duration: 400

  @typedoc "A fade-in."
  @type t :: %__MODULE__{duration: 0..5000}

  @doc """
  Returns a `FadeTransition`.

      iex> LiveViewNative.UI.Transition.FadeTransition.new(duration: 250)
      %LiveViewNative.UI.Transition.FadeTransition{duration: 250}

  Options: `:duration`. Raises `ArgumentError` for an unknown option, a
  `:duration` that is not an integer from `0` to `5000`, or a value that
  is not a keyword list.
  """
  @spec new(keyword()) :: t()
  def new(opts \\ []), do: LiveViewNative.UI.Transition.__new__(__MODULE__, opts)
end
