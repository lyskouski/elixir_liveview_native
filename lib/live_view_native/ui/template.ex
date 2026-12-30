defmodule LiveViewNative.UI.Template do
  @moduledoc """
  Converts a rendered `~LVN` template into a validated
  `LiveViewNative.UI.Widget` tree (see `docs/adr/R-004.md`).

  This is the step of the shared pipeline from ADR 0001 that sits between
  the template and the widget tree:

      ~LVN template -> rendered markup -> LiveViewNative.Template.Parser
                    -> %LiveViewNative.UI.Widget{} tree

  Developers keep writing screens with `~LVN`, including `:for`, `:if`,
  `<%= for %>`, `<%= if %>` and function components. All of them are
  rendered into ordinary markup before parsing, so they need no special
  handling here and keep their template order.

      defmodule MyApp.Screen do
        import LiveViewNative.Component, only: [sigil_LVN: 2]

        def render(assigns) do
          ~LVN\"""
          <Column spacing="8"><Text :for={item <- @items}>{item}</Text></Column>
          \"""
        end
      end

      {:ok, tree} =
        LiveViewNative.UI.Template.to_widget(
          MyApp.Screen.render(%{items: ["a", "b"]}),
          widgets: [MyApp.Widgets.Column, MyApp.Widgets.Text]
        )

  ## Steps

    1. A `%Phoenix.LiveView.Rendered{}` (the value of a `~LVN` sigil) is
       turned into markup with `Phoenix.HTML.Safe.to_iodata/1` and
       `IO.iodata_to_binary/1`. A binary is used as it is.
    2. Markup that is not valid UTF-8 gives a `:parse_error`.
    3. The markup is parsed with
       `LiveViewNative.Template.Parser.parse_document(markup, strip_comments: true)`.
       A parser error, or a crash inside the parser, gives one `:parse_error`.
       So does markup the parser cannot read to the end, such as a stray
       closing tag or `/>` after the root (`<Column></Column></Row>...`):
       the content after it is never dropped silently.
    4. After comments and whitespace-only text are dropped, the document must
       hold exactly one element and no other text. Otherwise the result is
       one `:invalid_root` error.
    5. The element tree is walked depth-first and mapped to widgets with the
       rules below. Every problem in the whole tree is collected.
    6. If the walk found no problems, the tree is passed to
       `LiveViewNative.UI.WidgetDef.validate_tree/2` and its result is
       returned unchanged: `{:ok, tree_with_defaults}`, or its errors, such
       as `:missing_required_prop` or `:duplicate_id`. If the walk found
       problems, they are returned and `validate_tree/2` is not called, so no
       problem is reported twice.

  ## Mapping rules

    * **Element.** The tag becomes `Widget.type` unchanged. The definition
      for it is looked up in the `:widgets` option. A tag that no module in
      `:widgets` declares gives `:unknown_widget_type`; its attributes other
      than `id` are ignored, and its children are still converted.
    * **`id`.** The attribute named exactly `id` becomes `Widget.id`, never a
      prop. An empty `id=""` is reported by `LiveViewNative.UI.Widget.validate/1`
      as `:invalid_id`.
    * **Other attributes** become props. An attribute matches a declared prop
      when its name equals the prop name, or equals it after every `-` is
      replaced with `_`. So both `font_size` and `font-size` set
      `:font_size`. The prop atom always comes from the widget declaration;
      template input never creates atoms.
    * **Events.** An attribute that matches an event the widget declares
      with `event/2` (by the same rule, so `on_press` and `on-press` both
      match `:on_press`) becomes an entry in `Widget.events`, not a prop:
      `<Button id="inc" label="+" on_press="inc" />` gives
      `events: %{on_press: "inc"}`. The value is the handler name passed to
      `handle_event/3` and is kept as the string. An empty value gives
      `:invalid_attribute_value`. The event atom comes from the declaration.
    * An attribute that matches no declared prop or event gives
      `:unknown_attribute`. That includes `class`, `style` and `phx-*`
      attributes such as `phx-click`: write the platform-neutral `on_*`
      event names the widget declares instead.
    * Two attributes on one element that set the same prop or event (for
      example `font-size` and `font_size`, `on_press` and `on-press`, or `id`
      twice) give `:duplicate_attribute` for each later one. The first value
      is used.
    * **Text** children become binary children exactly as the parser returns
      them: they are not trimmed and not wrapped in a `"Text"` widget.
      Interpolation such as `Hello {@name}!` is rendered first, so it arrives
      as one binary. The entities `&lt; &gt; &amp; &quot; &#39;` are decoded,
      so a value from an assign arrives equal to the assign.

  ## Converting attribute values

  Rendered markup holds only strings, and `LiveViewNative.UI.WidgetDef`
  never converts values, so each value is converted by its declared prop
  type:

  | Declared type | Conversion | Error when |
  |---|---|---|
  | `:string`, `:any` | kept as the string | never |
  | `:integer` | `Integer.parse/1` must use the whole string | anything else, such as `"3px"`, `""` or `"1.0"` |
  | `:float` | `Float.parse/1` must use the whole string; `"2"` becomes `2.0` | anything else |
  | `:number` | an integer if the whole string is one, otherwise the `:float` rule | neither parses |
  | `:boolean` | `"true"`, `""` or the attribute's own name → `true`; `"false"` → `false` | any other string, such as `"yes"` or `"1"` |
  | `{:one_of, values}` | the first item of `values` whose `to_string/1` equals the string | no item matches |
  | `{:or, types}` | each item of `types` in order; the first conversion that succeeds wins, so `"16"` becomes `16` and `"m"` becomes `:m` for `{:or, [:integer, {:one_of, [:m]}]}` | no item converts (it cannot be set at all when no item can be) |
  | `:atom`, `:map`, `:list`, `{:list, _}` | cannot be set from a template attribute | always |

  A failed conversion gives `:invalid_attribute_value`.

  How `~LVN` renders dynamic attribute values matters here:

    * `label={nil}` drops the attribute, which is the same as leaving it out.
    * `disabled={true}` renders `disabled="true"` and `disabled={false}`
      renders `disabled="false"`; a bare `disabled` is parsed as
      `disabled="disabled"`. All of them convert as expected.
    * `spacing={8}` renders `"8"` and converts back to `8`.
    * Lists and maps render as JSON, which is why `:map`, `:list` and
      `{:list, _}` props cannot be set from a template.

  ## Errors

  Every error made by this module is a map with six keys: the
  `t:LiveViewNative.UI.Widget.error/0` keys `:path`, `:field`, `:reason` and
  `:message`, plus `:attribute` and `:range`. Paths are 0-based child indexes
  from the root, and a text child takes up an index too.

  | reason | path | field | `attribute` | `range` |
  |---|---|---|---|---|
  | `:parse_error` | `[]` | `:type` | `nil` | the parser range, never `nil` |
  | `:invalid_root` | `[]` | `:type` | `nil` | `nil` |
  | `:unknown_widget_type` | the node | `:type` | `nil` | `nil` |
  | `:unknown_attribute` | the node | `:props` | the attribute name | `nil` |
  | `:invalid_attribute_value` | the node | `:props` | the attribute name | `nil` |
  | `:duplicate_attribute` | the node | `:props` | the later attribute name | `nil` |

  Errors come in depth-first pre-order: for each element, its own errors
  first (the unknown type, or its attribute errors in attribute order), then
  the errors of its children in child order. All errors are returned, not
  only the first.

  Errors returned by `LiveViewNative.UI.WidgetDef.validate_tree/2` keep
  their own shape (with `:prop` instead of `:attribute` and `:range`), so do
  not rely on `:attribute` or `:range` being present: match on `:reason`
  first or use `Map.get/2`.

  Every `message` starts with `"widget at path "`, says what is wrong and
  what to do, and ends with `", got: "` and the offending value. Messages are
  for people; code should match on `path`, `field`, `reason` and
  `attribute`.

  ## Accessibility

  This module renders nothing. It carries template data into the tree
  without loss, so that the accessibility declarations of
  `LiveViewNative.UI.WidgetDef` resolve: names from props and from text
  children, state from boolean props, and reading order from the child order,
  which equals the template order.
  """

  alias LiveViewNative.Template.Parser
  alias LiveViewNative.UI.{Widget, WidgetDef}

  @options [:widgets]
  @unsettable_types [:atom, :map, :list]
  @no_range [start: [line: 1, column: 1], end: [line: 1, column: 1]]
  @markup_preview 80
  @end_marker_tag "LvnTemplateEndMarker7f3a9c"
  @end_marker "<#{@end_marker_tag}/>"
  @end_marker_node {@end_marker_tag, [], []}

  @typedoc "The machine-readable cause of an error made by this module."
  @type reason ::
          :parse_error
          | :invalid_root
          | :unknown_widget_type
          | :unknown_attribute
          | :invalid_attribute_value
          | :duplicate_attribute

  @typedoc """
  An error made by this module. `message` is for people; code should match
  on `path`, `field`, `reason` and `attribute`. `range` is the parser's
  position for `:parse_error` and `nil` otherwise.
  """
  @type error :: %{
          path: Widget.path(),
          field: :type | :props,
          reason: reason(),
          message: String.t(),
          attribute: String.t() | nil,
          range: keyword() | nil
        }

  @doc """
  Converts a rendered `~LVN` template, or markup that is already rendered,
  into a validated widget tree.

  `template` is a `%Phoenix.LiveView.Rendered{}` (the value of a `~LVN`
  sigil) or a markup binary.

  ## Options

    * `:widgets` (required) - a list of modules that
      `use LiveViewNative.UI.WidgetDef`. It is the only source of known
      widget types and prop names.

  Returns `{:ok, tree}` with defaults filled in, or `{:error, errors}` with
  every problem found. Bad markup, unknown tags and bad attributes never
  raise. Errors from `LiveViewNative.UI.WidgetDef.validate_tree/2` are
  returned in their own shape; see "Errors" in the module documentation.

  Raises `ArgumentError` for programmer errors only: `opts` is not a keyword
  list, `:widgets` is missing or not a list, an item of `:widgets` is not a
  widget definition module, two items declare the same type, an unknown
  option is given, or `template` is neither a `%Phoenix.LiveView.Rendered{}`
  nor a binary. Exceptions raised while rendering a
  `%Phoenix.LiveView.Rendered{}` are not caught.

  ## Examples

      iex> {:error, [e]} = LiveViewNative.UI.Template.to_widget("<Text>Hi</Text>", widgets: [])
      iex> {e.path, e.field, e.reason}
      {[], :type, :unknown_widget_type}

      iex> {:ok, w} =
      ...>   LiveViewNative.UI.Template.to_widget(
      ...>     ~s(<Button id="save" label="Save" disabled />),
      ...>     widgets: [LiveViewNative.UI.TestWidgets.Button]
      ...>   )
      iex> {w.type, w.id, w.props.label, w.props.disabled, w.props.variant}
      {"Button", "save", "Save", true, :filled}

  """
  @spec to_widget(Phoenix.LiveView.Rendered.t() | String.t(), keyword()) ::
          {:ok, Widget.t()} | {:error, [error() | Widget.error() | WidgetDef.error(), ...]}
  def to_widget(template, opts) do
    {widgets, index} = check_opts!(opts)
    markup = to_markup!(template)

    with {:ok, nodes} <- parse(markup),
         {:ok, root} <- root(nodes, markup) do
      case walk(root, [], index, []) do
        {tree, []} -> WidgetDef.validate_tree(tree, widgets)
        {_tree, acc} -> {:error, Enum.reverse(acc)}
      end
    end
  end

  ## Options and input

  defp check_opts!(opts) do
    unless is_list(opts) and Keyword.keyword?(opts) do
      raise ArgumentError,
            "#{inspect(__MODULE__)}.to_widget/2 expects options as a keyword list " <>
              "such as [widgets: [MyApp.Widgets.Text]], got: #{inspect(opts)}"
    end

    case Keyword.keys(opts) -- @options do
      [] ->
        :ok

      unknown ->
        raise ArgumentError,
              "#{inspect(__MODULE__)}.to_widget/2: unknown option(s) #{inspect(unknown)}, " <>
                "allowed options are #{inspect(@options)}"
    end

    widgets =
      case Keyword.fetch(opts, :widgets) do
        {:ok, widgets} when is_list(widgets) ->
          if proper_list?(widgets) do
            widgets
          else
            raise_widgets!(widgets)
          end

        {:ok, widgets} ->
          raise_widgets!(widgets)

        :error ->
          raise ArgumentError,
                "#{inspect(__MODULE__)}.to_widget/2 requires the :widgets option, a list " <>
                  "of modules that use LiveViewNative.UI.WidgetDef, for example: " <>
                  "to_widget(template, widgets: [MyApp.Widgets.Text])"
      end

    {widgets, index_widgets!(widgets)}
  end

  defp raise_widgets!(widgets) do
    raise ArgumentError,
          "#{inspect(__MODULE__)}.to_widget/2 expects :widgets to be a list of modules " <>
            "that use LiveViewNative.UI.WidgetDef, got: #{inspect(widgets)}"
  end

  # Mirrors the private `defs` checks of `WidgetDef.validate_tree/2`, so a
  # bad list raises even when conversion stops before `validate_tree/2`.
  defp index_widgets!(widgets) do
    Enum.reduce(widgets, %{}, fn module, index ->
      unless is_atom(module) and Code.ensure_loaded?(module) and
               function_exported?(module, :__widget_def__, 0) do
        raise ArgumentError,
              "#{inspect(__MODULE__)}.to_widget/2: #{inspect(module)} in :widgets is not a " <>
                "widget definition, add `use LiveViewNative.UI.WidgetDef, type: ...` to it"
      end

      definition = module.__widget_def__()

      case Map.fetch(index, definition.type) do
        {:ok, {other, _definition, _lookup}} ->
          raise ArgumentError,
                "#{inspect(__MODULE__)}.to_widget/2: #{inspect(other)} and " <>
                  "#{inspect(module)} both define type #{inspect(definition.type)}, " <>
                  "pass only one of them in :widgets"

        :error ->
          # `WidgetDef` rejects an event named like a prop, so the two
          # sets of names never clash.
          props = Map.new(definition.props, &{Atom.to_string(&1.name), {:prop, &1}})

          lookup =
            definition
            |> Map.get(:events, %{})
            |> Map.values()
            |> Map.new(&{Atom.to_string(&1.name), {:event, &1}})
            |> Map.merge(props)

          Map.put(index, definition.type, {module, definition, lookup})
      end
    end)
  end

  defp to_markup!(%Phoenix.LiveView.Rendered{} = rendered) do
    rendered |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()
  end

  defp to_markup!(markup) when is_binary(markup), do: markup

  defp to_markup!(other) do
    raise ArgumentError,
          "#{inspect(__MODULE__)}.to_widget/2 expects a %Phoenix.LiveView.Rendered{} " <>
            "from ~LVN or a markup binary, got: #{inspect(other)}"
  end

  ## Parsing and root

  defp parse(markup) do
    if String.valid?(markup) do
      do_parse(markup)
    else
      {:error,
       [
         parse_error(
           "markup is not valid UTF-8; render the template with ~LVN or pass a UTF-8 binary",
           @no_range,
           markup
         )
       ]}
    end
  end

  # The parser has a few inputs without a matching clause (for example an
  # unterminated `<!doctype`). Those crashes become a `:parse_error`, so bad
  # template content never raises.
  #
  # At the top level the parser stops at a stray `</...>` or `/>` and returns
  # `{:ok, nodes}` for what it read so far, silently dropping the rest (for
  # example `<Column></Column></Row><Text>lost</Text>`). To detect this
  # without changing the parser, an end marker element is appended to the
  # markup. If the parser read the whole document, the marker is its last
  # node and is removed; otherwise the markup is rejected. The marker comes
  # after the markup, so parser ranges inside the markup are unchanged.
  defp do_parse(markup) do
    case Parser.parse_document(markup <> @end_marker, strip_comments: true) do
      {:ok, nodes} ->
        case Enum.split(nodes, -1) do
          {nodes, [@end_marker_node]} ->
            {:ok, nodes}

          _incomplete ->
            {:error,
             [
               parse_error(
                 "markup could not be parsed to the end: it has a closing tag or `/>` " <>
                   "that matches no open element, or it ends inside a tag or doctype, " <>
                   "and the content after that point would be lost; check that every " <>
                   "tag is opened and closed once",
                 @no_range,
                 markup
               )
             ]}
        end

      {:error, message, range} ->
        {:error,
         [
           parse_error(
             "markup could not be parsed: #{message}#{describe_range(range)}",
             range,
             markup
           )
         ]}
    end
  rescue
    exception in [FunctionClauseError, CaseClauseError, MatchError] ->
      {:error,
       [
         parse_error(
           "markup could not be parsed (#{inspect(exception.__struct__)} in the parser); " <>
             "check that every tag, attribute and doctype is complete",
           @no_range,
           markup
         )
       ]}
  end

  defp describe_range(range) do
    with true <- Keyword.keyword?(range),
         start when is_list(start) <- Keyword.get(range, :start),
         line when is_integer(line) <- Keyword.get(start, :line),
         column when is_integer(column) <- Keyword.get(start, :column) do
      " at line #{line}, column #{column}"
    else
      _ -> ""
    end
  end

  defp root(nodes, markup) do
    nodes = Enum.reject(nodes, &comment?/1)
    elements = Enum.filter(nodes, &element?/1)
    texts = Enum.filter(nodes, &is_binary/1)

    case {elements, texts} do
      {[element], []} when length(nodes) == 1 ->
        {:ok, element}

      _ ->
        {:error,
         [
           error(
             [],
             :type,
             :invalid_root,
             nil,
             nil,
             "a template must have exactly one root element and no text around it, found " <>
               "#{length(elements)} elements and #{length(texts)} text nodes; wrap the " <>
               "content in one container such as a Column",
             preview(markup)
           )
         ]}
    end
  end

  defp element?({tag, attrs, children})
       when is_binary(tag) and is_list(attrs) and is_list(children),
       do: true

  defp element?(_node), do: false

  defp comment?({:comment, _text}), do: true
  defp comment?(_node), do: false

  ## Walk

  # Returns {widget, acc}. Errors are prepended to `acc`; `to_widget/2`
  # reverses once at the end, as in `Widget.validate/1`.
  defp walk({type, attrs, children}, path, index, acc) do
    {id, props, events, acc} =
      case Map.fetch(index, type) do
        {:ok, entry} ->
          convert_attrs(attrs, entry, path, acc)

        :error ->
          id =
            case List.keyfind(attrs, "id", 0) do
              {"id", id} -> id
              nil -> nil
            end

          {id, %{}, %{}, [unknown_widget_type_error(type, index, path) | acc]}
      end

    {children, acc} =
      children
      |> Enum.reject(&comment?/1)
      |> Enum.with_index()
      |> Enum.map_reduce(acc, fn
        {text, _i}, acc when is_binary(text) -> {text, acc}
        {node, i}, acc -> walk(node, path ++ [i], index, acc)
      end)

    {%Widget{type: type, id: id, props: props, children: children, events: events}, acc}
  end

  defp convert_attrs(attrs, {_module, definition, lookup}, path, acc) do
    # `seen` holds the prop names, event names and `:id` already set. Prop
    # and event names never clash, so one map serves both.
    {id, props, events, _seen, acc} =
      Enum.reduce(attrs, {nil, %{}, %{}, %{}, acc}, fn
        {"id", value}, {id, props, events, seen, acc} ->
          if is_map_key(seen, :id) do
            error = duplicate_attribute_error("id", nil, definition, path)
            {id, props, events, seen, [error | acc]}
          else
            {value, props, events, Map.put(seen, :id, true), acc}
          end

        {name, value}, {id, props, events, seen, acc} ->
          case resolve(lookup, name) do
            {:ok, {_kind, spec}} when is_map_key(seen, spec.name) ->
              error = duplicate_attribute_error(name, spec, definition, path)
              {id, props, events, seen, [error | acc]}

            {:ok, {:prop, spec}} ->
              seen = Map.put(seen, spec.name, true)

              case convert_value(spec.type, name, value) do
                {:ok, converted} ->
                  {id, Map.put(props, spec.name, converted), events, seen, acc}

                {:error, text} ->
                  error = invalid_value_error(name, value, spec, definition, path, text)
                  {id, props, events, seen, [error | acc]}
              end

            {:ok, {:event, spec}} ->
              seen = Map.put(seen, spec.name, true)

              if value == "" do
                error = empty_handler_error(name, value, spec, definition, path)
                {id, props, events, seen, [error | acc]}
              else
                {id, props, Map.put(events, spec.name, value), seen, acc}
              end

            :error ->
              error = unknown_attribute_error(name, value, definition, path)
              {id, props, events, seen, [error | acc]}
          end
      end)

    {id, props, events, acc}
  end

  defp resolve(lookup, name) do
    case Map.fetch(lookup, name) do
      {:ok, spec} -> {:ok, spec}
      :error -> Map.fetch(lookup, String.replace(name, "-", "_"))
    end
  end

  ## Value conversion

  # Used by `LiveViewNative.UI.Event.decode/3`, so template attributes and
  # event values share one conversion table. Never raises.
  @doc false
  @spec __convert_value__(WidgetDef.prop_type(), String.t(), term()) :: {:ok, term()} | :error
  def __convert_value__(type, name, value) when is_binary(value) and is_binary(name) do
    case convert_value(type, name, value) do
      {:ok, converted} -> {:ok, converted}
      {:error, _text} -> :error
    end
  rescue
    _exception -> :error
  end

  def __convert_value__(_type, _name, _value), do: :error

  defp convert_value(type, _name, value) when type in [:string, :any], do: {:ok, value}

  defp convert_value(:integer, _name, value) do
    case Integer.parse(value) do
      {integer, ""} -> {:ok, integer}
      _ -> {:error, ~s(must be a whole integer such as "8")}
    end
  end

  defp convert_value(:float, _name, value) do
    case parse_float(value) do
      {:ok, float} -> {:ok, float}
      :error -> {:error, ~s(must be a number such as "1.5" or "2")}
    end
  end

  defp convert_value(:number, _name, value) do
    case Integer.parse(value) do
      {integer, ""} ->
        {:ok, integer}

      _ ->
        case parse_float(value) do
          {:ok, float} -> {:ok, float}
          :error -> {:error, ~s(must be a number such as "8" or "1.5")}
        end
    end
  end

  defp convert_value(:boolean, name, value) do
    cond do
      value in ["true", "", name] ->
        {:ok, true}

      value == "false" ->
        {:ok, false}

      true ->
        {:error, ~s(must be "true", "false", "" or written bare as #{name})}
    end
  end

  defp convert_value({:one_of, values}, _name, value) do
    # Items that are not `String.Chars` (for example tuples) never match.
    stringable = Enum.filter(values, &stringable?/1)

    case Enum.find_value(stringable, &if(to_string(&1) == value, do: {:ok, &1})) do
      {:ok, found} -> {:ok, found}
      nil -> {:error, "must be one of #{inspect(Enum.map(stringable, &to_string/1))}"}
    end
  end

  # Tries each type in order and keeps the first conversion that succeeds.
  # When no item can be set from a template the whole union cannot be.
  defp convert_value({:or, types}, name, value) do
    results = Enum.map(types, &convert_value(&1, name, value))

    case Enum.find(results, &match?({:ok, _}, &1)) do
      {:ok, converted} ->
        {:ok, converted}

      nil ->
        case Enum.reject(results, &(&1 == {:error, :unsettable})) do
          [] -> {:error, :unsettable}
          texts -> {:error, Enum.map_join(texts, ", or ", fn {:error, text} -> text end)}
        end
    end
  end

  defp convert_value(type, _name, _value)
       when type in @unsettable_types or (is_tuple(type) and elem(type, 0) == :list),
       do: {:error, :unsettable}

  # `Float.parse/1` raises `ArgumentError` for values outside the float range,
  # such as "1.0e400" or a 400-digit integer, so those are rejected here.
  defp parse_float(value) do
    case Float.parse(value) do
      {float, ""} -> {:ok, float}
      _ -> :error
    end
  rescue
    ArgumentError -> :error
  end

  defp stringable?(value), do: is_atom(value) or is_binary(value) or is_number(value)

  ## Errors

  defp parse_error(text, range, markup) do
    error([], :type, :parse_error, nil, range, text, preview(markup))
  end

  defp unknown_widget_type_error(type, index, path) do
    known = index |> Map.keys() |> Enum.sort()

    error(
      path,
      :type,
      :unknown_widget_type,
      nil,
      nil,
      "no widget definition for type #{inspect(type)} in :widgets, known types are " <>
        "#{inspect(known)}; add its module to :widgets",
      type
    )
  end

  defp unknown_attribute_error(name, value, definition, path) do
    names = Enum.map(definition.props, & &1.name)
    events = definition |> Map.get(:events, %{}) |> Map.keys() |> Enum.sort()

    error(
      path,
      :props,
      :unknown_attribute,
      name,
      nil,
      "attribute #{inspect(name)} is not a prop of #{inspect(definition.type)} and not " <>
        "one of its events, declared props are #{inspect(names)} and declared events are #{inspect(events)}; " <>
        "remove it, and use the on_* event names the widget declares, not phx-*",
      value
    )
  end

  defp empty_handler_error(name, value, spec, definition, path) do
    error(
      path,
      :props,
      :invalid_attribute_value,
      name,
      nil,
      "attribute #{inspect(name)} must be a non-empty handler name for event " <>
        "#{inspect(spec.name)} of #{inspect(definition.type)}",
      value
    )
  end

  defp duplicate_attribute_error(name, nil, definition, path) do
    error(
      path,
      :props,
      :duplicate_attribute,
      name,
      nil,
      "attribute \"id\" is given more than once on #{inspect(definition.type)}; " <>
        "keep only one of them",
      name
    )
  end

  defp duplicate_attribute_error(name, spec, definition, path) do
    error(
      path,
      :props,
      :duplicate_attribute,
      name,
      nil,
      "attribute #{inspect(name)} sets #{if Map.has_key?(spec, :type), do: "prop", else: "event"} " <>
        "#{inspect(spec.name)} of #{inspect(definition.type)}, which an earlier attribute " <>
        "already set; " <>
        "keep only one of them",
      name
    )
  end

  defp invalid_value_error(name, value, spec, definition, path, :unsettable) do
    error(
      path,
      :props,
      :invalid_attribute_value,
      name,
      nil,
      "attribute #{inspect(name)} sets prop #{inspect(spec.name)} of " <>
        "#{inspect(definition.type)} with type #{inspect(spec.type)}, which cannot be set " <>
        "from a template attribute; build this widget with LiveViewNative.UI.Widget.new/3",
      value
    )
  end

  defp invalid_value_error(name, value, spec, definition, path, text) do
    error(
      path,
      :props,
      :invalid_attribute_value,
      name,
      nil,
      "attribute #{inspect(name)} #{text} for prop #{inspect(spec.name)} of " <>
        inspect(definition.type),
      value
    )
  end

  defp error(path, field, reason, attribute, range, text, value) do
    %{
      path: path,
      field: field,
      reason: reason,
      message: "widget at path #{inspect(path)}: #{text}, got: #{inspect(value)}",
      attribute: attribute,
      range: range
    }
  end

  defp preview(markup), do: String.slice(markup, 0, @markup_preview)

  defp proper_list?([]), do: true
  defp proper_list?([_ | rest]), do: proper_list?(rest)
  defp proper_list?(_other), do: false
end
