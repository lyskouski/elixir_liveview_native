defmodule LiveViewNative.UI.WidgetTreeGen do
  @moduledoc false
  # Seeded random generator of valid widget trees and of random edits to
  # them, for the property-style tests of `LiveViewNative.UI.Diff`. Pure
  # functions over an explicit `:rand` state (`:rand.seed_s(:exsss, seed)`),
  # so the same seed always gives the same trees. No atoms are created at
  # runtime.

  alias LiveViewNative.UI.Widget

  @types ["Column", "Row", "Item", "Text", "Button"]
  @prop_keys [:label, :size, :disabled, :spacing]
  @event_keys [:on_press, :on_change]
  @handlers ["save", "open", "close", "change"]
  @edit_kinds [:props, :events, :text, :insert, :remove, :reorder, :type, :id]
  @max_depth 4
  @max_nodes 60

  @doc "All edit kinds understood by `edit/3`."
  def edit_kinds, do: @edit_kinds

  @doc "A new random state for `seed`."
  def seed(seed), do: :rand.seed_s(:exsss, seed)

  @doc "Builds `count` `{old, new}` pairs from `seed`, editing with `kinds`."
  def pairs(seed, count, kinds) do
    {pairs, _state} =
      Enum.map_reduce(1..count, seed(seed), fn _, state ->
        {old, state} = tree(state)
        {new, state} = edit(old, kinds, state)
        {{old, new}, state}
      end)

    pairs
  end

  @doc "Builds `count` trees from `seed`."
  def trees(seed, count) do
    {trees, _state} = Enum.map_reduce(1..count, seed(seed), fn _, state -> tree(state) end)
    trees
  end

  @doc "A random valid tree: depth up to 4, 0 to 5 children per widget, at most 60 nodes."
  def tree(state) do
    {tree, state, _counter, _budget} = gen_widget(0, state, 0, @max_nodes)
    {tree, state}
  end

  # Returns `{widget, state, counter, budget}`. `counter` numbers ids so they
  # are unique, `budget` is how many nodes may still be created.
  defp gen_widget(depth, state, counter, budget) do
    {type, state} = pick(@types, state)
    {keyed?, state} = chance(2, state)
    {id, counter} = if keyed?, do: {"k#{counter}", counter + 1}, else: {nil, counter}
    {props, state} = gen_props(state)
    {events, state} = gen_events(state)
    budget = budget - 1

    {count, state} =
      if depth >= @max_depth or budget <= 0, do: {0, state}, else: uniform0(5, state)

    {children, state, counter, budget} =
      Enum.reduce(1..count//1, {[], state, counter, budget}, fn _, acc ->
        gen_sibling(depth + 1, acc)
      end)

    widget = %Widget{
      type: type,
      id: id,
      props: props,
      events: events,
      children: Enum.reverse(children)
    }

    {widget, state, counter, budget}
  end

  # Adds one child to `children` (built in reverse) unless the budget is spent.
  defp gen_sibling(_depth, {_children, _state, _counter, budget} = acc) when budget <= 0, do: acc

  defp gen_sibling(depth, {children, state, counter, budget}) do
    {child, state, counter, budget} = gen_child(depth, state, counter, budget)
    {[child | children], state, counter, budget}
  end

  defp gen_child(depth, state, counter, budget) do
    {text?, state} = chance(3, state)

    if text? do
      {text, state} = gen_text(state)
      {text, state, counter, budget - 1}
    else
      gen_widget(depth, state, counter, budget)
    end
  end

  defp gen_text(state) do
    {n, state} = :rand.uniform_s(1000, state)
    {"text #{n}", state}
  end

  defp gen_props(state) do
    Enum.reduce(@prop_keys, {%{}, state}, fn key, {props, state} ->
      {present?, state} = chance(2, state)

      if present? do
        {value, state} = prop_value(key, state)
        {Map.put(props, key, value), state}
      else
        {props, state}
      end
    end)
  end

  defp prop_value(:label, state) do
    {n, state} = :rand.uniform_s(50, state)
    {"label #{n}", state}
  end

  defp prop_value(:disabled, state), do: chance(2, state)
  defp prop_value(_key, state), do: :rand.uniform_s(20, state)

  defp gen_events(state) do
    Enum.reduce(@event_keys, {%{}, state}, fn key, {events, state} ->
      {present?, state} = chance(2, state)

      if present? do
        {handler, state} = pick(@handlers, state)
        {Map.put(events, key, handler), state}
      else
        {events, state}
      end
    end)
  end

  @doc """
  Applies 1 to 5 random edits, each of a kind drawn from `kinds`. An edit
  that finds no target (for example `:text` in a tree without text) does
  nothing. The result passes `Widget.validate/1`.
  """
  def edit(tree, kinds, state) do
    {count, state} = :rand.uniform_s(5, state)

    Enum.reduce(1..count, {tree, state}, fn _, {tree, state} ->
      {kind, state} = pick(kinds, state)
      edit_once(kind, tree, state)
    end)
  end

  defp edit_once(:props, tree, state), do: edit_map(:props, @prop_keys, tree, state)
  defp edit_once(:events, tree, state), do: edit_map(:events, @event_keys, tree, state)

  defp edit_once(:text, tree, state) do
    with_target(text_paths(tree), tree, state, fn path, tree, state ->
      {text, state} = gen_text(state)
      {update_at(tree, path, fn _old -> text end), state}
    end)
  end

  defp edit_once(:insert, tree, state) do
    with_target(widget_paths(tree), tree, state, fn path, tree, state ->
      %Widget{children: children} = get_at(tree, path)
      {index, state} = uniform0(length(children) + 1, state)

      {child, state, _counter, _budget} =
        gen_child(@max_depth - 1, state, max_id(tree) + 1, 6)

      {update_at(tree, path, &%{&1 | children: List.insert_at(&1.children, index, child)}), state}
    end)
  end

  defp edit_once(:remove, tree, state) do
    with_target(all_paths(tree) -- [[]], tree, state, fn path, tree, state ->
      {parent, [index]} = Enum.split(path, -1)
      {update_at(tree, parent, &%{&1 | children: List.delete_at(&1.children, index)}), state}
    end)
  end

  defp edit_once(:reorder, tree, state) do
    targets =
      Enum.filter(widget_paths(tree), fn path ->
        Enum.count(get_at(tree, path).children, &keyed?/1) >= 2
      end)

    with_target(targets, tree, state, fn path, tree, state ->
      %Widget{children: children} = get_at(tree, path)
      slots = for {child, i} <- Enum.with_index(children), keyed?(child), do: i
      {shuffled, state} = shuffle(Enum.map(slots, &Enum.at(children, &1)), state)
      placed = Map.new(Enum.zip(slots, shuffled))

      new_children =
        children
        |> Enum.with_index()
        |> Enum.map(fn {child, i} -> Map.get(placed, i, child) end)

      {update_at(tree, path, &%{&1 | children: new_children}), state}
    end)
  end

  defp edit_once(:type, tree, state) do
    with_target(widget_paths(tree), tree, state, fn path, tree, state ->
      %Widget{type: old_type} = get_at(tree, path)
      {type, state} = pick(@types -- [old_type], state)
      {update_at(tree, path, &%{&1 | type: type}), state}
    end)
  end

  defp edit_once(:id, tree, state) do
    with_target(widget_paths(tree), tree, state, fn path, tree, state ->
      fresh = "k#{max_id(tree) + 1}"
      {to_nil?, state} = chance(2, state)

      id =
        case get_at(tree, path) do
          %Widget{id: nil} -> fresh
          %Widget{} -> if to_nil?, do: nil, else: fresh
        end

      {update_at(tree, path, &%{&1 | id: id}), state}
    end)
  end

  defp edit_map(field, keys, tree, state) do
    with_target(widget_paths(tree), tree, state, fn path, tree, state ->
      {key, state} = pick(keys, state)
      map = Map.fetch!(get_at(tree, path), field)
      {remove?, state} = chance(2, state)

      {map, state} =
        if Map.has_key?(map, key) and remove? do
          {Map.delete(map, key), state}
        else
          {value, state} = map_value(field, key, state)
          {Map.put(map, key, value), state}
        end

      {update_at(tree, path, &Map.put(&1, field, map)), state}
    end)
  end

  defp map_value(:props, key, state), do: prop_value(key, state)
  defp map_value(:events, _key, state), do: pick(@handlers, state)

  defp with_target([], tree, state, _fun), do: {tree, state}

  defp with_target(paths, tree, state, fun) do
    {path, state} = pick(paths, state)
    fun.(path, tree, state)
  end

  @doc """
  For two trees with the same structure, the number of nodes whose props,
  events or text differ.
  """
  def changed_nodes(old, new) when is_binary(old) and is_binary(new),
    do: if(old === new, do: 0, else: 1)

  def changed_nodes(%Widget{} = old, %Widget{} = new) do
    own = if old.props === new.props and old.events === new.events, do: 0, else: 1

    own +
      (Enum.zip(old.children, new.children)
       |> Enum.map(fn {o, n} -> changed_nodes(o, n) end)
       |> Enum.sum())
  end

  # Core-widget trees (R-007). Only "Column", "Row", "Text" and "Button",
  # each with a random subset of its declared props, so the trees pass
  # `WidgetDef.validate_tree(tree, LiveViewNative.UI.Widgets.core())`. A
  # "Button" always has a label and never has children. No widget has two
  # adjacent text children in `core_trees/2` (edits in `core_pairs/2` may
  # create them).

  @core_types ["Column", "Row", "Text", "Button"]
  @core_edit_kinds [:reorder, :remove, :insert, :text, :props, :id, :swap]
  @core_labels ["Save", "Cancel", "+1", "-1", "Save & close", "<Next>", ~s("Quoted" it's)]
  @core_texts ["Count: 0", "Hello", "a < b & c > d", ~s(say "hi"), " padded "]

  @doc "Builds `count` valid core-widget trees from `seed`."
  def core_trees(seed, count) do
    {trees, _state} =
      Enum.map_reduce(1..count, seed(seed), fn _, state -> core_tree(state) end)

    trees
  end

  @doc "Builds `count` `{old, new}` pairs of valid core-widget trees from `seed`."
  def core_pairs(seed, count) do
    {pairs, _state} =
      Enum.map_reduce(1..count, seed(seed), fn _, state ->
        {old, state} = core_tree(state)
        {new, state} = core_edit(old, state)
        {{old, new}, state}
      end)

    pairs
  end

  @doc "A random valid core-widget tree whose root is a \"Column\" or a \"Row\"."
  def core_tree(state) do
    {type, state} = pick(["Column", "Row"], state)
    {tree, state, _counter, _budget} = gen_core_widget(type, 0, state, 0, @max_nodes)
    {tree, state}
  end

  defp gen_core_widget(type, depth, state, counter, budget) do
    {keyed?, state} = chance(2, state)
    {id, counter} = if keyed?, do: {"k#{counter}", counter + 1}, else: {nil, counter}
    {props, state} = gen_core_props(type, state)
    budget = budget - 1

    {count, state} =
      cond do
        type == "Button" -> {0, state}
        depth >= @max_depth or budget <= 0 -> {0, state}
        true -> uniform0(5, state)
      end

    {children, state, counter, budget} =
      Enum.reduce(1..count//1, {[], state, counter, budget}, fn
        _, {_children, _state, _counter, budget} = acc when budget <= 0 ->
          acc

        _, {children, state, counter, budget} ->
          after_text? = match?([text | _] when is_binary(text), children)

          {child, state, counter, budget} =
            gen_core_child(depth + 1, after_text?, state, counter, budget)

          {[child | children], state, counter, budget}
      end)

    {%Widget{type: type, id: id, props: props, children: Enum.reverse(children)}, state, counter,
     budget}
  end

  defp gen_core_child(depth, after_text?, state, counter, budget) do
    {text?, state} = chance(3, state)

    if text? and not after_text? do
      {text, state} = gen_core_text(state)
      {text, state, counter, budget - 1}
    else
      {type, state} = pick(@core_types, state)
      gen_core_widget(type, depth, state, counter, budget)
    end
  end

  defp gen_core_text(state) do
    {fixed?, state} = chance(4, state)

    if fixed? do
      pick(@core_texts, state)
    else
      gen_text(state)
    end
  end

  defp gen_core_props(type, state) do
    keys = core_prop_keys(type)

    {props, state} =
      Enum.reduce(keys, {%{}, state}, fn key, {props, state} ->
        {present?, state} = if key == :label, do: {true, state}, else: chance(2, state)

        if present? do
          {value, state} = core_prop_value(key, state)
          {Map.put(props, key, value), state}
        else
          {props, state}
        end
      end)

    {props, state}
  end

  defp core_prop_keys("Column"), do: [:spacing]
  defp core_prop_keys("Row"), do: [:spacing]
  defp core_prop_keys("Text"), do: [:font_size]
  defp core_prop_keys("Button"), do: [:label, :disabled, :variant, :width]

  defp core_prop_value(:spacing, state), do: uniform0(33, state)

  defp core_prop_value(:font_size, state) do
    {n, state} = :rand.uniform_s(33, state)
    {n + 7, state}
  end

  defp core_prop_value(:label, state) do
    {fixed?, state} = chance(2, state)

    if fixed? do
      pick(@core_labels, state)
    else
      {n, state} = :rand.uniform_s(50, state)
      {"label #{n}", state}
    end
  end

  defp core_prop_value(:disabled, state), do: chance(2, state)
  defp core_prop_value(:variant, state), do: pick([:filled, :outlined], state)

  defp core_prop_value(:width, state) do
    {n, state} = :rand.uniform_s(400, state)
    {float?, state} = chance(2, state)
    {if(float?, do: n + 0.5, else: n), state}
  end

  defp core_edit(tree, state) do
    {count, state} = :rand.uniform_s(5, state)

    Enum.reduce(1..count, {tree, state}, fn _, {tree, state} ->
      {kind, state} = pick(@core_edit_kinds, state)
      core_edit_once(kind, tree, state)
    end)
  end

  defp core_edit_once(:reorder, tree, state), do: edit_once(:reorder, tree, state)
  defp core_edit_once(:remove, tree, state), do: edit_once(:remove, tree, state)
  defp core_edit_once(:id, tree, state), do: edit_once(:id, tree, state)

  defp core_edit_once(:text, tree, state) do
    with_target(text_paths(tree), tree, state, fn path, tree, state ->
      {text, state} = gen_core_text(state)
      {update_at(tree, path, fn _old -> text end), state}
    end)
  end

  defp core_edit_once(:insert, tree, state) do
    targets = Enum.reject(widget_paths(tree), &(get_at(tree, &1).type == "Button"))

    with_target(targets, tree, state, fn path, tree, state ->
      %Widget{children: children} = get_at(tree, path)
      {index, state} = uniform0(length(children) + 1, state)

      {child, state, _counter, _budget} =
        gen_core_child(@max_depth - 1, false, state, max_id(tree) + 1, 6)

      {update_at(tree, path, &%{&1 | children: List.insert_at(&1.children, index, child)}), state}
    end)
  end

  defp core_edit_once(:props, tree, state) do
    with_target(widget_paths(tree), tree, state, fn path, tree, state ->
      %Widget{type: type, props: props} = get_at(tree, path)
      {key, state} = pick(core_prop_keys(type), state)
      {remove?, state} = chance(2, state)

      {props, state} =
        if key != :label and Map.has_key?(props, key) and remove? do
          {Map.delete(props, key), state}
        else
          {value, state} = core_prop_value(key, state)
          {Map.put(props, key, value), state}
        end

      {update_at(tree, path, &%{&1 | props: props}), state}
    end)
  end

  defp core_edit_once(:swap, tree, state) do
    targets = Enum.filter(widget_paths(tree), &(get_at(tree, &1).type in ["Column", "Row"]))

    with_target(targets, tree, state, fn path, tree, state ->
      swap = fn
        %Widget{type: "Column"} = w -> %{w | type: "Row"}
        %Widget{type: "Row"} = w -> %{w | type: "Column"}
      end

      {update_at(tree, path, swap), state}
    end)
  end

  # Tree helpers.

  defp all_paths(tree), do: tree |> paths([]) |> Enum.map(fn {path, _node} -> path end)

  defp widget_paths(tree) do
    for {path, %Widget{}} <- paths(tree, []), do: path
  end

  defp text_paths(tree) do
    for {path, text} <- paths(tree, []), is_binary(text), do: path
  end

  defp paths(%Widget{children: children} = widget, path) do
    [
      {path, widget}
      | children
        |> Enum.with_index()
        |> Enum.flat_map(fn {child, i} -> paths(child, path ++ [i]) end)
    ]
  end

  defp paths(text, path), do: [{path, text}]

  defp get_at(node, []), do: node
  defp get_at(%Widget{children: children}, [i | rest]), do: get_at(Enum.at(children, i), rest)

  defp update_at(node, [], fun), do: fun.(node)

  defp update_at(%Widget{children: children} = widget, [i | rest], fun) do
    %{widget | children: List.update_at(children, i, &update_at(&1, rest, fun))}
  end

  defp max_id(tree) do
    tree
    |> paths([])
    |> Enum.flat_map(fn
      {_path, %Widget{id: "k" <> n}} -> [String.to_integer(n)]
      _ -> []
    end)
    |> Enum.max(fn -> 0 end)
  end

  defp keyed?(%Widget{id: id}) when id != nil, do: true
  defp keyed?(_child), do: false

  # Random helpers over an explicit state.

  defp pick(list, state) do
    {n, state} = :rand.uniform_s(length(list), state)
    {Enum.at(list, n - 1), state}
  end

  # True with probability 1 / n.
  defp chance(n, state) do
    {k, state} = :rand.uniform_s(n, state)
    {k == 1, state}
  end

  # A random integer in 0..n - 1.
  defp uniform0(n, state) do
    {k, state} = :rand.uniform_s(n, state)
    {k - 1, state}
  end

  defp shuffle(list, state) do
    {keyed, state} =
      Enum.map_reduce(list, state, fn item, state ->
        {r, state} = :rand.uniform_s(state)
        {{r, item}, state}
      end)

    {keyed |> Enum.sort_by(&elem(&1, 0)) |> Enum.map(&elem(&1, 1)), state}
  end
end
