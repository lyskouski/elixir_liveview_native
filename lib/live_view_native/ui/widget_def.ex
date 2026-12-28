defmodule LiveViewNative.UI.WidgetDef do
  @moduledoc """
  Declares which props a widget kind accepts, and validates them.

  `LiveViewNative.UI.Widget` is one generic tree node whose `validate/1`
  checks only structure (see `docs/adr/R-002.md`). A module that uses
  `LiveViewNative.UI.WidgetDef` says, for one widget `type`, which props it
  accepts, their types and defaults, and which are required (see
  `docs/adr/R-003.md`).

      defmodule MyApp.Widgets.Button do
        use LiveViewNative.UI.WidgetDef, type: "Button"

        prop :label, :string, required: true
        prop :disabled, :boolean, default: false
        prop :variant, {:one_of, [:filled, :outlined, :text]}, default: :filled
        prop :width, :number
      end

  ## Declaring

  `use LiveViewNative.UI.WidgetDef, type: type` takes one option, `:type`, a
  non-empty string. It is the `Widget.type` this definition validates and
  matches the tag name returned by `LiveViewNative.Template.Parser`.

  `prop name, type, opts \\\\ []` declares one prop. `name` is an atom other
  than the reserved `:id`, `:events` and `:children`. Options:

    * `:required` - a boolean, default `false`.
    * `:default` - any term that matches `type`. Cannot be combined with
      `required: true`.
    * `:doc` - a string describing the prop.

  ## Types

  | Type | Accepts |
  |---|---|
  | `:any` | any term |
  | `:string` | any binary, including `""` |
  | `:integer` | an integer |
  | `:float` | a float (integers are rejected) |
  | `:number` | an integer or a float |
  | `:boolean` | `true` or `false` |
  | `:atom` | any atom, including `true`, `false` and `nil` |
  | `:map` | any map, structs included |
  | `:list` | a proper list |
  | `{:list, type}` | a proper list whose every element matches `type` |
  | `{:one_of, values}` | a value `===` to one item of the non-empty list `values` |

  Values are never converted: the string `"3"` is not an `:integer`.

  A mistake in a declaration (missing or empty `:type`, a reserved or
  duplicate prop name, an unknown type or option, `required: true` together
  with `:default`, or a default that does not match the type) raises
  `ArgumentError` while the module compiles. The message names the module
  and the prop.

  ## Generated functions

  The module that calls `use` gets:

    * `__widget_def__/0` - returns `t:definition/0`: the type and the
      `t:prop_spec/0` maps in declaration order. Both maps are open: roadmap
      item R-059 adds accessibility keys to them, so do not match on the full
      key set.
    * `validate_props(props)` - checks a map of props with atom keys. Returns
      `{:ok, props_with_defaults}` or `{:error, errors}`. Never raises.
    * `validate(widget)` - checks one `%Widget{}` node (not its children):
      its `type` must equal the declared type, and its props go through
      `validate_props/1`. Returns `{:ok, widget_with_defaults}` or
      `{:error, errors}`. Never raises.

  Use `validate_tree/2` to check a whole tree, both its structure and the
  props of every node.

  ## Rules

  A prop whose value is `nil` counts as absent: its default is used if it has
  one, a required prop is reported as missing, and an optional prop without a
  default is left out of the result. Defaults are filled in only by
  validation, never by `LiveViewNative.UI.Widget.new/3`.

  ## Errors

  Errors have the shape of `t:LiveViewNative.UI.Widget.error/0` plus a
  `:prop` key: `%{path: path, field: field, reason: reason, prop: prop,
  message: message}`. The `message` is for people and says what to do next;
  code should match on `path`, `field`, `reason` and `prop`.

  | reason | when | `field` |
  |---|---|---|
  | `:unknown_prop` | a key in props is not declared | `:props` |
  | `:invalid_prop_value` | a value does not match the declared type | `:props` |
  | `:missing_required_prop` | a required prop is absent or `nil` | `:props` |
  | `:invalid_props` | props is not a map, or is a struct | `:props` |
  | `:type_mismatch` | `validate/1` gets a node of another type | `:type` |
  | `:not_a_widget` | `validate/1` gets a value that is not a `%Widget{}` | `:type` |
  | `:unknown_widget_type` | `validate_tree/2` finds a type no definition covers | `:type` |

  Errors for one node come in this order: unknown props in sorted key order,
  then invalid values in declaration order, then missing required props in
  declaration order.

  Accessibility metadata (role, name, value and state) is not declared here
  yet. Roadmap item R-059 extends this module with it.
  """

  alias LiveViewNative.UI.Widget

  @simple_types [:any, :string, :integer, :float, :number, :boolean, :atom, :map, :list]
  @reserved_prop_names [:id, :events, :children]
  @prop_options [:required, :default, :doc]
  @use_options [:type]

  @typedoc "The type of a prop. See the module documentation for what each accepts."
  @type prop_type ::
          :any
          | :string
          | :integer
          | :float
          | :number
          | :boolean
          | :atom
          | :map
          | :list
          | {:list, prop_type()}
          | {:one_of, [term(), ...]}

  @typedoc """
  One declared prop. `default` is `nil` when `has_default` is `false`.
  More keys may be added by later roadmap items.
  """
  @type prop_spec :: %{
          required(:name) => atom(),
          required(:type) => prop_type(),
          required(:required) => boolean(),
          required(:default) => term(),
          required(:has_default) => boolean(),
          required(:doc) => String.t() | nil,
          optional(atom()) => term()
        }

  @typedoc """
  The declaration of one widget kind, returned by `__widget_def__/0`.
  More keys may be added by later roadmap items.
  """
  @type definition :: %{
          required(:type) => String.t(),
          required(:props) => [prop_spec()],
          optional(atom()) => term()
        }

  @typedoc "The machine-readable cause of a prop or type error."
  @type reason ::
          :unknown_prop
          | :invalid_prop_value
          | :missing_required_prop
          | :type_mismatch
          | :unknown_widget_type
          | :invalid_props
          | :not_a_widget

  @typedoc """
  A validation error. `message` is for people; code should match on
  `path`, `field`, `reason` and `prop`.
  """
  @type error :: %{
          path: Widget.path(),
          field: :props | :type,
          reason: reason(),
          prop: atom() | nil,
          message: String.t()
        }

  @doc """
  Makes the calling module a widget definition for one widget type.

  The only option is `:type`, a non-empty string. Imports `prop/2` and
  `prop/3` and generates `__widget_def__/0`, `validate_props/1` and
  `validate/1` when the module finishes compiling. Raises `ArgumentError`
  while the module compiles if `:type` is missing or invalid, or if another
  option is given.
  """
  @spec __using__(keyword()) :: Macro.t()
  defmacro __using__(opts) do
    quote do
      LiveViewNative.UI.WidgetDef.__init__(__MODULE__, unquote(opts))
      import LiveViewNative.UI.WidgetDef, only: [prop: 2, prop: 3]
      @before_compile LiveViewNative.UI.WidgetDef
    end
  end

  @doc """
  Declares a prop named `name` of type `type`.

  Options are `:required` (boolean, default `false`), `:default` (a term
  that matches `type`) and `:doc` (a string). Raises `ArgumentError` while
  the module compiles if the name is not an atom, is reserved (`:id`,
  `:events`, `:children`) or already declared, if the type or an option is
  unknown, if `required: true` and `:default` are both given, or if the
  default does not match the type.
  """
  @spec prop(atom(), prop_type()) :: Macro.t()
  @spec prop(atom(), prop_type(), keyword()) :: Macro.t()
  defmacro prop(name, type, opts \\ []) do
    quote do
      LiveViewNative.UI.WidgetDef.__prop__(
        __MODULE__,
        unquote(name),
        unquote(type),
        unquote(opts)
      )
    end
  end

  @doc false
  @spec __init__(module(), term()) :: :ok
  def __init__(module, opts) do
    unless is_list(opts) and Keyword.keyword?(opts) do
      compile_error!(module, "expected use options to be a keyword list, got: #{inspect(opts)}")
    end

    case Keyword.keys(opts) -- @use_options do
      [] ->
        :ok

      unknown ->
        compile_error!(
          module,
          "unknown use option(s) #{inspect(unknown)}, allowed options are #{inspect(@use_options)}"
        )
    end

    case Keyword.fetch(opts, :type) do
      {:ok, type} when is_binary(type) and type != "" ->
        Module.register_attribute(module, :__widget_def_props__, accumulate: true)
        Module.put_attribute(module, :__widget_def_type__, type)
        :ok

      {:ok, type} ->
        compile_error!(module, ":type must be a non-empty string, got: #{inspect(type)}")

      :error ->
        compile_error!(
          module,
          ~s(the :type option is required, for example: use LiveViewNative.UI.WidgetDef, type: "Button")
        )
    end
  end

  @doc false
  @spec __prop__(module(), term(), term(), term()) :: :ok
  def __prop__(module, name, type, opts) do
    unless is_atom(name) do
      compile_error!(module, "prop name must be an atom, got: #{inspect(name)}")
    end

    if name in @reserved_prop_names do
      prop_error!(
        module,
        name,
        "the name is reserved, prop names must not be one of #{inspect(@reserved_prop_names)}"
      )
    end

    declared = Module.get_attribute(module, :__widget_def_props__) || []

    if Enum.any?(declared, &(&1.name == name)) do
      prop_error!(module, name, "declared more than once, remove the extra declaration")
    end

    unless valid_type?(type) do
      prop_error!(
        module,
        name,
        "unknown type #{inspect(type)}, supported types are " <>
          "#{inspect(@simple_types)}, {:list, type} and {:one_of, values} " <>
          "with a non-empty list of values"
      )
    end

    unless escapable?(type) do
      prop_error!(module, name, "type #{inspect(type)} contains a value that cannot be compiled")
    end

    unless is_list(opts) and Keyword.keyword?(opts) do
      prop_error!(module, name, "expected options to be a keyword list, got: #{inspect(opts)}")
    end

    case Keyword.keys(opts) -- @prop_options do
      [] ->
        :ok

      [unknown | _] ->
        prop_error!(
          module,
          name,
          "unknown option #{inspect(unknown)}, allowed options are #{inspect(@prop_options)}"
        )
    end

    required = Keyword.get(opts, :required, false)
    doc = Keyword.get(opts, :doc)
    has_default = Keyword.has_key?(opts, :default)
    default = Keyword.get(opts, :default)

    unless is_boolean(required) do
      prop_error!(module, name, ":required must be a boolean, got: #{inspect(required)}")
    end

    unless is_nil(doc) or is_binary(doc) do
      prop_error!(module, name, ":doc must be a string, got: #{inspect(doc)}")
    end

    if required and has_default do
      prop_error!(
        module,
        name,
        "required: true cannot be combined with :default, remove one of them"
      )
    end

    if has_default and not matches?(default, type) do
      prop_error!(
        module,
        name,
        ":default must #{describe_type(type)}, got: #{inspect(default)}"
      )
    end

    if has_default and not escapable?(default) do
      prop_error!(
        module,
        name,
        ":default #{inspect(default)} cannot be compiled into the module, " <>
          "use a value without functions, PIDs, ports or references"
      )
    end

    Module.put_attribute(module, :__widget_def_props__, %{
      name: name,
      type: type,
      required: required,
      default: default,
      has_default: has_default,
      doc: doc
    })

    :ok
  end

  @doc false
  @spec __before_compile__(Macro.Env.t()) :: Macro.t()
  defmacro __before_compile__(env) do
    module = env.module
    type = Module.get_attribute(module, :__widget_def_type__)

    props =
      module
      |> Module.get_attribute(:__widget_def_props__)
      |> List.wrap()
      |> Enum.reverse()

    definition = %{type: type, props: props}

    quote do
      @doc """
      Returns the declaration of the `#{unquote(type)}` widget: its type and
      its props in declaration order. See `LiveViewNative.UI.WidgetDef`.
      """
      @spec __widget_def__() :: LiveViewNative.UI.WidgetDef.definition()
      def __widget_def__, do: unquote(Macro.escape(definition))

      @doc """
      Checks a map of props for the `#{unquote(type)}` widget.

      Returns `{:ok, props}` with defaults filled in, or `{:error, errors}`
      with every problem. Never raises. See `LiveViewNative.UI.WidgetDef`.
      """
      @spec validate_props(term()) ::
              {:ok, map()} | {:error, [LiveViewNative.UI.WidgetDef.error(), ...]}
      def validate_props(props) do
        LiveViewNative.UI.WidgetDef.__validate_props__(__widget_def__(), props, [])
      end

      @doc """
      Checks one `%LiveViewNative.UI.Widget{}` node of type
      `#{inspect(unquote(type))}`, not its children.

      Returns `{:ok, widget}` with defaults filled in, or `{:error, errors}`.
      Never raises. Use `LiveViewNative.UI.WidgetDef.validate_tree/2` for a
      whole tree.
      """
      @spec validate(term()) ::
              {:ok, LiveViewNative.UI.Widget.t()}
              | {:error, [LiveViewNative.UI.WidgetDef.error(), ...]}
      def validate(widget) do
        LiveViewNative.UI.WidgetDef.__validate_node__(__widget_def__(), widget, [])
      end
    end
  end

  @doc """
  Checks a whole widget tree: its structure and the props of every node.

  `defs` is a list of modules that use `LiveViewNative.UI.WidgetDef`. First
  runs `LiveViewNative.UI.Widget.validate/1`; if that returns errors, they
  are returned unchanged and nothing else is checked. Otherwise every widget
  node is checked against the definition for its type, and a node whose type
  no definition covers is reported as `:unknown_widget_type`. Text children
  are left unchanged.

  Returns `{:ok, tree}` with defaults filled in on every node, or
  `{:error, errors}` with every error in depth-first pre-order.

  Raises `ArgumentError` if `defs` is not a list of widget definition
  modules, or if two of them declare the same type.

  ## Examples

      iex> alias LiveViewNative.UI.{Widget, WidgetDef}
      iex> {:error, [error]} = WidgetDef.validate_tree(Widget.new("Text"), [])
      iex> {error.path, error.field, error.reason}
      {[], :type, :unknown_widget_type}

  """
  @spec validate_tree(Widget.t() | term(), [module()]) ::
          {:ok, Widget.t()} | {:error, [error() | Widget.error(), ...]}
  def validate_tree(widget, defs) do
    index = index_definitions!(defs)

    case Widget.validate(widget) do
      {:error, _errors} = error ->
        error

      {:ok, widget} ->
        case walk_tree(widget, [], index, []) do
          {tree, []} -> {:ok, tree}
          {_tree, acc} -> {:error, Enum.reverse(acc)}
        end
    end
  end

  @doc false
  @spec __validate_props__(definition(), term(), Widget.path()) ::
          {:ok, map()} | {:error, [error(), ...]}
  def __validate_props__(_definition, props, path) when is_struct(props) do
    {:error,
     [
       error(
         path,
         :props,
         :invalid_props,
         nil,
         "props must be a plain map with atom keys, not a struct, got: #{inspect(props)}"
       )
     ]}
  end

  def __validate_props__(%{props: specs} = definition, props, path) when is_map(props) do
    present =
      props
      |> Map.to_list()
      |> Enum.reject(fn {_key, value} -> is_nil(value) end)
      |> Map.new()

    declared = MapSet.new(specs, & &1.name)

    unknown =
      present
      |> Map.keys()
      |> Enum.reject(&(is_atom(&1) and MapSet.member?(declared, &1)))
      |> Enum.sort()
      |> Enum.map(&unknown_prop_error(definition, &1, path))

    # A `for` filter would drop `false` values, so match explicitly.
    invalid =
      Enum.flat_map(specs, fn spec ->
        case Map.fetch(present, spec.name) do
          {:ok, value} ->
            if matches?(value, spec.type) do
              []
            else
              [
                error(
                  path,
                  :props,
                  :invalid_prop_value,
                  spec.name,
                  "prop #{inspect(spec.name)} must #{describe_type(spec.type)}, " <>
                    "got: #{inspect(value)}"
                )
              ]
            end

          :error ->
            []
        end
      end)

    missing =
      for spec <- specs, spec.required, not Map.has_key?(present, spec.name) do
        error(
          path,
          :props,
          :missing_required_prop,
          spec.name,
          "required prop #{inspect(spec.name)} is missing or nil, " <>
            "give it a value of type #{inspect(spec.type)}"
        )
      end

    case unknown ++ invalid ++ missing do
      [] -> {:ok, fill_defaults(specs, present)}
      errors -> {:error, errors}
    end
  end

  def __validate_props__(_definition, props, path) do
    {:error,
     [error(path, :props, :invalid_props, nil, "props must be a map, got: #{inspect(props)}")]}
  end

  @doc false
  @spec __validate_node__(definition(), term(), Widget.path()) ::
          {:ok, Widget.t()} | {:error, [error(), ...]}
  def __validate_node__(
        definition,
        %Widget{type: type, id: _, props: props, children: _, events: _} = widget,
        path
      ) do
    if type === definition.type do
      case __validate_props__(definition, props, path) do
        {:ok, props} -> {:ok, %Widget{widget | props: props}}
        {:error, _errors} = error -> error
      end
    else
      {:error,
       [
         error(
           path,
           :type,
           :type_mismatch,
           nil,
           "type must be #{inspect(definition.type)} for this definition, got: #{inspect(type)}"
         )
       ]}
    end
  end

  def __validate_node__(_definition, other, path) do
    {:error,
     [
       error(
         path,
         :type,
         :not_a_widget,
         nil,
         "type of value must be a %#{inspect(Widget)}{} struct, got: #{inspect(other)}"
       )
     ]}
  end

  # Tree walk: returns {rebuilt_node, acc}. Errors are prepended to `acc`
  # and reversed once in `validate_tree/2`, as in `Widget.validate/1`.
  defp walk_tree(%Widget{} = widget, path, index, acc) do
    {widget, acc} =
      case Map.fetch(index, widget.type) do
        {:ok, {_module, definition}} ->
          case __validate_props__(definition, widget.props, path) do
            {:ok, props} -> {%Widget{widget | props: props}, acc}
            {:error, errors} -> {widget, Enum.reverse(errors, acc)}
          end

        :error ->
          {widget, [unknown_widget_type_error(widget.type, index, path) | acc]}
      end

    {children, acc} =
      widget.children
      |> Enum.with_index()
      |> Enum.map_reduce(acc, fn
        {%Widget{} = child, i}, acc -> walk_tree(child, path ++ [i], index, acc)
        {text, _i}, acc -> {text, acc}
      end)

    {%Widget{widget | children: children}, acc}
  end

  defp index_definitions!(defs) do
    unless is_list(defs) and proper_list?(defs) do
      raise ArgumentError,
            "#{inspect(__MODULE__)}.validate_tree/2 expects a list of widget definition " <>
              "modules, got: #{inspect(defs)}"
    end

    Enum.reduce(defs, %{}, fn module, index ->
      unless is_atom(module) and Code.ensure_loaded?(module) and
               function_exported?(module, :__widget_def__, 0) do
        raise ArgumentError,
              "#{inspect(__MODULE__)}.validate_tree/2: #{inspect(module)} is not a widget " <>
                "definition, add `use #{inspect(__MODULE__)}, type: ...` to it"
      end

      definition = module.__widget_def__()

      case Map.fetch(index, definition.type) do
        {:ok, {other, _definition}} ->
          raise ArgumentError,
                "#{inspect(__MODULE__)}.validate_tree/2: #{inspect(other)} and " <>
                  "#{inspect(module)} both define type #{inspect(definition.type)}, " <>
                  "pass only one of them"

        :error ->
          Map.put(index, definition.type, {module, definition})
      end
    end)
  end

  defp fill_defaults(specs, present) do
    Enum.reduce(specs, %{}, fn spec, acc ->
      cond do
        Map.has_key?(present, spec.name) -> Map.put(acc, spec.name, present[spec.name])
        spec.has_default -> Map.put(acc, spec.name, spec.default)
        true -> acc
      end
    end)
  end

  defp unknown_prop_error(%{type: type, props: specs}, key, path) do
    names = Enum.map(specs, & &1.name)

    hint =
      case suggest(key, names) do
        nil -> ""
        name -> "; did you mean #{inspect(name)}?"
      end

    error(
      path,
      :props,
      :unknown_prop,
      if(is_atom(key), do: key, else: nil),
      "prop #{inspect(key)} is not declared for #{inspect(type)}, " <>
        "declared props are #{inspect(names)}#{hint}"
    )
  end

  defp unknown_widget_type_error(type, index, path) do
    known = index |> Map.keys() |> Enum.sort()

    error(
      path,
      :type,
      :unknown_widget_type,
      nil,
      "no widget definition for type #{inspect(type)}, known types are #{inspect(known)}"
    )
  end

  # The closest declared name with a Jaro distance of at least 0.8. Ties go
  # to the name declared first.
  defp suggest(key, names) when is_atom(key) or is_binary(key) do
    key = to_string(key)

    {best, _score} =
      Enum.reduce(names, {nil, 0.8}, fn name, {best, score} ->
        distance = String.jaro_distance(key, Atom.to_string(name))

        if (best == nil and distance >= score) or distance > score,
          do: {name, distance},
          else: {best, score}
      end)

    best
  end

  defp suggest(_key, _names), do: nil

  defp valid_type?(type) when type in @simple_types, do: true
  defp valid_type?({:list, type}), do: valid_type?(type)

  defp valid_type?({:one_of, values}) when is_list(values) and values != [],
    do: proper_list?(values)

  defp valid_type?(_type), do: false

  defp matches?(_value, :any), do: true
  defp matches?(value, :string), do: is_binary(value)
  defp matches?(value, :integer), do: is_integer(value)
  defp matches?(value, :float), do: is_float(value)
  defp matches?(value, :number), do: is_number(value)
  defp matches?(value, :boolean), do: is_boolean(value)
  defp matches?(value, :atom), do: is_atom(value)
  defp matches?(value, :map), do: is_map(value)
  defp matches?(value, :list), do: proper_list?(value)

  defp matches?(value, {:list, type}),
    do: proper_list?(value) and Enum.all?(value, &matches?(&1, type))

  defp matches?(value, {:one_of, values}), do: Enum.any?(values, &(&1 === value))

  defp describe_type({:one_of, values}), do: "be one of #{inspect(values)}"
  defp describe_type(type), do: "be of type #{inspect(type)}"

  defp proper_list?([]), do: true
  defp proper_list?([_ | rest]), do: proper_list?(rest)
  defp proper_list?(_other), do: false

  # Whether a term can be embedded in compiled code by `Macro.escape/1`.
  defp escapable?(term)
       when is_number(term) or is_atom(term) or is_bitstring(term),
       do: true

  defp escapable?([]), do: true
  defp escapable?([head | tail]), do: escapable?(head) and escapable?(tail)
  defp escapable?(term) when is_tuple(term), do: term |> Tuple.to_list() |> escapable?()

  defp escapable?(term) when is_map(term),
    do: term |> Map.to_list() |> Enum.all?(fn {k, v} -> escapable?(k) and escapable?(v) end)

  defp escapable?(_term), do: false

  defp compile_error!(module, text) do
    raise ArgumentError, "#{inspect(module)}: #{text}"
  end

  defp prop_error!(module, name, text) do
    compile_error!(module, "prop #{inspect(name)}: #{text}")
  end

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
