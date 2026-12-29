defmodule LiveViewNative.UI.Transition.SlideTransition do
  @moduledoc """
  The new screen slides in, like Kivy's `SlideTransition`.

  Fields:

    * `:direction` - `:left` (the default), `:right`, `:up` or `:down`. As
      in Kivy, it is the direction the new screen moves in: `:left` means
      the new screen moves toward the left, so it enters from the right
      edge.
    * `:duration` - milliseconds, an integer from `0` to `5000`. Defaults
      to `400` (Kivy's `0.4` s).

  On the Web it renders the classes `lvn-transition
  lvn-transition--slide-<direction>`
  (`LiveViewNative.UI.HTMLRenderer.transition_classes/1`). Only the
  entering screen moves, by a short distance (2 rem) with a fade, so the
  layout after the animation is the layout with no transition (WCAG
  1.4.10). `LiveViewNative.UI.ScreenManager.pop/2` plays the opposite
  direction by default (`LiveViewNative.UI.Transition.reverse/1`).
  """

  defstruct direction: :left, duration: 400

  @typedoc "A slide in one of four directions."
  @type t :: %__MODULE__{direction: :left | :right | :up | :down, duration: 0..5000}

  @doc """
  Returns a `SlideTransition`.

      iex> LiveViewNative.UI.Transition.SlideTransition.new(direction: :up)
      %LiveViewNative.UI.Transition.SlideTransition{direction: :up, duration: 400}

  Options: `:direction` and `:duration`. Raises `ArgumentError` for an
  unknown option, a `:direction` outside `[:left, :right, :up, :down]`, a
  `:duration` that is not an integer from `0` to `5000`, or a value that
  is not a keyword list.
  """
  @spec new(keyword()) :: t()
  def new(opts \\ []), do: LiveViewNative.UI.Transition.__new__(__MODULE__, opts)
end
