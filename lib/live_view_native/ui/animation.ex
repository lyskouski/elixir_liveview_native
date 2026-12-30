defmodule LiveViewNative.UI.Animation do
  @moduledoc """
  The shared props of the implicit animation widgets
  (`docs/adr/R-033.md`): `LiveViewNative.UI.Widgets.AnimatedContainer`,
  `AnimatedOpacity` and `AnimatedSwitcher`.

  An implicit animation is data on the widget. The server changes a prop,
  and the renderer moves the widget from the old value to the new one. App
  code sets only two props, which every renderer reads the same way:

    * `:duration` (`:integer`, milliseconds, default `300`) - how long the
      animation lasts. It must be from `0` to `5000`, the same cap as
      `LiveViewNative.UI.Transition`. `0` means no animation.
    * `:curve` (default `:linear`, as in Flutter) - how the value moves
      over time: `:linear`, `:ease`, `:ease_in`, `:ease_out` or
      `:ease_in_out`.

  Motion rules, shared with screen transitions (`docs/adr/R-016.md`):
  every animation is visual only, plays once, never delays focus or an
  announcement, and is turned off when the user asks for reduced motion.

  Nothing here knows a platform. As documentation only, the Web renderer
  (`LiveViewNative.UI.HTMLRenderer`) maps the curves to the CSS timing
  functions below; native renderers map them to their own curves.

  | Curve | Web (CSS timing function) |
  |---|---|
  | `:linear` | `linear` |
  | `:ease` | `ease` |
  | `:ease_in` | `ease-in` |
  | `:ease_out` | `ease-out` |
  | `:ease_in_out` | `ease-in-out` |

  The `__*_errors__` functions hold the structure rules that the three
  widget modules return from
  `c:LiveViewNative.UI.WidgetDef.structure_errors/2`.
  """

  alias LiveViewNative.UI.{Widget, WidgetDef}

  @curves [:linear, :ease, :ease_in, :ease_out, :ease_in_out]
  @default_duration 300
  @default_curve :linear
  @max_duration 5000

  @typedoc "How an animated value moves over time."
  @type curve :: :linear | :ease | :ease_in | :ease_out | :ease_in_out

  @typedoc "The reason of a structure error of the animation widgets."
  @type structure_reason :: :out_of_range | :partial_opacity | :invalid_child | :missing_child_id

  @doc """
  Returns the allowed curves, in a fixed order.

      iex> LiveViewNative.UI.Animation.curves()
      [:linear, :ease, :ease_in, :ease_out, :ease_in_out]
  """
  @spec curves() :: [curve()]
  def curves, do: @curves

  @doc """
  Returns the default duration in milliseconds.

      iex> LiveViewNative.UI.Animation.default_duration()
      300
  """
  @spec default_duration() :: 300
  def default_duration, do: @default_duration

  @doc """
  Returns the default curve.

      iex> LiveViewNative.UI.Animation.default_curve()
      :linear
  """
  @spec default_curve() :: :linear
  def default_curve, do: @default_curve

  @doc """
  Returns the longest allowed duration in milliseconds, the same cap as
  `LiveViewNative.UI.Transition`.

      iex> LiveViewNative.UI.Animation.max_duration()
      5000
  """
  @spec max_duration() :: 5000
  def max_duration, do: @max_duration

  @doc false
  # `:out_of_range` when `:duration` is outside `0..5000`. A non-integer
  # never gets here: the prop check reports it first.
  @spec __duration_errors__(Widget.t(), Widget.path()) :: [WidgetDef.error()]
  def __duration_errors__(%Widget{type: type, props: props}, path) do
    case props[:duration] do
      duration when is_integer(duration) and (duration < 0 or duration > @max_duration) ->
        [
          error(
            path,
            :props,
            :out_of_range,
            :duration,
            "#{article(type)} #{type}'s :duration must be from 0 to #{@max_duration} " <>
              "milliseconds, got: #{duration}"
          )
        ]

      _ok ->
        []
    end
  end

  @doc false
  # `:invalid_child` when the child count does not fit `rule`:
  # `:at_most_one` (`AnimatedContainer`) or `:exactly_one`
  # (`AnimatedOpacity`, `AnimatedSwitcher`).
  @spec __child_errors__(Widget.t(), Widget.path(), :at_most_one | :exactly_one) ::
          [WidgetDef.error()]
  def __child_errors__(%Widget{type: type, children: children}, path, rule) do
    count = length(children)

    problem =
      case {rule, count} do
        {:at_most_one, count} when count > 1 ->
          "holds at most one child, but it has #{count}; wrap them in a Column or a Row"

        {:exactly_one, count} when count != 1 ->
          "needs exactly one child, but it has #{count}; wrap several in a Column or a Row"

        _ok ->
          nil
      end

    if problem do
      [error(path, :children, :invalid_child, nil, "#{article(type)} #{type} #{problem}")]
    else
      []
    end
  end

  @doc false
  # The opacity rules of an `AnimatedOpacity`: `:out_of_range` outside
  # `0..1`, and `:partial_opacity` for `0 < opacity < 1` without
  # `decorative: true` (docs/adr/R-033.md, D4).
  @spec __opacity_errors__(Widget.t(), Widget.path()) :: [WidgetDef.error()]
  def __opacity_errors__(%Widget{props: props}, path) do
    case props[:opacity] do
      opacity when is_number(opacity) and (opacity < 0 or opacity > 1) ->
        [
          error(
            path,
            :props,
            :out_of_range,
            :opacity,
            "an AnimatedOpacity's :opacity must be from 0 to 1, got: #{opacity}"
          )
        ]

      opacity when is_number(opacity) and opacity > 0 and opacity < 1 ->
        if props[:decorative] == true do
          []
        else
          [
            error(
              path,
              :props,
              :partial_opacity,
              :opacity,
              "an AnimatedOpacity's :opacity must settle at 0 or 1, got: #{opacity}; " <>
                "text at partial opacity can fall below 4.5:1 contrast. Use 0 or 1, or " <>
                "set decorative: true for content that carries no meaning"
            )
          ]
        end

      _ok ->
        []
    end
  end

  @doc false
  # The child of an `AnimatedSwitcher` is its key: `:invalid_child` for a
  # text child, `:missing_child_id` for a widget child without an `id`.
  # Runs only when the switcher has exactly one child.
  @spec __switcher_child_errors__(Widget.t(), Widget.path()) :: [WidgetDef.error()]
  def __switcher_child_errors__(%Widget{children: [text]}, path) when is_binary(text) do
    [
      error(
        path,
        :children,
        :invalid_child,
        nil,
        "an AnimatedSwitcher's child is text, which cannot carry an id; wrap it in a Text " <>
          "with an id"
      )
    ]
  end

  def __switcher_child_errors__(%Widget{children: [%Widget{id: id, type: type}]}, path) do
    if is_binary(id) and String.trim(id) != "" do
      []
    else
      [
        error(
          path,
          :children,
          :missing_child_id,
          nil,
          "an AnimatedSwitcher's child #{type} has no id; its id is the key that tells a " <>
            "new child from a changed one, so set :id"
        )
      ]
    end
  end

  def __switcher_child_errors__(_widget, _path), do: []

  defp article(<<first, _rest::binary>>) when first in ~c"AEIOU", do: "an"
  defp article(_type), do: "a"

  defp error(path, field, reason, prop, text) do
    %{
      path: path,
      field: field,
      reason: reason,
      prop: prop,
      message: "widget at path #{inspect(path)}: #{text}"
    }
  end
end
