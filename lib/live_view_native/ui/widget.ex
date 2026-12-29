defmodule LiveViewNative.UI.Widget do
  @moduledoc """
  A platform-neutral node of the widget tree.

  Every platform renders the same tree of `%LiveViewNative.UI.Widget{}`
  structs (see ADR 0001 and `docs/adr/R-002.md`). A node has five fields:

    * `:type` - a non-empty string naming the widget, matching the tag name
      returned by `LiveViewNative.Template.Parser.parse_document/2`, for
      example `"Text"`, `"Column"` or `"Button"`. It is a string, not an atom,
      so that template input never creates atoms at runtime.
    * `:id` - `nil` or a non-empty string. Ids must be unique in the tree,
      except that different `AdaptiveLayout` children of one `Adaptive`
      may reuse ids, because only one of them is ever rendered
      (`docs/adr/R-093.md`).
    * `:props` - a map with atom keys. Values can be any term. The reserved
      keys `:id`, `:events` and `:children` must not appear in it.
    * `:children` - a list whose elements are either `%Widget{}` structs or
      binaries. A binary is a text node; it is not wrapped in a `"Text"`
      widget.
    * `:events` - a map from an atom event name (for example `:on_press`) to a
      non-empty string, the server event name later passed to
      `handle_event/3`.

  `new/3` builds a node without validating it, so trees can be built step by
  step. Call `validate/1` to check a whole tree; it returns every structural
  problem at once, each with the path of the node it belongs to.

  `validate/1` checks only the generic structure. Which props a given `type`
  accepts is declared by `LiveViewNative.UI.WidgetDef` (roadmap item R-003).
  Accessibility metadata (role, name, value and state) is declared per widget
  type by `LiveViewNative.UI.WidgetDef` and derived from `props`. It is not
  stored on this struct.
  """

  @enforce_keys [:type]
  defstruct [:type, :id, props: %{}, children: [], events: %{}]

  @typedoc "A widget tree node."
  @type t :: %__MODULE__{
          type: String.t(),
          id: String.t() | nil,
          props: %{optional(atom()) => term()},
          children: [child()],
          events: %{optional(atom()) => String.t()}
        }

  @typedoc "A child of a widget: another widget or a text node."
  @type child :: t() | String.t()

  @typedoc "Child indexes (0-based) from the root. `[]` is the root."
  @type path :: [non_neg_integer()]

  @typedoc "The widget field an error belongs to."
  @type field :: :type | :id | :props | :children | :events

  @typedoc "The machine-readable cause of a validation error."
  @type reason ::
          :not_a_widget
          | :invalid_type
          | :invalid_id
          | :duplicate_id
          | :invalid_props
          | :invalid_prop_key
          | :reserved_prop_key
          | :invalid_children
          | :invalid_child
          | :invalid_events
          | :invalid_event_name
          | :invalid_event_handler

  @typedoc """
  A validation error. `message` is for people; code should match on
  `path`, `field` and `reason`.
  """
  @type error :: %{path: path(), field: field(), reason: reason(), message: String.t()}

  @reserved_prop_keys [:id, :events, :children]

  @doc """
  Builds a widget without validating it.

  `attrs` is a map or a keyword list. The `:id` key becomes the widget's `id`,
  the `:events` key (a map or a keyword list) becomes its `events`, and every
  other entry goes into `props` as given. `children` must be a list.

  Raises `ArgumentError` only when an argument has the wrong shape: `attrs`
  is neither a map nor a keyword list, `children` is not a list, or `:events`
  is neither a map nor a keyword list. Use `validate/1` to check the tree.

  ## Examples

      iex> widget = LiveViewNative.UI.Widget.new("Text", [id: "t", size: 12], ["Hi"])
      iex> {widget.type, widget.id, widget.props, widget.children, widget.events}
      {"Text", "t", %{size: 12}, ["Hi"], %{}}

  """
  @spec new(String.t(), map() | keyword(), [child()]) :: t()
  def new(type, attrs \\ %{}, children \\ []) do
    attrs = attrs_to_map!(attrs)

    unless is_list(children) do
      raise ArgumentError, "expected children to be a list, got: #{inspect(children)}"
    end

    {id, attrs} = Map.pop(attrs, :id)
    {events, props} = Map.pop(attrs, :events, %{})

    %__MODULE__{
      type: type,
      id: id,
      props: props,
      children: children,
      events: events_to_map!(events)
    }
  end

  defp attrs_to_map!(attrs) when is_map(attrs), do: attrs

  defp attrs_to_map!(attrs) when is_list(attrs) do
    if Keyword.keyword?(attrs) do
      Map.new(attrs)
    else
      raise ArgumentError,
            "expected attrs to be a map or a keyword list, got: #{inspect(attrs)}"
    end
  end

  defp attrs_to_map!(attrs) do
    raise ArgumentError, "expected attrs to be a map or a keyword list, got: #{inspect(attrs)}"
  end

  defp events_to_map!(events) when is_map(events), do: events

  defp events_to_map!(events) when is_list(events) do
    if Keyword.keyword?(events) do
      Map.new(events)
    else
      raise ArgumentError,
            "expected :events to be a map or a keyword list, got: #{inspect(events)}"
    end
  end

  defp events_to_map!(events) do
    raise ArgumentError,
          "expected :events to be a map or a keyword list, got: #{inspect(events)}"
  end

  @doc """
  Checks the structure of a whole widget tree.

  Returns `{:ok, widget}` when the tree is valid. Otherwise returns
  `{:error, errors}`, where `errors` lists every problem in depth-first
  pre-order: for each node, its own errors come first (in field order `type`,
  `id`, `props`, `children`, `events`), then its children by index. Entries of
  `props` and `events` are checked in sorted key order.

  A duplicate id is reported at the later node in pre-order. The children
  of a widget of type `"Adaptive"` are alternative layouts: an id may
  appear once in each of them, but still clashes with the same id anywhere
  else in the tree. A value that is
  not a `%Widget{}` is reported as `:not_a_widget` and nothing else is
  checked. This function never raises.

  ## Examples

      iex> alias LiveViewNative.UI.Widget
      iex> tree = Widget.new("Column", [id: "root"], [Widget.new("Text", [], ["Hi"])])
      iex> {:ok, %Widget{}} = Widget.validate(tree)
      iex> Widget.validate(tree) == {:ok, tree}
      true

      iex> alias LiveViewNative.UI.Widget
      iex> {:error, [error]} = Widget.validate(Widget.new(""))
      iex> {error.path, error.field, error.reason}
      {[], :type, :invalid_type}

  """
  @spec validate(term()) :: {:ok, t()} | {:error, [error(), ...]}
  def validate(%__MODULE__{type: _, id: _, props: _, children: _, events: _} = widget) do
    case walk(widget, [], MapSet.new(), []) do
      {_seen, []} -> {:ok, widget}
      {_seen, acc} -> {:error, Enum.reverse(acc)}
    end
  end

  def validate(other) do
    {:error,
     [
       error(
         [],
         :type,
         :not_a_widget,
         other,
         "type of value must be a %#{inspect(__MODULE__)}{} struct"
       )
     ]}
  end

  # Errors are prepended to `acc`; `validate/1` reverses once at the end.
  # A node's own fields are checked first, then its children are visited.
  defp walk(widget, path, seen, acc) do
    acc = check_type(widget.type, path, acc)
    {seen, acc} = check_id(widget.id, path, seen, acc)
    acc = check_props(widget.props, path, acc)
    acc = check_children_list(widget.children, path, acc)
    acc = check_events(widget.events, path, acc)

    case widget.type do
      "Adaptive" -> visit_layouts(widget.children, path, seen, acc)
      _other -> visit_children(widget.children, path, seen, acc)
    end
  end

  # The children of an `"Adaptive"` are alternative layouts, of which only
  # one is ever rendered (docs/adr/R-093.md, D3). Each child is walked from
  # the same incoming `seen` set, so the same id may appear in two layouts,
  # and the outgoing set is the union, so an id outside the `Adaptive`
  # still clashes with every copy inside it.
  defp visit_layouts(children, path, seen, acc) do
    if proper_list?(children) do
      children
      |> Enum.with_index()
      |> Enum.reduce({seen, acc}, fn {child, index}, {union, acc} ->
        {child_seen, acc} = do_visit_children([{child, index}], path, seen, acc, :indexed)
        {MapSet.union(union, child_seen), acc}
      end)
    else
      {seen, acc}
    end
  end

  defp check_type(type, _path, acc) when is_binary(type) and type != "", do: acc

  defp check_type(type, path, acc) do
    [error(path, :type, :invalid_type, type, "type must be a non-empty string") | acc]
  end

  defp check_id(nil, _path, seen, acc), do: {seen, acc}

  defp check_id(id, path, seen, acc) when is_binary(id) and id != "" do
    if MapSet.member?(seen, id) do
      {seen, [error(path, :id, :duplicate_id, id, "id must be unique in the tree") | acc]}
    else
      {MapSet.put(seen, id), acc}
    end
  end

  defp check_id(id, path, seen, acc) do
    {seen, [error(path, :id, :invalid_id, id, "id must be nil or a non-empty string") | acc]}
  end

  defp check_props(props, path, acc) when is_map(props) do
    props
    |> Map.keys()
    |> Enum.sort()
    |> Enum.reduce(acc, fn
      key, acc when key in @reserved_prop_keys ->
        [
          error(
            path,
            :props,
            :reserved_prop_key,
            key,
            "props key must not be one of #{inspect(@reserved_prop_keys)}"
          )
          | acc
        ]

      key, acc when is_atom(key) ->
        acc

      key, acc ->
        [error(path, :props, :invalid_prop_key, key, "props key must be an atom") | acc]
    end)
  end

  defp check_props(props, path, acc) do
    [error(path, :props, :invalid_props, props, "props must be a map") | acc]
  end

  defp check_children_list(children, path, acc) do
    if proper_list?(children) do
      acc
    else
      [error(path, :children, :invalid_children, children, "children must be a list") | acc]
    end
  end

  # An improper list (`["a" | :tail]`) passes `is_list/1` but cannot be
  # enumerated, so it is reported as `:invalid_children` instead of raising.
  defp proper_list?([]), do: true
  defp proper_list?([_ | rest]), do: proper_list?(rest)
  defp proper_list?(_other), do: false

  defp visit_children(children, path, seen, acc) do
    if proper_list?(children) do
      do_visit_children(children, path, seen, acc)
    else
      {seen, acc}
    end
  end

  defp do_visit_children(children, path, seen, acc) do
    do_visit_children(Enum.with_index(children), path, seen, acc, :indexed)
  end

  defp do_visit_children(indexed, path, seen, acc, :indexed) do
    indexed
    |> Enum.reduce({seen, acc}, fn
      # Listing every field also rejects maps that carry `__struct__: Widget`
      # but lack fields, so walking them reports :invalid_child, not KeyError.
      {%__MODULE__{type: _, id: _, props: _, children: _, events: _} = child, index}, {seen, acc} ->
        walk(child, path ++ [index], seen, acc)

      {text, _index}, {seen, acc} when is_binary(text) ->
        {seen, acc}

      {child, index}, {seen, acc} ->
        {seen,
         [
           error(
             path ++ [index],
             :children,
             :invalid_child,
             child,
             "children element must be a %#{inspect(__MODULE__)}{} or a string"
           )
           | acc
         ]}
    end)
  end

  defp check_events(events, path, acc) when is_map(events) do
    events
    |> Enum.sort()
    |> Enum.reduce(acc, fn {name, handler}, acc ->
      acc =
        if is_atom(name) do
          acc
        else
          [
            error(
              path,
              :events,
              :invalid_event_name,
              name,
              "events key (the event name) must be an atom"
            )
            | acc
          ]
        end

      if is_binary(handler) and handler != "" do
        acc
      else
        [
          error(
            path,
            :events,
            :invalid_event_handler,
            handler,
            "events value (the event handler) must be a non-empty string"
          )
          | acc
        ]
      end
    end)
  end

  defp check_events(events, path, acc) do
    [error(path, :events, :invalid_events, events, "events must be a map") | acc]
  end

  defp error(path, field, reason, value, text) do
    %{
      path: path,
      field: field,
      reason: reason,
      message: "widget at path #{inspect(path)}: #{text}, got: #{inspect(value)}"
    }
  end
end
