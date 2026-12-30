defmodule LiveViewNative.UI.Adaptive do
  @moduledoc """
  Chooses one layout of every `"Adaptive"` widget for a
  `LiveViewNative.UI.Environment`.

  `resolve/2` is the one place where a screen adapts to its size and input.
  Every renderer calls it after validating the tree, so the Web, the
  desktop WebView, future native renderers and `mix test` show exactly the
  same layout for the same environment. A screen never asks which platform
  it runs on. See `docs/adr/R-093.md` and
  `LiveViewNative.UI.Widgets.Adaptive`.

  ## Selection rule

  A child `AdaptiveLayout` matches when both hold:

    * its `min_width` is absent, or is at or below the environment's
      `width_class` in the order `:compact < :medium < :expanded`;
    * its `input` is absent, or equals the environment's `input`.

  Among the matching children, the one with the highest `min_width` wins
  (an absent `min_width` counts as `:compact`). If two tie, a child with
  `input` set beats one without. The default child (no `min_width` and no
  `input`) always matches, and children with the same conditions are
  rejected, so exactly one layout is always chosen. Height and orientation
  are never read.

  ## Structure rules

  They are checked for **every** `Adaptive` and `AdaptiveLayout` in the
  tree, including those inside layouts that are then dropped, so an error
  never depends on the environment. Errors come in pre-order, each with the
  path of the node:

  | reason | node | field | when |
  |---|---|---|---|
  | `:missing_id` | `Adaptive` | `:id` | it has no `id` |
  | `:invalid_adaptive_child` | `Adaptive` | `:children` | a child is text or not an `AdaptiveLayout` |
  | `:missing_default_layout` | `Adaptive` | `:children` | no child has neither `min_width` nor `input` |
  | `:multiple_default_layouts` | `Adaptive` | `:children` | two or more children have neither |
  | `:duplicate_layout_conditions` | `Adaptive` | `:children` | two children have the same conditions |
  | `:not_in_adaptive` | `AdaptiveLayout` | `:type` | its parent is not an `Adaptive` |
  | `:invalid_prop_value` | `AdaptiveLayout` | `:props` | `min_width` or `input` is not an allowed value |

  For `:duplicate_layout_conditions`, `min_width: :compact` counts as the
  same condition as no `min_width`, because both match every width; a
  `min_width: :compact` layout without `input` next to the default layout
  could never be told apart from it.

  ## Output

  Each `Adaptive` keeps its `id` and gets exactly one child: the chosen
  layout, without its `min_width` and `input` props, with its own subtree
  resolved. Dropping the conditions makes the result a valid tree with a
  default layout, so resolving it again, with any environment, gives the
  same tree. Nothing else changes, and no prop defaults are filled in. A
  tree with no `Adaptive` and no `AdaptiveLayout` is returned unchanged.

  ## Accessibility

  Layouts that are not chosen are removed from the tree, not hidden, so
  screen readers never reach them and no hidden control can take focus
  (WCAG 1.3.1, 4.1.2). The same `id` may name the same control in every
  layout, so focus can follow it across a switch (2.4.3). Selection reads
  width and input only, never orientation (1.3.4), and 320 CSS pixels is
  `:compact`, so zoomed and narrow screens get a layout that reflows
  (1.4.4, 1.4.10).
  """

  alias LiveViewNative.UI.{Environment, Widget}

  @typedoc "The machine-readable cause of a `resolve/2` error."
  @type reason ::
          :missing_id
          | :invalid_adaptive_child
          | :missing_default_layout
          | :multiple_default_layouts
          | :duplicate_layout_conditions
          | :not_in_adaptive
          | :invalid_prop_value

  @typedoc """
  A `resolve/2` error, in the shape of `t:LiveViewNative.UI.Widget.error/0`.
  `:invalid_prop_value` also has `:prop`.
  """
  @type error :: %{
          required(:path) => Widget.path(),
          required(:field) => :id | :children | :type | :props,
          required(:reason) => reason(),
          required(:message) => String.t(),
          optional(:prop) => :min_width | :input
        }

  @ranks %{compact: 0, medium: 1, expanded: 2}
  @inputs [:touch, :pointer]

  @doc """
  Replaces the children of every `Adaptive` in `tree` with only the layout
  chosen for `env`.

  Returns `{:ok, tree}` or `{:error, errors}` (see "Structure rules" in the
  module documentation). It is pure and never raises for any tree: values
  that are not widgets, and children that are not lists, are returned
  unchanged for the validators to report. It raises `FunctionClauseError`
  only when `env` is not a `%LiveViewNative.UI.Environment{}`.

  ## Examples

      iex> alias LiveViewNative.UI.{Adaptive, Environment, Widget}
      iex> tree =
      ...>   Widget.new("Adaptive", [id: "main"], [
      ...>     Widget.new("AdaptiveLayout", [], [Widget.new("Text", [id: "one"], ["One column"])]),
      ...>     Widget.new("AdaptiveLayout", [min_width: :expanded], [
      ...>       Widget.new("Text", [id: "two"], ["Two columns"])
      ...>     ])
      ...>   ])
      iex> {:ok, env} = Environment.new(width: 1280, input: :pointer)
      iex> {:ok, resolved} = Adaptive.resolve(tree, env)
      iex> [%Widget{type: "AdaptiveLayout", props: %{}, children: [%Widget{id: "two"}]}] =
      ...>   resolved.children
      iex> {:ok, resolved} = Adaptive.resolve(tree, Environment.default())
      iex> [%Widget{children: [%Widget{id: "one"}]}] = resolved.children

  """
  @spec resolve(Widget.t() | term(), Environment.t()) ::
          {:ok, Widget.t() | term()} | {:error, [error(), ...]}
  def resolve(tree, %Environment{} = env) do
    case tree |> errors([], nil, []) |> Enum.reverse() do
      [] ->
        if adaptive?(tree), do: {:ok, choose(tree, env)}, else: {:ok, tree}

      errors ->
        {:error, errors}
    end
  end

  # Errors, prepended to `acc` in pre-order. `parent` is the parent's type.

  defp errors(%Widget{type: type, children: children} = widget, path, parent, acc) do
    acc = own_errors(widget, path, parent, acc)

    if proper_list?(children) do
      children
      |> Enum.with_index()
      |> Enum.reduce(acc, fn {child, i}, acc -> errors(child, path ++ [i], type, acc) end)
    else
      acc
    end
  end

  defp errors(_text_or_other, _path, _parent, acc), do: acc

  defp own_errors(%Widget{type: "Adaptive"} = widget, path, _parent, acc) do
    acc =
      if is_nil(widget.id) do
        [
          error(
            path,
            :id,
            :missing_id,
            "an Adaptive must have an id, which keys it when the layout changes; set :id"
          )
          | acc
        ]
      else
        acc
      end

    if proper_list?(widget.children), do: children_errors(widget.children, path, acc), else: acc
  end

  defp own_errors(%Widget{type: "AdaptiveLayout", props: props}, path, parent, acc) do
    acc =
      if parent == "Adaptive" do
        acc
      else
        [
          error(
            path,
            :type,
            :not_in_adaptive,
            "an AdaptiveLayout is one layout of an Adaptive, but it is #{where(parent)}; " <>
              "place it directly in an Adaptive"
          )
          | acc
        ]
      end

    props = if is_map(props), do: props, else: %{}

    acc =
      case Map.get(props, :min_width) do
        value when is_nil(value) or is_map_key(@ranks, value) ->
          acc

        _other ->
          [
            prop_error(path, :min_width, "min_width must be :compact, :medium or :expanded")
            | acc
          ]
      end

    case Map.get(props, :input) do
      value when is_nil(value) or value in @inputs -> acc
      _other -> [prop_error(path, :input, "input must be :touch or :pointer") | acc]
    end
  end

  defp own_errors(_widget, _path, _parent, acc), do: acc

  defp children_errors(children, path, acc) do
    indexed = Enum.with_index(children)

    acc =
      Enum.reduce(indexed, acc, fn
        {%Widget{type: "AdaptiveLayout"}, _i}, acc ->
          acc

        {child, i}, acc ->
          [
            error(
              path,
              :children,
              :invalid_adaptive_child,
              "every child of an Adaptive must be an AdaptiveLayout, but child #{i} is " <>
                "#{describe(child)}; wrap it in an AdaptiveLayout"
            )
            | acc
          ]
      end)

    layouts = for {%Widget{type: "AdaptiveLayout"} = child, i} <- indexed, do: {child, i}
    defaults = Enum.filter(layouts, fn {child, _i} -> conditions(child) == {nil, nil} end)

    acc =
      case defaults do
        [_one] ->
          acc

        [] ->
          [
            error(
              path,
              :children,
              :missing_default_layout,
              "an Adaptive needs exactly one AdaptiveLayout without min_width and input, the " <>
                "default layout, used when no other layout matches; add one"
            )
            | acc
          ]

        [_first | _more] ->
          indexes = Enum.map_join(defaults, ", ", &elem(&1, 1))

          [
            error(
              path,
              :children,
              :multiple_default_layouts,
              "an Adaptive needs exactly one AdaptiveLayout without min_width and input, but " <>
                "children #{indexes} have neither; give all but one of them a min_width or an " <>
                "input"
            )
            | acc
          ]
      end

    # A layout with an invalid condition gets `:invalid_prop_value` at its
    # own path, and is left out of the comparison.
    layouts
    |> Enum.filter(fn {child, _i} -> valid_conditions?(child) end)
    |> duplicate_errors(path, acc)
  end

  defp valid_conditions?(layout) do
    {min_width, input} = conditions(layout)
    (is_nil(min_width) or is_map_key(@ranks, min_width)) and (is_nil(input) or input in @inputs)
  end

  # One error per layout whose normalized conditions equal those of an
  # earlier layout. Two layouts without any condition are already
  # `:multiple_default_layouts`, so that pair is not reported again.
  defp duplicate_errors(layouts, path, acc) do
    {acc, _seen} =
      Enum.reduce(layouts, {acc, %{}}, fn {child, i}, {acc, seen} ->
        key = normalized(child)
        default? = conditions(child) == {nil, nil}

        case Map.fetch(seen, key) do
          {:ok, {_first, true}} when default? ->
            {acc, seen}

          {:ok, {first, _first_default?}} ->
            error =
              error(
                path,
                :children,
                :duplicate_layout_conditions,
                "children #{first} and #{i} of an Adaptive have the same conditions, so only " <>
                  "one of them could ever be chosen (min_width :compact is the same as no " <>
                  "min_width); change or remove one of them"
              )

            {[error | acc], seen}

          :error ->
            {acc, Map.put(seen, key, {i, default?})}
        end
      end)

    acc
  end

  # Selection

  # Only called on a tree without structure errors, so every `Adaptive`
  # with a proper list of children has exactly one default layout and only
  # `AdaptiveLayout` children. Improper lists are left for the validators.
  defp choose(%Widget{type: "Adaptive", children: children} = widget, env) do
    if proper_list?(children) do
      {winner, _key} =
        children
        |> Enum.filter(&matches?(&1, env))
        |> Enum.map(&{&1, selection_key(&1)})
        |> Enum.max_by(&elem(&1, 1))

      props = if is_map(winner.props), do: Map.drop(winner.props, [:min_width, :input]), else: %{}
      %{widget | children: [choose(%{winner | props: props}, env)]}
    else
      widget
    end
  end

  defp choose(%Widget{children: children} = widget, env) do
    if proper_list?(children) do
      %{widget | children: Enum.map(children, &choose(&1, env))}
    else
      widget
    end
  end

  defp choose(other, _env), do: other

  defp matches?(%Widget{} = layout, env) do
    {min_width, input} = conditions(layout)

    (is_nil(min_width) or rank(min_width) <= rank(env.width_class)) and
      (is_nil(input) or input == env.input)
  end

  defp selection_key(layout) do
    {min_width, input} = conditions(layout)
    {rank(min_width), not is_nil(input)}
  end

  defp conditions(%Widget{props: props}) when is_map(props),
    do: {Map.get(props, :min_width), Map.get(props, :input)}

  defp conditions(_widget), do: {nil, nil}

  defp normalized(layout) do
    {min_width, input} = conditions(layout)
    {rank(min_width), input}
  end

  defp rank(nil), do: 0
  defp rank(class), do: Map.get(@ranks, class, 0)

  # Helpers

  defp adaptive?(%Widget{type: type}) when type in ["Adaptive", "AdaptiveLayout"], do: true

  defp adaptive?(%Widget{children: children}) when is_list(children),
    do: proper_list?(children) and Enum.any?(children, &adaptive?/1)

  defp adaptive?(_other), do: false

  defp proper_list?([]), do: true
  defp proper_list?([_ | rest]), do: proper_list?(rest)
  defp proper_list?(_other), do: false

  defp describe(text) when is_binary(text), do: "the text #{inspect(text)}"
  defp describe(%Widget{type: type}), do: "a #{inspect(type)}"
  defp describe(_other), do: "not a widget"

  defp where(nil), do: "the root"
  defp where(parent), do: "inside a #{inspect(parent)}"

  defp error(path, field, reason, text) do
    %{
      path: path,
      field: field,
      reason: reason,
      message: "widget at path #{inspect(path)}: #{text}"
    }
  end

  defp prop_error(path, prop, text) do
    path
    |> error(:props, :invalid_prop_value, "#{text}; it chooses when the layout is used")
    |> Map.put(:prop, prop)
  end
end
