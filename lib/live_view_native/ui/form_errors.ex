defmodule LiveViewNative.UI.FormErrors do
  @moduledoc """
  Reads the changeset of a `LiveViewNative.UI.Widgets.Form` and links its
  errors to the input widgets inside the form.

  Every function here is pure and has no platform terms, like
  `LiveViewNative.UI.Adaptive.resolve/2`. `LiveViewNative.UI.HTMLRenderer`,
  `LiveViewNative.UI.TestRenderer` and `LiveViewNative.UI.App` call
  `resolve/1` on the tree, so every renderer, the event decoder and
  `LiveViewNative.UI.Test.assert_widget/2` see the same `:error` props. A
  future native renderer reuses `status/1`, `first_invalid/1` and
  `summary/1`. See `docs/adr/R-028.md`.

  ## The changeset shape

  A changeset is any map or struct, `%Ecto.Changeset{}` included. Only
  `:valid?`, `:errors` and `:action` are read:

    * `:valid?` - `true` or `false`. When absent or `nil`, the changeset is
      valid when `:errors` is empty.
    * `:errors` - a list of `{field, {message, opts}}` or
      `{field, message}`, where `field` is an atom or a string, `message` a
      string and `opts` a keyword list. When absent, there are no errors.
    * `:action` - any term. Errors are shown when it is not `nil`.

  Every `%{key}` in a message whose `key` is an `opts` key is replaced by
  that value, as `Ecto.Changeset.traverse_errors/2` is usually used.
  Unknown placeholders are left as written. No atom is created from message
  text.

  ## Matching inputs

  The input widgets are `TextField`, `Checkbox`, `Switch`, `Radio`,
  `Slider`, `Dropdown` and `DatePicker`. An input's key is its `:field`
  prop, else its `:group` for a `Radio`, else its `id`.
  """

  alias LiveViewNative.UI.Widget

  @input_types ~w(TextField Checkbox Switch Radio Slider Dropdown DatePicker)

  @typedoc "The changeset of a form, as read by `status/1`."
  @type status :: %{
          valid?: boolean(),
          shown?: boolean(),
          errors: [{String.t(), [String.t()]}]
        }

  @typedoc "One entry of the error summary of a form."
  @type summary_item :: %{
          message: String.t(),
          field: String.t(),
          target_id: String.t() | nil,
          label: String.t() | nil
        }

  @doc """
  Returns the widget types whose errors a `Form` links.

      iex> "TextField" in LiveViewNative.UI.FormErrors.input_types()
      true
  """
  @spec input_types() :: [String.t()]
  def input_types, do: @input_types

  @doc """
  Reads a changeset.

  Returns `{:ok, status}` where `errors` groups the interpolated messages
  by field, in the order the fields first appear, or `:error` when the
  value does not have the changeset shape.

      iex> LiveViewNative.UI.FormErrors.status(%{
      ...>   valid?: false,
      ...>   action: :validate,
      ...>   errors: [email: {"should be at least %{count} character(s)", [count: 3]}]
      ...> })
      {:ok, %{valid?: false, shown?: true, errors: [{"email", ["should be at least 3 character(s)"]}]}}

      iex> LiveViewNative.UI.FormErrors.status(%{valid?: "no"})
      :error
  """
  @spec status(term()) :: {:ok, status()} | :error
  def status(changeset) do
    with {:ok, flat, valid?, shown?} <- read(changeset) do
      {:ok, %{valid?: valid?, shown?: shown?, errors: group(flat)}}
    end
  end

  @doc """
  Copies the errors of every `Form` into the inputs inside it.

  For each `Form` whose changeset has the right shape and whose errors are
  shown, every input inside it whose key has errors gets `:error` set to
  its messages joined with `"; "`, in changeset order. That replaces an
  `:error` the app set. Inputs without a changeset error keep theirs. A
  `Form` whose errors are hidden, or whose changeset has the wrong shape,
  leaves its inputs untouched. The result does not change when `resolve/1`
  is applied again.
  """
  @spec resolve(Widget.t()) :: Widget.t()
  def resolve(%Widget{type: "Form"} = form) do
    form =
      case status(Map.get(form.props, :changeset, %{})) do
        {:ok, %{shown?: true, errors: errors}} when errors != [] ->
          by_field =
            Map.new(errors, fn {field, messages} -> {field, Enum.join(messages, "; ")} end)

          %{form | children: Enum.map(form.children, &apply_errors(&1, by_field))}

        _ ->
          form
      end

    %{form | children: Enum.map(form.children, &resolve_child/1)}
  end

  def resolve(%Widget{} = widget) do
    %{widget | children: Enum.map(widget.children, &resolve_child/1)}
  end

  defp resolve_child(%Widget{} = child), do: resolve(child)
  defp resolve_child(child), do: child

  defp apply_errors(%Widget{type: "Form"} = nested, _by_field), do: nested

  defp apply_errors(%Widget{type: type} = input, by_field) when type in @input_types do
    case Map.fetch(by_field, key(input)) do
      {:ok, message} -> %{input | props: Map.put(input.props, :error, message)}
      :error -> input
    end
  end

  defp apply_errors(%Widget{} = widget, by_field) do
    %{widget | children: Enum.map(widget.children, &apply_errors(&1, by_field))}
  end

  defp apply_errors(child, _by_field), do: child

  @doc """
  Returns the id of the input to focus after a blocked submit of `form`.

  That is the first input inside the form, in tree order, that has an id,
  has a changeset error and is not disabled. Returns `nil` when the form is
  valid, its changeset has the wrong shape, or no such input exists.
  Whether errors are shown does not matter.
  """
  @spec first_invalid(Widget.t()) :: String.t() | nil
  def first_invalid(%Widget{type: "Form"} = form) do
    case status(Map.get(form.props, :changeset, %{})) do
      {:ok, %{valid?: false, errors: errors}} ->
        fields = MapSet.new(errors, &elem(&1, 0))

        form
        |> inputs()
        |> Enum.find_value(fn input ->
          if input.id != nil and Map.get(input.props, :disabled) != true and
               MapSet.member?(fields, key(input)),
             do: input.id
        end)

      _ ->
        nil
    end
  end

  def first_invalid(%Widget{}), do: nil

  @doc """
  Returns the error summary of `form`, one item per message in changeset
  order, or `[]` while its errors are hidden.

  An item whose field matches an input has that input's id as `target_id`
  (the first radio for a `Radio` group) and its `:label` as `label`. A
  `Radio` gives no label, because a radio's label names one option, not the
  group. An item whose field matches no input has `target_id: nil` and
  `label: nil`.
  """
  @spec summary(Widget.t()) :: [summary_item()]
  def summary(%Widget{type: "Form"} = form) do
    case read(Map.get(form.props, :changeset, %{})) do
      {:ok, flat, _valid?, true} ->
        inputs = inputs(form)

        Enum.map(flat, fn {field, message} ->
          case Enum.find(inputs, &(key(&1) == field)) do
            nil ->
              %{message: message, field: field, target_id: nil, label: nil}

            %Widget{type: "Radio", id: id} ->
              %{message: message, field: field, target_id: id, label: nil}

            %Widget{id: id, props: props} ->
              %{message: message, field: field, target_id: id, label: present(props[:label])}
          end
        end)

      _ ->
        []
    end
  end

  def summary(%Widget{}), do: []

  @doc """
  Returns the key an input is matched by: its `:field` prop, else its
  `:group` for a `Radio`, else its `id`. Blank strings count as absent.

      iex> alias LiveViewNative.UI.{FormErrors, Widget}
      iex> FormErrors.key(Widget.new("TextField", id: "email", label: "Email"))
      "email"
      iex> FormErrors.key(Widget.new("Radio", id: "s", group: "size", label: "S", value: "s"))
      "size"
  """
  @spec key(Widget.t()) :: String.t() | nil
  def key(%Widget{type: type, id: id, props: props}) do
    present(props[:field]) ||
      if(type == "Radio", do: present(props[:group])) ||
      present(id)
  end

  @doc """
  Returns the input widgets inside `form`, in tree order, without looking
  into a nested `Form`.
  """
  @spec inputs(Widget.t()) :: [Widget.t()]
  def inputs(%Widget{children: children}) do
    children |> Enum.flat_map(&collect_inputs/1)
  end

  defp collect_inputs(%Widget{type: "Form"}), do: []

  defp collect_inputs(%Widget{type: type} = input) when type in @input_types,
    do: [input | Enum.flat_map(input.children, &collect_inputs/1)]

  defp collect_inputs(%Widget{children: children}),
    do: Enum.flat_map(children, &collect_inputs/1)

  defp collect_inputs(_child), do: []

  defp present(value) when is_binary(value) do
    if String.trim(value) == "", do: nil, else: value
  end

  defp present(_value), do: nil

  # Reads the three keys. Returns the flat `{field, message}` list in
  # changeset order, `valid?` and `shown?`.
  defp read(changeset) when is_map(changeset) do
    errors =
      case Map.get(changeset, :errors) do
        nil -> []
        errors -> errors
      end

    valid? = Map.get(changeset, :valid?)

    with true <- is_nil(valid?) or is_boolean(valid?),
         {:ok, flat} <- read_errors(errors) do
      valid? = if is_nil(valid?), do: flat == [], else: valid?
      {:ok, flat, valid?, Map.get(changeset, :action) != nil}
    else
      _ -> :error
    end
  end

  defp read(_changeset), do: :error

  defp read_errors(errors) when is_list(errors) do
    Enum.reduce_while(errors, {:ok, []}, fn entry, {:ok, acc} ->
      case read_error(entry) do
        {:ok, item} -> {:cont, {:ok, [item | acc]}}
        :error -> {:halt, :error}
      end
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      :error -> :error
    end
  end

  defp read_errors(_errors), do: :error

  defp read_error({field, {message, opts}}) when is_binary(message) and is_list(opts) do
    with {:ok, field} <- field_name(field), true <- Keyword.keyword?(opts) do
      {:ok, {field, interpolate(message, opts)}}
    else
      _ -> :error
    end
  end

  defp read_error({field, message}) when is_binary(message) do
    with {:ok, field} <- field_name(field), do: {:ok, {field, message}}
  end

  defp read_error(_entry), do: :error

  defp field_name(field) when is_binary(field), do: {:ok, field}

  defp field_name(field) when is_atom(field) and not is_nil(field),
    do: {:ok, Atom.to_string(field)}

  defp field_name(_field), do: :error

  defp interpolate(message, opts) do
    Enum.reduce(opts, message, fn {key, value}, acc ->
      String.replace(acc, "%{#{key}}", to_text(value))
    end)
  end

  defp to_text(value) when is_binary(value), do: value
  defp to_text(value) when is_number(value) or is_atom(value), do: to_string(value)
  defp to_text(value), do: inspect(value)

  defp group(flat) do
    {order, by_field} =
      Enum.reduce(flat, {[], %{}}, fn {field, message}, {order, by_field} ->
        if Map.has_key?(by_field, field),
          do: {order, Map.update!(by_field, field, &[message | &1])},
          else: {[field | order], Map.put(by_field, field, [message])}
      end)

    order
    |> Enum.reverse()
    |> Enum.map(&{&1, Enum.reverse(Map.fetch!(by_field, &1))})
  end
end
