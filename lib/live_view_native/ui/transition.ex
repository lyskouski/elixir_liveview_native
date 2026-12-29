defmodule LiveViewNative.UI.Transition do
  @moduledoc """
  Screen transitions as plain data, in the style of Kivy's
  `ScreenManager.transition`. See `docs/adr/R-016.md`.

  A transition is one of four structs:

  | Struct | Fields and defaults | Kivy |
  |---|---|---|
  | `LiveViewNative.UI.Transition.NoTransition` | `duration: 0` | `NoTransition` |
  | `LiveViewNative.UI.Transition.FadeTransition` | `duration: 400` | `FadeTransition` |
  | `LiveViewNative.UI.Transition.SlideTransition` | `direction: :left, duration: 400` | `SlideTransition` |
  | `LiveViewNative.UI.Transition.SwapTransition` | `duration: 400` | `SwapTransition` |

  Build them with each module's `new/1`, which checks the options and
  raises `ArgumentError` with a message that names the problem.
  `duration` is an integer number of milliseconds from `0` to `5000`.

  `LiveViewNative.UI.ScreenManager` keeps a default transition and the
  transition of the last navigation (`LiveViewNative.UI.ScreenManager.transition/1`).
  `LiveViewNative.UI.ScreenHost` renders it on the Web with the classes of
  `LiveViewNative.UI.HTMLRenderer.transition_classes/1`. Native renderers
  (R-065) can map the same structs to their own animations.

      iex> alias LiveViewNative.UI.Transition
      iex> alias LiveViewNative.UI.Transition.SlideTransition
      iex> Transition.reverse(SlideTransition.new(direction: :up))
      %LiveViewNative.UI.Transition.SlideTransition{direction: :down, duration: 400}

  ## Differences from Kivy

    * A transition is **visual only**. The screen callbacks run before the
      animation starts, not after it ends as in Kivy, so focus and the
      announcement of the new screen never wait for an animation.
    * **Only the entering screen animates.** The host keeps one screen in
      the page, so a slide moves the new screen in by a short distance
      with a fade, and a swap scales and fades it in.
    * **"Back" plays the reverse.** `LiveViewNative.UI.ScreenManager.pop/2`
      uses `reverse/1` of the transition recorded by the push it undoes.
      Kivy does not reverse transitions itself.

  ## Accessibility

  A transition is neither a component nor an action; it changes how a
  screen switch looks (WCAG 2.1 AA):

    * It never delays callbacks, focus or the announcement of the new
      screen (2.4.3, 4.1.3), and adds no key handler and no hotkey
      (2.1.1, 2.1.4).
    * It hides nothing from assistive technology: no `aria-hidden`,
      `inert`, `hidden` or `aria-busy` is added (1.3.1, 4.1.2).
    * It lasts at most 5000 ms, plays once per navigation and does not
      flash (2.2.2, 2.3.1). With `prefers-reduced-motion: reduce` the Web
      stylesheet turns it off (2.3.3).
  """

  alias LiveViewNative.UI.Transition.{
    FadeTransition,
    NoTransition,
    SlideTransition,
    SwapTransition
  }

  @typedoc "One of the four transition structs."
  @type t :: NoTransition.t() | FadeTransition.t() | SlideTransition.t() | SwapTransition.t()

  @modules [NoTransition, FadeTransition, SlideTransition, SwapTransition]
  @directions [:left, :right, :up, :down]
  @max_duration 5000

  @doc """
  Returns `true` when `value` is one of the four transition structs with
  valid fields, `false` otherwise.

  A hand-built struct with an invalid field, such as
  `%SlideTransition{direction: :diagonal}`, is not a transition.

      iex> LiveViewNative.UI.Transition.transition?(LiveViewNative.UI.Transition.FadeTransition.new())
      true
      iex> LiveViewNative.UI.Transition.transition?(:fade)
      false

  """
  @spec transition?(term()) :: boolean()
  def transition?(%NoTransition{duration: 0}), do: true

  def transition?(%SlideTransition{direction: direction, duration: duration}),
    do: direction in @directions and duration?(duration)

  def transition?(%module{duration: duration}) when module in [FadeTransition, SwapTransition],
    do: duration?(duration)

  def transition?(_value), do: false

  @doc """
  Returns the transition that plays a navigation backwards.

  For a `SlideTransition` it swaps `:left` with `:right` and `:up` with
  `:down` and keeps the duration. Every other transition is returned
  unchanged.

      iex> alias LiveViewNative.UI.Transition
      iex> Transition.reverse(Transition.SlideTransition.new(direction: :left, duration: 250))
      %LiveViewNative.UI.Transition.SlideTransition{direction: :right, duration: 250}
      iex> Transition.reverse(Transition.FadeTransition.new())
      %LiveViewNative.UI.Transition.FadeTransition{duration: 400}

  Raises `ArgumentError` when `transition` is not a transition (see
  `transition?/1`).
  """
  @spec reverse(t()) :: t()
  def reverse(transition) do
    unless transition?(transition) do
      raise ArgumentError,
            "reverse/1 expects a LiveViewNative.UI.Transition struct with valid fields, " <>
              "got: #{inspect(transition)}"
    end

    case transition do
      %SlideTransition{direction: direction} = slide ->
        %{slide | direction: opposite(direction)}

      other ->
        other
    end
  end

  @doc false
  # The four transition modules, in the order of the documentation.
  @spec modules() :: [module()]
  def modules, do: @modules

  @doc false
  # Shared `new/1` of the four transition modules. Checks `opts` against
  # the module's fields and returns the struct, or raises `ArgumentError`.
  @spec __new__(module(), term()) :: t()
  def __new__(module, opts) do
    name = "#{module |> Module.split() |> List.last()}.new/1"

    unless is_list(opts) and Keyword.keyword?(opts) do
      raise ArgumentError, "#{name} expects a keyword list of options, got: #{inspect(opts)}"
    end

    allowed = allowed_opts(module)

    case Keyword.keys(opts) -- allowed do
      [] ->
        :ok

      [key | _] ->
        raise ArgumentError,
              "#{name} got the unknown option #{inspect(key)}, allowed options are: " <>
                inspect(allowed)
    end

    Enum.each(opts, fn {key, value} -> check_opt!(module, name, key, value) end)
    struct!(module, opts)
  end

  defp allowed_opts(SlideTransition), do: [:direction, :duration]
  defp allowed_opts(_module), do: [:duration]

  defp check_opt!(NoTransition, _name, :duration, 0), do: :ok

  defp check_opt!(NoTransition, name, :duration, value) do
    raise ArgumentError, "#{name} expects :duration to be 0, got: #{inspect(value)}"
  end

  defp check_opt!(_module, name, :duration, value) do
    unless duration?(value) do
      raise ArgumentError,
            "#{name} expects :duration to be an integer from 0 to #{@max_duration} " <>
              "(milliseconds), got: #{inspect(value)}"
    end
  end

  defp check_opt!(SlideTransition, name, :direction, value) do
    unless value in @directions do
      raise ArgumentError,
            "#{name} expects :direction to be one of #{inspect(@directions)}, " <>
              "got: #{inspect(value)}"
    end
  end

  defp duration?(value), do: is_integer(value) and value >= 0 and value <= @max_duration

  defp opposite(:left), do: :right
  defp opposite(:right), do: :left
  defp opposite(:up), do: :down
  defp opposite(:down), do: :up
end
