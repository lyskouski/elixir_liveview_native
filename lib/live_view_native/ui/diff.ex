defmodule LiveViewNative.UI.Diff do
  @moduledoc """
  Minimal, platform-neutral ops between two widget trees.

  `diff/2` compares two `LiveViewNative.UI.Widget` trees and returns a list of
  ops that turns the first into the second. Every renderer (HTML, SwiftUI,
  Jetpack) applies the same ops. `patch/2` is a pure reference implementation
  of those ops. See `docs/adr/R-005.md` for the reasons behind every rule
  below.

  ## Ops

  Ops apply in list order. Each path refers to the tree as it is after all
  earlier ops. A path is a list of 0-based child indexes from the root
  (`LiveViewNative.UI.Widget.path/0`); text nodes take up an index too.

  | Op | Meaning |
  |---|---|
  | `{:insert, path, child}` | Insert `child` (a widget with its subtree, or a binary) so that it ends up at `path`. The last element of `path` is the index in the parent, `0..length(children)`. |
  | `{:remove, path}` | Remove the child at `path` with its subtree. |
  | `{:move, parent_path, from, to}` | Inside the children of `parent_path`, take out the child at `from` and put it back so that it ends up at index `to`. The node keeps its subtree. `from == to` is never emitted. |
  | `{:update, path, changes}` | Change the node at `path` in place. For a widget, `changes` has `:props` and/or `:events`, each `%{set: map, unset: [atom]}`. For a text node, `changes` is `%{text: binary}`. An update never changes `type` or `id`. |

  **Root replacement.** When the two roots are not the same node, `diff/2`
  returns exactly `[{:remove, []}, {:insert, [], new}]`. `{:remove, []}` is
  the only op that leaves the tree empty, and the next op must be
  `{:insert, [], widget}`.

  In an `:update` for a widget, `:props` or `:events` is present only when
  something under it changed. `set` holds every key whose value is new or
  different (compared with `===`, so `1` and `1.0` differ) and `unset` holds
  every key that disappeared, sorted ascending.

  ## Matching rules

    * Two widgets are the same node only when their `type` and `id` are both
      equal. A change of `type` or `id` is a remove plus an insert.
    * Keyed children (non-nil `id`) are matched by `id` within the same
      parent, and only when `type` is equal too. A keyed child that changes
      position is a `:move`. A keyed child that changes parent is a remove
      from the old parent and an insert into the new one.
    * Unkeyed children (`id: nil` widgets and text nodes) are paired by
      position among the unkeyed children of the same parent. A pair matches
      only when both are text, or both are widgets of the same `type`.
      Otherwise, and for leftovers, they are removes and inserts.
    * Equal props, events and text give no op. Unchanged subtrees give no ops.

  ## Op order

  For each pair of matched widgets, in pre-order: the node's own `:update`,
  then the removes of its unmatched old children (descending index), then the
  moves, then the inserts of its unmatched new children (ascending index),
  then the matched children one by one (ascending new index). The output for
  a given pair of trees is therefore fully determined.

  ## What "minimal" means

  No op for anything that did not change, at most one `:update` per node, and
  keyed reorders only as moves. In one parent with `m` matched children, the
  number of moves is at most `m` minus the length of the longest increasing
  subsequence of their old indexes in new order. When matched unkeyed
  children sit between keyed ones this can exceed "keyed children minus their
  longest increasing subsequence": old `[k1, "u", k2]` to new `[k2, "u", k1]`
  needs 2 moves. It does not mean minimal tree edit distance.

  Unkeyed lists that change in the middle churn: old `["a", "b", "c"]` to new
  `["a", "c"]` gives `{:update, [1], %{text: "c"}}` and `{:remove, [2]}`.
  Give such children ids.

  ## Trust

  `diff/2` does not validate its input (it calls neither
  `LiveViewNative.UI.Widget.validate/1` nor
  `LiveViewNative.UI.WidgetDef.validate_tree/2`), to keep the per-update cost
  low. For trees that are not valid (duplicate ids, children that are neither
  widgets nor binaries, props that are not maps) the result is undefined and
  it may raise. Ids repeated across the layouts of one `Adaptive`, as
  `LiveViewNative.UI.Widget.validate/1` allows (`docs/adr/R-093.md`), are
  never siblings, so matching stays well defined for them.

  Between two ops the tree may briefly hold the same id twice: a keyed node
  that changes parent can be inserted into its new parent before it is
  removed from the old one.
  """

  alias LiveViewNative.UI.Widget

  @typedoc "Child indexes (0-based) from the root, after all earlier ops. `[]` is the root."
  @type path :: Widget.path()

  @typedoc """
  What an `:update` changes. For a widget: `:props` and/or `:events`, each
  with every new or changed key in `:set` and every removed key in `:unset`.
  For a text node: the new `:text`.
  """
  @type changes ::
          %{
            optional(:props) => %{set: %{optional(atom()) => term()}, unset: [atom()]},
            optional(:events) => %{set: %{optional(atom()) => String.t()}, unset: [atom()]}
          }
          | %{text: String.t()}

  @typedoc "One step that changes a widget tree."
  @type op ::
          {:insert, path(), Widget.child()}
          | {:remove, path()}
          | {:move, path(), non_neg_integer(), non_neg_integer()}
          | {:update, path(), changes()}

  @typedoc "The machine-readable cause of a `patch/2` error."
  @type error_reason ::
          :not_a_widget
          | :invalid_ops
          | :invalid_op
          | :path_not_found
          | :index_out_of_range
          | :text_update_on_widget
          | :widget_update_on_text
          | :invalid_changes
          | :invalid_child
          | :no_root
          | :root_exists

  @typedoc """
  A `patch/2` error. `index` is the 0-based position of the failing op in
  the list. `message` is for people; code should match on `op`, `index` and
  `reason`.
  """
  @type error :: %{
          op: op() | term() | nil,
          index: non_neg_integer() | nil,
          reason: error_reason(),
          message: String.t()
        }

  @doc """
  Returns the ops that turn `old` into `new`.

  Both arguments must be `%LiveViewNative.UI.Widget{}` trees. Raises
  `ArgumentError` when either is not. The trees are not validated; the
  result for invalid trees (for example with duplicate ids) is undefined.
  See the module documentation for the op format and matching rules.

  ## Examples

      iex> alias LiveViewNative.UI.{Diff, Widget}
      iex> old = Widget.new("Column", [], [Widget.new("Text", [size: 12], ["Hi"])])
      iex> new = Widget.new("Column", [], [Widget.new("Text", [size: 14], ["Hello"])])
      iex> Diff.diff(old, new)
      [{:update, [0], %{props: %{set: %{size: 14}, unset: []}}}, {:update, [0, 0], %{text: "Hello"}}]
      iex> Diff.patch(old, Diff.diff(old, new)) == {:ok, new}
      true

      iex> alias LiveViewNative.UI.{Diff, Widget}
      iex> old = Widget.new("Column", [id: "a"])
      iex> new = Widget.new("Column", [id: "b"])
      iex> Diff.diff(old, new) == [{:remove, []}, {:insert, [], new}]
      true

  """
  @spec diff(Widget.t(), Widget.t()) :: [op()]
  def diff(%Widget{} = old, %Widget{} = new) do
    if same_node?(old, new) do
      old |> diff_node(new, [], []) |> Enum.reverse()
    else
      [{:remove, []}, {:insert, [], new}]
    end
  end

  def diff(%Widget{}, new) do
    raise ArgumentError,
          "expected the new tree to be a %LiveViewNative.UI.Widget{}, got: #{inspect(new)}"
  end

  def diff(old, _new) do
    raise ArgumentError,
          "expected the old tree to be a %LiveViewNative.UI.Widget{}, got: #{inspect(old)}"
  end

  defp same_node?(%Widget{type: type, id: id}, %Widget{type: type, id: id}), do: true
  defp same_node?(_old, _new), do: false

  # Ops are prepended to `acc`; `diff/2` reverses once at the end.
  defp diff_node(old, new, path, acc) do
    acc =
      case node_changes(old, new) do
        nil -> acc
        changes -> [{:update, path, changes} | acc]
      end

    {pairs, unmatched_old, unmatched_new} = match_children(old.children, new.children)

    acc =
      unmatched_old
      |> Enum.sort(:desc)
      |> Enum.reduce(acc, fn i, acc -> [{:remove, path ++ [i]} | acc] end)

    acc = moves(pairs, path, acc)

    acc =
      unmatched_new
      |> Enum.sort()
      |> Enum.reduce(acc, fn {j, child}, acc -> [{:insert, path ++ [j], child} | acc] end)

    pairs
    |> Enum.sort_by(fn {_i, j, _old, _new} -> j end)
    |> Enum.reduce(acc, fn
      {_i, j, old_text, new_text}, acc when is_binary(old_text) ->
        if old_text === new_text do
          acc
        else
          [{:update, path ++ [j], %{text: new_text}} | acc]
        end

      {_i, j, old_child, new_child}, acc ->
        diff_node(old_child, new_child, path ++ [j], acc)
    end)
  end

  defp node_changes(old, new) do
    changes =
      [props: map_changes(old.props, new.props), events: map_changes(old.events, new.events)]
      |> Enum.reject(fn {_key, value} -> is_nil(value) end)

    if changes == [], do: nil, else: Map.new(changes)
  end

  defp map_changes(old, new) when old === new, do: nil

  defp map_changes(old, new) do
    set =
      for {key, value} <- new,
          not (Map.has_key?(old, key) and Map.fetch!(old, key) === value),
          into: %{},
          do: {key, value}

    unset = for {key, _value} <- old, not Map.has_key?(new, key), do: key

    if set == %{} and unset == [] do
      nil
    else
      %{set: set, unset: Enum.sort(unset)}
    end
  end

  # Returns `{pairs, unmatched_old, unmatched_new}`:
  #   * `pairs` - `{old_index, new_index, old_child, new_child}` in old order
  #   * `unmatched_old` - old indexes
  #   * `unmatched_new` - `{new_index, new_child}`
  defp match_children(old_children, new_children) do
    old_indexed = Enum.with_index(old_children)
    new_indexed = Enum.with_index(new_children)

    keyed_old =
      for {%Widget{id: id} = child, i} <- old_indexed, id != nil, into: %{}, do: {id, {i, child}}

    {keyed_pairs, keyed_unmatched_new} =
      new_indexed
      |> Enum.filter(&keyed?/1)
      |> Enum.reduce({[], []}, fn {%Widget{id: id, type: type} = child, j}, {pairs, unmatched} ->
        case keyed_old do
          %{^id => {i, %Widget{type: ^type} = old_child}} ->
            {[{i, j, old_child, child} | pairs], unmatched}

          _ ->
            {pairs, [{j, child} | unmatched]}
        end
      end)

    unkeyed_old = Enum.reject(old_indexed, &keyed?/1)
    unkeyed_new = Enum.reject(new_indexed, &keyed?/1)

    {unkeyed_pairs, unkeyed_unmatched_old, unkeyed_unmatched_new} =
      pair_unkeyed(unkeyed_old, unkeyed_new, [], [], [])

    pairs = Enum.sort(keyed_pairs ++ unkeyed_pairs)
    matched_old = MapSet.new(pairs, fn {i, _j, _old, _new} -> i end)

    keyed_unmatched_old =
      for {%Widget{id: id}, i} <- old_indexed,
          id != nil,
          not MapSet.member?(matched_old, i),
          do: i

    {pairs, keyed_unmatched_old ++ unkeyed_unmatched_old,
     keyed_unmatched_new ++ unkeyed_unmatched_new}
  end

  defp keyed?({%Widget{id: id}, _index}) when id != nil, do: true
  defp keyed?(_other), do: false

  defp pair_unkeyed([{old, i} | old_rest], [{new, j} | new_rest], pairs, uo, un) do
    if unkeyed_match?(old, new) do
      pair_unkeyed(old_rest, new_rest, [{i, j, old, new} | pairs], uo, un)
    else
      pair_unkeyed(old_rest, new_rest, pairs, [i | uo], [{j, new} | un])
    end
  end

  defp pair_unkeyed(old_rest, new_rest, pairs, uo, un) do
    uo = Enum.reduce(old_rest, uo, fn {_old, i}, acc -> [i | acc] end)
    un = Enum.reduce(new_rest, un, fn {new, j}, acc -> [{j, new} | acc] end)
    {pairs, uo, un}
  end

  defp unkeyed_match?(old, new) when is_binary(old) and is_binary(new), do: true
  defp unkeyed_match?(%Widget{type: type}, %Widget{type: type}), do: true
  defp unkeyed_match?(_old, _new), do: false

  # After the removes, the parent's children are exactly the matched old
  # children in old order. Children on one longest increasing subsequence of
  # old indexes (taken in new order) stay; the others are moved, walking the
  # target order backwards, so that each lands right before its successor.
  defp moves(pairs, path, acc) do
    current = Enum.map(pairs, fn {i, _j, _old, _new} -> i end)

    target =
      pairs
      |> Enum.sort_by(fn {_i, j, _old, _new} -> j end)
      |> Enum.map(fn {i, _j, _old, _new} -> i end)

    if current == target do
      acc
    else
      stay = lis(target)
      last = length(target) - 1

      {_current, acc, _next} =
        target
        |> Enum.with_index()
        |> Enum.reverse()
        |> Enum.reduce({current, acc, nil}, fn {x, t}, {current, acc, next} ->
          if MapSet.member?(stay, x) do
            {current, acc, x}
          else
            from = index_of(current, x)

            to =
              if t == last do
                last
              else
                j = index_of(current, next)
                if from < j, do: j - 1, else: j
              end

            if from == to do
              {current, acc, x}
            else
              current = current |> List.delete_at(from) |> List.insert_at(to, x)
              {current, [{:move, path, from, to} | acc], x}
            end
          end
        end)

      acc
    end
  end

  defp index_of(list, value), do: Enum.find_index(list, &(&1 == value))

  # Returns the set of values on one longest strictly increasing subsequence
  # of `list` (values are distinct), by patience sorting with predecessor
  # links. `tails` maps pile number to `{value, position}` of its top.
  defp lis([]), do: MapSet.new()

  defp lis(list) do
    values = List.to_tuple(list)

    {tails, size, preds} =
      list
      |> Enum.with_index()
      |> Enum.reduce({%{}, 0, %{}}, fn {value, pos}, {tails, size, preds} ->
        pile = first_pile_at_least(tails, value, 0, size)
        pred = if pile > 0, do: elem(Map.fetch!(tails, pile - 1), 1), else: nil
        size = if pile == size, do: size + 1, else: size
        {Map.put(tails, pile, {value, pos}), size, Map.put(preds, pos, pred)}
      end)

    {_value, last_pos} = Map.fetch!(tails, size - 1)
    collect_lis(last_pos, preds, values, MapSet.new())
  end

  defp first_pile_at_least(_tails, _value, low, high) when low >= high, do: low

  defp first_pile_at_least(tails, value, low, high) do
    mid = div(low + high, 2)
    {top, _pos} = Map.fetch!(tails, mid)

    if top >= value do
      first_pile_at_least(tails, value, low, mid)
    else
      first_pile_at_least(tails, value, mid + 1, high)
    end
  end

  defp collect_lis(nil, _preds, _values, acc), do: acc

  defp collect_lis(pos, preds, values, acc) do
    collect_lis(Map.fetch!(preds, pos), preds, values, MapSet.put(acc, elem(values, pos)))
  end

  @doc """
  Applies `ops` in order to `tree`.

  This is a pure reference implementation of the op format described in the
  module documentation, used by the tests and by the in-memory test renderer.
  It does not validate the trees it builds.

  Returns `{:ok, tree}`, or `{:error, error}` for the first op that cannot be
  applied, where `error` has the keys `:op`, `:index` (0-based position of
  the op in the list), `:reason` and `:message`. A list that ends with the
  tree removed gives `:no_root` with `op: nil` and `index: length(ops)`. When
  `tree` is not a widget or `ops` is not a proper list, `op` and `index` are
  `nil`. This function never raises.

  An update on a widget computes `props |> Map.drop(unset) |> Map.merge(set)`,
  and the same for `events`. Unsetting a key that is not present is not an
  error. A node on the path whose `props`, `events` or `children` have the
  wrong shape gives `:path_not_found` (for its children) or `:not_a_widget`
  (when it is the target of an update).

  ## Examples

      iex> alias LiveViewNative.UI.{Diff, Widget}
      iex> {:ok, tree} = Diff.patch(Widget.new("Column"), [{:insert, [0], "Hi"}])
      iex> tree.children
      ["Hi"]

      iex> alias LiveViewNative.UI.{Diff, Widget}
      iex> {:error, error} = Diff.patch(Widget.new("Column"), [{:remove, [3]}])
      iex> {error.index, error.reason}
      {0, :index_out_of_range}

  """
  @spec patch(Widget.t(), [op()]) :: {:ok, Widget.t()} | {:error, error()}
  def patch(tree, ops) do
    cond do
      not widget?(tree) ->
        {:error, error(nil, nil, :not_a_widget, "the tree must be a %#{inspect(Widget)}{}")}

      not proper_list?(ops) ->
        {:error, error(nil, nil, :invalid_ops, "ops must be a proper list")}

      true ->
        apply_all(ops, {:tree, tree}, 0)
    end
  end

  defp apply_all([], {:tree, tree}, _index), do: {:ok, tree}

  defp apply_all([], :empty, index) do
    {:error, error(nil, index, :no_root, "the ops leave the tree without a root")}
  end

  defp apply_all([op | rest], state, index) do
    case apply_op(state, op) do
      {:ok, %Widget{} = tree} -> apply_all(rest, {:tree, tree}, index + 1)
      {:ok, state} -> apply_all(rest, state, index + 1)
      {:error, reason} -> {:error, error(op, index, reason, reason_text(reason))}
    end
  end

  defp apply_op(state, op) do
    with :ok <- check_op(op) do
      do_apply_op(state, op)
    end
  end

  defp check_op({:insert, path, child}) do
    cond do
      not path?(path) -> {:error, :invalid_op}
      not (widget?(child) or is_binary(child)) -> {:error, :invalid_child}
      true -> :ok
    end
  end

  defp check_op({:remove, path}), do: if(path?(path), do: :ok, else: {:error, :invalid_op})

  defp check_op({:move, path, from, to}) do
    if path?(path) and index?(from) and index?(to), do: :ok, else: {:error, :invalid_op}
  end

  defp check_op({:update, path, changes}) do
    cond do
      not path?(path) -> {:error, :invalid_op}
      not changes?(changes) -> {:error, :invalid_changes}
      true -> :ok
    end
  end

  defp check_op(_op), do: {:error, :invalid_op}

  defp do_apply_op(:empty, {:insert, [], %Widget{} = tree}), do: {:ok, {:tree, tree}}
  defp do_apply_op(:empty, {:insert, [], _text}), do: {:error, :invalid_child}
  defp do_apply_op(:empty, _op), do: {:error, :no_root}

  defp do_apply_op({:tree, _tree}, {:insert, [], _child}), do: {:error, :root_exists}
  defp do_apply_op({:tree, _tree}, {:remove, []}), do: {:ok, :empty}

  defp do_apply_op({:tree, tree}, {:insert, path, child}) do
    {parent, [index]} = Enum.split(path, -1)

    update_children(tree, parent, fn children ->
      if index <= length(children) do
        {:ok, List.insert_at(children, index, child)}
      else
        {:error, :index_out_of_range}
      end
    end)
  end

  defp do_apply_op({:tree, tree}, {:remove, path}) do
    {parent, [index]} = Enum.split(path, -1)

    update_children(tree, parent, fn children ->
      if index < length(children) do
        {:ok, List.delete_at(children, index)}
      else
        {:error, :index_out_of_range}
      end
    end)
  end

  defp do_apply_op({:tree, tree}, {:move, path, from, to}) do
    update_children(tree, path, fn children ->
      if from < length(children) and to < length(children) do
        {child, rest} = List.pop_at(children, from)
        {:ok, List.insert_at(rest, to, child)}
      else
        {:error, :index_out_of_range}
      end
    end)
  end

  defp do_apply_op({:tree, tree}, {:update, path, changes}) do
    update_tree(tree, path, &update_node(&1, changes))
  end

  defp update_node(text, %{text: new_text}) when is_binary(text), do: {:ok, new_text}
  defp update_node(text, _changes) when is_binary(text), do: {:error, :widget_update_on_text}
  defp update_node(_widget, %{text: _}), do: {:error, :text_update_on_widget}

  defp update_node(%Widget{props: props, events: events} = widget, changes)
       when is_map(props) and is_map(events) do
    {:ok,
     %{
       widget
       | props: apply_set_unset(props, Map.get(changes, :props)),
         events: apply_set_unset(events, Map.get(changes, :events))
     }}
  end

  defp update_node(_widget, _changes), do: {:error, :not_a_widget}

  defp apply_set_unset(map, nil), do: map

  defp apply_set_unset(map, %{set: set, unset: unset}),
    do: map |> Map.drop(unset) |> Map.merge(set)

  # Replaces the children of the widget at `path` with the result of `fun`.
  # A target that is text or not a well-formed widget cannot be a parent, so
  # it gives :path_not_found.
  defp update_children(tree, path, fun) do
    update_tree(tree, path, fn node ->
      if widget?(node) do
        with {:ok, children} <- fun.(node.children), do: {:ok, %{node | children: children}}
      else
        {:error, :path_not_found}
      end
    end)
  end

  # Walks `path` from `node` and replaces the node at its end with the result
  # of `fun`. Children lists are checked before use, so nothing raises.
  defp update_tree(node, [], fun), do: fun.(node)

  defp update_tree(%Widget{children: children} = widget, [index | rest], fun) do
    with true <- proper_list?(children) and index < length(children),
         child = Enum.at(children, index),
         true <- rest == [] or widget?(child) do
      with {:ok, new_child} <- update_tree(child, rest, fun) do
        {:ok, %{widget | children: List.replace_at(children, index, new_child)}}
      end
    else
      false -> {:error, :path_not_found}
    end
  end

  defp update_tree(_node, _path, _fun), do: {:error, :path_not_found}

  defp widget?(%Widget{type: _, id: _, props: _, children: children, events: _}),
    do: proper_list?(children)

  defp widget?(_other), do: false

  defp path?(path), do: proper_list?(path) and Enum.all?(path, &index?/1)

  defp index?(value), do: is_integer(value) and value >= 0

  defp changes?(%{text: text} = changes) when map_size(changes) == 1, do: is_binary(text)

  defp changes?(changes) when is_map(changes) and map_size(changes) > 0 do
    Enum.all?(changes, fn
      {key, value} when key in [:props, :events] -> set_unset?(value)
      _other -> false
    end)
  end

  defp changes?(_changes), do: false

  defp set_unset?(%{set: set, unset: unset} = value) when map_size(value) == 2,
    do: is_map(set) and proper_list?(unset)

  defp set_unset?(_value), do: false

  defp proper_list?([]), do: true
  defp proper_list?([_ | rest]), do: proper_list?(rest)
  defp proper_list?(_other), do: false

  defp reason_text(:invalid_op), do: "op must be one of the four op shapes with valid paths"
  defp reason_text(:path_not_found), do: "path does not exist in the tree"
  defp reason_text(:index_out_of_range), do: "index is out of range for the parent's children"
  defp reason_text(:text_update_on_widget), do: "a text update cannot apply to a widget"
  defp reason_text(:widget_update_on_text), do: "a props or events update cannot apply to text"
  defp reason_text(:invalid_changes), do: "changes have an invalid shape"
  defp reason_text(:invalid_child), do: "inserted child must be a widget, or text below the root"
  defp reason_text(:no_root), do: "after removing the root, the next op must insert a root"
  defp reason_text(:root_exists), do: "a root can be inserted only right after removing it"
  defp reason_text(:not_a_widget), do: "the target node is not a well-formed widget"

  defp error(op, index, reason, text) do
    prefix = if index, do: "op at index #{index}: ", else: ""
    %{op: op, index: index, reason: reason, message: prefix <> text}
  end
end
