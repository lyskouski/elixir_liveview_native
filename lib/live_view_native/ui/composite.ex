defmodule LiveViewNative.UI.Composite do
  @moduledoc """
  Expands composite widgets into the widgets they are built from
  (`docs/adr/R-036.md`).

  A composite is a widget definition module declared with
  `use LiveViewNative.UI.WidgetDef, type: "...", composite: true` and a
  `build/1` function (see "Composite widgets" in
  `LiveViewNative.UI.WidgetDef`). No renderer ever receives a composite:
  `LiveViewNative.UI.App`, `LiveViewNative.UI.Screen`,
  `LiveViewNative.UI.ScreenManager` and `LiveViewNative.UI.TestRenderer`
  call `expand/2` first, so every renderer, now and later, gets only the
  core widgets a composite builds, with their audited accessibility.

  ## Expansion

  `expand/2` takes a tree that `LiveViewNative.UI.WidgetDef.validate_tree/2`
  already accepted against the same `defs`. It replaces each composite node
  with the result of its module's `build/1`, in pre-order, and expands
  composites inside a built tree again. Then it validates the whole
  expanded tree against `defs` again, including the structure pass, so the
  built widgets get their defaults and every structure rule. A tree with no
  composite comes back unchanged (`===`) and is not validated again.

  One node is always replaced by one node, so the paths of nodes outside
  composites do not change.

  ## Ids and passed children

  The nodes of a built tree that are `===` to one of the composite's own
  `children` are *passed children*: the app wrote them, so they keep their
  own ids. Every other node of a built tree is *built content*. Its `id`
  must be the composite's `id` or start with `"<composite id>-"`, so the
  same composite can appear twice on one screen. A composite whose built
  content has an `id` or events must itself have an `id`.

  ## Errors

  Errors have the shape of `t:LiveViewNative.UI.WidgetDef.error/0`. `path`
  is the composite's path in the tree given to `expand/2` (the outermost
  composite, when composites build composites). Errors that belong to a
  node of a built tree also carry `:build_path`, the node's path inside
  the composite's fully expanded tree, and a message that names the
  composite type.

  | reason | when | `field` |
  |---|---|---|
  | `:invalid_build` | `build/1` returned something that is not a `%Widget{}` | `:type` |
  | `:composite_too_deep` | built trees nest more than 32 levels, for example a composite that builds itself | `:type` |
  | `:missing_id` | built content has an `id` or events, but the composite has no `id` | `:id` |
  | `:id_outside_composite` | a built node's `id` is neither the composite's `id` nor starts with `"<id>-"` | `:id` |

  Exceptions raised inside `build/1` are not caught. Errors found when the
  expanded tree is validated again (for example `:duplicate_id` or
  `:unknown_widget_type` for a widget that is not in `defs`) keep their own
  `reason` and are moved to the composite by `locate_errors/2`. Renderer
  errors such as `:blank_label` and `:duplicate_action` come from
  `LiveViewNative.UI.HTMLRenderer`; pass them through `locate_errors/2`
  with the origins from `expand_with_origins/2` to point them at the
  composite.

  ## Accessibility

  A composite has no semantics of its own. The expanded tree holds only
  the widgets `build/1` returns, so assistive technology gets exactly
  their role, name, value, state, keyboard use and hotkeys (WCAG 1.3.1,
  2.1.1, 2.1.4, 4.1.2). A missing accessible name inside a composite is
  still reported, at the composite (`locate_errors/2`).
  """

  alias LiveViewNative.UI.{Widget, WidgetDef}

  @max_depth 32

  @typedoc """
  Where one node of an expanded tree came from. For built content: the
  outermost composite's path and type, and the node's path inside that
  composite's expanded tree. For a passed child: its path in the input
  tree, with `type: nil` and `build_path: nil`.
  """
  @type origin :: %{
          path: Widget.path(),
          type: String.t() | nil,
          build_path: Widget.path() | nil
        }

  @typedoc """
  A map from a path in the expanded tree to its `t:origin/0`. Nodes outside
  every composite are not in it, because their paths do not change.
  """
  @type origins :: %{optional(Widget.path()) => origin()}

  @typedoc "The machine-readable cause of an expansion error."
  @type reason :: :invalid_build | :composite_too_deep | :missing_id | :id_outside_composite

  @doc """
  Expands every composite in `tree` into the widgets it is built from.

  `tree` must already be accepted by
  `LiveViewNative.UI.WidgetDef.validate_tree/2` against `defs`. Returns
  `{:ok, expanded}` with defaults filled on the built widgets, or
  `{:error, errors}`. A tree with no composite, or `defs` without a
  composite module, comes back unchanged. See the module documentation.

      iex> alias LiveViewNative.UI.{Composite, Widget, Widgets}
      iex> tree = Widget.new("Text", [], ["Hi"])
      iex> Composite.expand(tree, Widgets.core()) === {:ok, tree}
      true
  """
  @spec expand(Widget.t(), [module()]) :: {:ok, Widget.t()} | {:error, [WidgetDef.error(), ...]}
  def expand(tree, defs) do
    case expand_with_origins(tree, defs) do
      {:ok, expanded, _origins} -> {:ok, expanded}
      {:error, _errors} = error -> error
    end
  end

  @doc """
  Like `expand/2`, but also returns the `t:origins/0` of the expanded tree,
  for `locate_errors/2`. The origins are `%{}` when nothing was expanded.
  """
  @spec expand_with_origins(Widget.t(), [module()]) ::
          {:ok, Widget.t(), origins()} | {:error, [WidgetDef.error(), ...]}
  def expand_with_origins(tree, defs) do
    index = composite_index(defs)

    if map_size(index) == 0 or not has_composite?(tree, index) do
      {:ok, tree, %{}}
    else
      state = %{index: index, origins: %{}, errors: []}

      case walk(tree, [], {:input, []}, state) do
        {expanded, %{errors: [], origins: origins}} ->
          case WidgetDef.validate_tree(expanded, defs) do
            {:ok, filled} -> {:ok, filled, origins}
            {:error, errors} -> {:error, locate_errors(errors, origins)}
          end

        {_tree, %{errors: errors}} ->
          {:error, Enum.reverse(errors)}
      end
    end
  end

  @doc """
  Returns whether `tree` holds a node whose type is a composite in `defs`.

      iex> alias LiveViewNative.UI.{Composite, Widget, Widgets}
      iex> Composite.composites?(Widget.new("Text", [], ["Hi"]), Widgets.core())
      false
  """
  @spec composites?(Widget.t() | term(), [module()]) :: boolean()
  def composites?(tree, defs) do
    index = composite_index(defs)
    map_size(index) > 0 and has_composite?(tree, index)
  end

  @doc """
  Points errors about an expanded tree at the composite they come from.

  An error whose `path` is built content in `origins` gets the composite's
  `path`, a `:build_path` key and a message that starts with
  `"in <type> at path <path> (built path <build_path>): "`. A `:first_path`
  key (the earlier node of a duplicate) is moved the same way, into
  `:first_path` and `:first_build_path`. An error at a passed child gets
  the child's path in the input tree. Every other key is kept. Errors with
  a `nil` path, or a path not in `origins`, are returned unchanged.
  """
  @spec locate_errors([map()], origins()) :: [map()]
  def locate_errors(errors, origins) when map_size(origins) == 0, do: errors

  def locate_errors(errors, origins) do
    Enum.map(errors, fn error ->
      error
      |> locate_path(origins)
      |> locate_first_path(origins)
    end)
  end

  defp locate_path(%{path: path} = error, origins) do
    case Map.fetch(origins, path) do
      {:ok, %{type: nil, path: input_path}} ->
        %{error | path: input_path}

      {:ok, %{type: type, path: input_path, build_path: build_path}} ->
        message =
          "in #{type} at path #{inspect(input_path)} (built path #{inspect(build_path)}): " <>
            Map.get(error, :message, "")

        error
        |> Map.merge(%{path: input_path, build_path: build_path})
        |> Map.put(:message, message)

      :error ->
        error
    end
  end

  defp locate_path(error, _origins), do: error

  defp locate_first_path(%{first_path: first} = error, origins) do
    case Map.fetch(origins, first) do
      {:ok, %{type: nil, path: input_path}} ->
        %{error | first_path: input_path}

      {:ok, %{path: input_path, build_path: build_path}} ->
        Map.merge(error, %{first_path: input_path, first_build_path: build_path})

      :error ->
        error
    end
  end

  defp locate_first_path(error, _origins), do: error

  # The composite modules of `defs`, by type.
  defp composite_index(defs) when is_list(defs) do
    for module <- defs,
        is_atom(module),
        WidgetDef.composite?(module),
        into: %{},
        do: {module.__widget_def__().type, module}
  end

  defp composite_index(_defs), do: %{}

  defp has_composite?(%Widget{type: type, children: children}, index) do
    is_map_key(index, type) or
      (is_list(children) and Enum.any?(children, &has_composite?(&1, index)))
  end

  defp has_composite?(_text, _index), do: false

  # The walk. `xpath` is the node's path in the expanded tree. `mode` is
  # `{:input, path}` for a node the app wrote (outside every composite, or
  # a passed child), with its path in the input tree, or `{:built, ctx}`
  # for built content of the outermost composite `ctx`.
  defp walk(%Widget{type: type} = node, xpath, mode, state) do
    case Map.fetch(state.index, type) do
      {:ok, module} ->
        expand_node(node, module, xpath, mode, state)

      :error ->
        state = record(state, xpath, mode)
        walk_children(node, xpath, mode, state)
    end
  end

  defp walk(text, _xpath, _mode, state), do: {text, state}

  defp walk_children(%Widget{children: children} = node, xpath, mode, state)
       when is_list(children) do
    {children, state} =
      children
      |> Enum.with_index()
      |> Enum.map_reduce(state, fn {child, i}, state ->
        walk(child, xpath ++ [i], child_mode(child, i, mode), state)
      end)

    {%Widget{node | children: children}, state}
  end

  defp walk_children(node, _xpath, _mode, state), do: {node, state}

  defp child_mode(_child, i, {:input, path}), do: {:input, path ++ [i]}

  defp child_mode(child, _i, {:built, ctx} = mode) do
    case passed_index(child, ctx.passed) do
      nil -> mode
      j -> {:input, ctx.path ++ [j]}
    end
  end

  defp record(state, xpath, {:input, xpath}), do: state

  defp record(state, xpath, {:input, path}),
    do: put_origin(state, xpath, %{path: path, type: nil, build_path: nil})

  defp record(state, xpath, {:built, ctx}) do
    put_origin(state, xpath, %{
      path: ctx.path,
      type: ctx.type,
      build_path: Enum.drop(xpath, length(ctx.xroot))
    })
  end

  defp put_origin(state, xpath, origin),
    do: %{state | origins: Map.put(state.origins, xpath, origin)}

  defp expand_node(node, module, xpath, mode, state) do
    ctx =
      case mode do
        {:input, path} ->
          %{path: path, type: node.type, xroot: xpath, passed: node.children, depth: 1}

        {:built, ctx} ->
          %{ctx | depth: ctx.depth + 1}
      end

    build_base = Enum.drop(xpath, length(ctx.xroot))

    if ctx.depth > @max_depth do
      text =
        "#{node.type} (#{inspect(module)}) builds composites nested more than " <>
          "#{@max_depth} levels deep; a composite must not build itself"

      {node, add_error(state, error(ctx, build_base, :type, :composite_too_deep, text))}
    else
      # A composite built by another composite has not been validated yet,
      # so build/1 gets its props with defaults filled, as for one the app
      # wrote. For a node of the input tree this changes nothing.
      case WidgetDef.__validate_node__(module.__widget_def__(), node, []) do
        {:ok, node} ->
          result = module.build(node)
          check_build(node, module, result, xpath, ctx, build_base, state)

        {:error, errors} ->
          {node, Enum.reduce(errors, state, &add_error(&2, move(&1, ctx, build_base)))}
      end
    end
  end

  # An error found at `path` inside the built tree whose root sits at
  # `build_base`, moved to the composite.
  defp move(error, ctx, build_base) do
    build_path = build_base ++ error.path

    error
    |> Map.merge(%{path: ctx.path, build_path: build_path})
    |> Map.put_new(:prop, nil)
    |> Map.put(:message, prefix(ctx, build_path) <> error.message)
  end

  defp check_build(node, module, %Widget{} = result, xpath, ctx, build_base, state) do
    case Widget.validate(result) do
      {:ok, _result} ->
        case id_errors(node, module, result, ctx, build_base) do
          [] ->
            mode =
              case passed_index(result, ctx.passed) do
                nil -> {:built, ctx}
                j -> {:input, ctx.path ++ [j]}
              end

            walk(result, xpath, mode, state)

          errors ->
            {node, Enum.reduce(errors, state, &add_error(&2, &1))}
        end

      {:error, errors} ->
        {node, Enum.reduce(errors, state, &add_error(&2, move(&1, ctx, build_base)))}
    end
  end

  defp check_build(node, module, result, _xpath, ctx, build_base, state) do
    text =
      "#{inspect(module)}.build/1 must return a %LiveViewNative.UI.Widget{}, " <>
        "got: #{inspect(result)}"

    {node, add_error(state, error(ctx, build_base, :type, :invalid_build, text))}
  end

  # The id rules for one `build/1` result, against the composite's own id
  # and its own children.
  defp id_errors(%Widget{id: id, type: type, children: passed}, module, result, ctx, build_base) do
    built = result |> built_nodes(passed, [], []) |> Enum.reverse()

    if is_nil(id) do
      if Enum.any?(built, fn {node, _path} -> node.id != nil or bound?(node) end) do
        text =
          "#{type} (#{inspect(module)}) builds widgets with an id or events, so it needs " <>
            "an id; give the #{type} an id, for example id: \"settings\""

        [error(ctx, build_base, :id, :missing_id, text)]
      else
        []
      end
    else
      for {%Widget{id: inner}, path} <- built,
          is_binary(inner),
          inner != id,
          not String.starts_with?(inner, id <> "-") do
        build_path = build_base ++ path

        text =
          "#{type} (#{inspect(module)}) builds a widget with id #{inspect(inner)}, which " <>
            "is outside the composite; use the composite id #{inspect(id)} or start it " <>
            "with #{inspect(id <> "-")}, for example #{inspect(id <> "-" <> inner)}"

        ctx
        |> error(build_path, :id, :id_outside_composite, text)
        |> Map.put(:build_path, build_path)
      end
    end
  end

  defp bound?(%Widget{events: events}) when is_map(events), do: map_size(events) > 0
  defp bound?(_node), do: false

  # The built content of a `build/1` result with its paths, in pre-order:
  # every node except passed children and their subtrees. The list is built
  # newest first, so the caller reverses it.
  defp built_nodes(%Widget{} = node, passed, path, acc) do
    if passed_index(node, passed) do
      acc
    else
      acc = [{node, path} | acc]

      node.children
      |> Enum.with_index()
      |> Enum.reduce(acc, fn {child, i}, acc -> built_nodes(child, passed, path ++ [i], acc) end)
    end
  end

  defp built_nodes(_text, _passed, _path, acc), do: acc

  defp passed_index(%Widget{} = node, passed) when is_list(passed) do
    Enum.find_index(passed, &(&1 === node))
  end

  defp passed_index(_node, _passed), do: nil

  defp add_error(state, error), do: %{state | errors: [error | state.errors]}

  defp error(ctx, build_path, field, reason, text) do
    error = %{
      path: ctx.path,
      field: field,
      reason: reason,
      prop: nil,
      message: prefix(ctx, build_path) <> "widget at path #{inspect(ctx.path)}: #{text}"
    }

    if build_path == [], do: error, else: Map.put(error, :build_path, build_path)
  end

  defp prefix(ctx, build_path) do
    "in #{ctx.type} at path #{inspect(ctx.path)} (built path #{inspect(build_path)}): "
  end
end
