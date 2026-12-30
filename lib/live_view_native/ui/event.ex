defmodule LiveViewNative.UI.Event do
  @moduledoc """
  The payload a widget event delivers to `handle_event/3` (see
  `docs/adr/R-009.md`).

  A widget declares the events it can emit with
  `LiveViewNative.UI.WidgetDef.event/2`, and a tree binds one by giving it a
  handler name: `events: [on_press: "inc"]`, or `on_press="inc"` in `~LVN`.
  When the user activates the widget, the LiveView's `handle_event/3` is
  called with that handler name and a `%LiveViewNative.UI.Event{}`, never
  with raw Web params:

      def handle_event("inc", %LiveViewNative.UI.Event{event: :on_press}, socket) do
        {:noreply, update(socket, :count, &(&1 + 1))}
      end

  `use LiveViewNative.UI.App` does the delivery for LiveViews. This module
  holds the struct and `decode/3`, the pure step that turns a client
  message into the struct.

  ## Fields

    * `:event` - the declared event name, for example `:on_press`.
    * `:widget_id` - the `id` of the widget that fired.
    * `:widget_type` - its type, for example `"Button"`.
    * `:value` - the payload value, converted to the type the event declares
      with `:value`, or `nil` for an event without a value.

  ## Wire format

  A widget event reaches the server as a LiveView event whose name is the
  handler string and whose params hold:

  | Key | Value |
  |---|---|
  | `"lvn_widget"` | the widget's `id` |
  | `"lvn_event"` | the declared event name as a string, for example `"on_press"` |
  | `"value"` | the value as a string, only for events that declare `:value`; ignored otherwise |
  | `"lvn_value_name"` | when `"value"` is absent, the name of the param that holds the value as a string. Inputs inside a `LiveViewNative.UI.Widgets.Form` are named by their `id`, because LiveView sends every form field with the input's name (`docs/adr/R-028.md`) |

  `LiveViewNative.UI.HTMLRenderer` writes the first two as
  `phx-value-lvn_widget` and `phx-value-lvn_event`. Any other renderer that
  sends the same params, or calls `decode/3` with them, gets the same
  struct delivered to the same `handle_event/3`.

  ## Rejections

  `decode/3` checks every message against the current tree and returns
  `{:error, reason}` instead of a struct when:

  | reason | when |
  |---|---|
  | `:unknown_widget` | no widget in the tree has the id in `"lvn_widget"` |
  | `:unbound_event` | the widget does not both declare and bind the event in `"lvn_event"` |
  | `:disabled` | the widget's declared `disabled` accessibility state is `true`, or the event is sent by a `part:` button whose `disabled` prop is `true` (`docs/adr/R-032.md`) |
  | `:invalid_value` | the value is missing or does not convert to the declared type |
  | `:closed` | the widget is an overlay that is not open, or lies inside one (`docs/adr/R-031.md`) |
  | `:inert` | a modal `Dialog` or `BottomSheet` is open and the widget is outside it (`docs/adr/R-031.md`) |

  `decode/3` itself returns only the first four. `LiveViewNative.UI.App`
  returns `:closed` and `:inert` after decoding, from
  `LiveViewNative.UI.Overlay.check_event/2`.

  A disabled control therefore does nothing on the server either, which
  matches what assistive technology announces for it (WCAG 4.1.2).
  """

  alias LiveViewNative.UI.{Template, Widget}

  defstruct [:event, :widget_id, :widget_type, :value]

  @typedoc "The payload of one widget event. See the module documentation."
  @type t :: %__MODULE__{
          event: atom(),
          widget_id: String.t(),
          widget_type: String.t(),
          value: term()
        }

  @typedoc "Why a client message was rejected."
  @type reason ::
          :unknown_widget | :unbound_event | :disabled | :invalid_value | :closed | :inert

  @doc """
  Decodes the params of a widget event against the current `tree`.

  `widgets` is the list of widget definition modules for the tree, for
  example `LiveViewNative.UI.Widgets.core()`. `params` are the params the
  client sent (see "Wire format" in the module documentation).

  Returns `{:ok, handler, event}`, where `handler` is the handler name the
  tree binds for the widget and event, or `{:error, reason}`. It is pure,
  never raises for any `params` and never creates atoms. It raises
  `ArgumentError` only if `widgets` is not a list of widget definition
  modules, which is a programming error.

  ## Examples

      iex> alias LiveViewNative.UI.{Event, Widget, Widgets}
      iex> tree =
      ...>   Widget.new("Column", [], [
      ...>     Widget.new("Button", id: "inc", label: "+", events: [on_press: "inc"])
      ...>   ])
      iex> Event.decode(tree, Widgets.core(), %{"lvn_widget" => "inc", "lvn_event" => "on_press"})
      {:ok, "inc",
       %LiveViewNative.UI.Event{event: :on_press, widget_id: "inc", widget_type: "Button", value: nil}}
      iex> Event.decode(tree, Widgets.core(), %{"lvn_widget" => "nope", "lvn_event" => "on_press"})
      {:error, :unknown_widget}

  """
  @spec decode(Widget.t() | term(), [module()], term()) ::
          {:ok, handler :: String.t(), t()} | {:error, reason()}
  def decode(tree, widgets, params) do
    definitions = index_definitions!(widgets)

    with {:ok, id} <- fetch_widget_id(params),
         {:ok, widget} <- find_widget(tree, id),
         {:ok, definition} <- fetch_definition(definitions, widget.type),
         {:ok, name, spec} <- fetch_event(widget, definition, params),
         :ok <- check_enabled(widget, definition),
         :ok <- check_part_enabled(widget, spec),
         {:ok, value} <- convert_value(spec, params) do
      {:ok, Map.fetch!(widget.events, name),
       %__MODULE__{event: name, widget_id: id, widget_type: widget.type, value: value}}
    end
  end

  defp fetch_widget_id(%{"lvn_widget" => id}) when is_binary(id) and id != "", do: {:ok, id}
  defp fetch_widget_id(_params), do: {:error, :unknown_widget}

  defp find_widget(tree, id) do
    case do_find(tree, id) do
      nil -> {:error, :unknown_widget}
      widget -> {:ok, widget}
    end
  end

  defp do_find(%Widget{id: id} = widget, id), do: widget

  defp do_find(%Widget{children: children}, id) when is_list(children) do
    Enum.find_value(children, &do_find(&1, id))
  end

  defp do_find(_node, _id), do: nil

  defp fetch_definition(definitions, type) do
    case Map.fetch(definitions, type) do
      {:ok, definition} -> {:ok, definition}
      :error -> {:error, :unbound_event}
    end
  end

  # The comparison runs over the declared atoms, so no atom is created from
  # the client's string.
  defp fetch_event(%Widget{events: events}, definition, %{"lvn_event" => event})
       when is_map(events) and is_binary(event) do
    declared = Map.get(definition, :events, %{})

    found =
      Enum.find(declared, fn {name, _spec} ->
        Atom.to_string(name) == event and is_map_key(events, name)
      end)

    case found do
      {name, spec} -> {:ok, name, spec}
      nil -> {:error, :unbound_event}
    end
  end

  defp fetch_event(_widget, _definition, _params), do: {:error, :unbound_event}

  defp check_enabled(widget, definition) do
    case definition do
      %{accessibility: %{state: %{disabled: {:prop, prop}}}} ->
        if disabled_value(widget, definition, prop) === true,
          do: {:error, :disabled},
          else: :ok

      _other ->
        :ok
    end
  end

  # An event sent by a part button (docs/adr/R-032.md, D2.5) is rejected
  # when the prop its `part` names in `:disabled` is `true`, for example a
  # `Chip`'s `delete_disabled`. Every part prop defaults to `false`.
  defp check_part_enabled(%Widget{props: props}, %{part: %{disabled: {:prop, prop}}})
       when is_map(props) do
    if Map.get(props, prop) === true, do: {:error, :disabled}, else: :ok
  end

  defp check_part_enabled(_widget, _spec), do: :ok

  # Falls back to the prop default, so a tree that was not validated (and
  # has no defaults filled in) still decodes correctly.
  defp disabled_value(%Widget{props: props}, definition, prop) do
    value = if is_map(props), do: Map.get(props, prop), else: nil

    if is_nil(value) do
      case Enum.find(definition.props, &(&1.name == prop)) do
        %{has_default: true, default: default} -> default
        _ -> nil
      end
    else
      value
    end
  end

  # Real browsers send `"value" => ""` with every button click, so the value
  # is ignored for events that declare none.
  defp convert_value(%{value: nil}, _params), do: {:ok, nil}

  defp convert_value(%{name: name, value: type}, params) do
    case Template.__convert_value__(type, Atom.to_string(name), raw_value(params)) do
      {:ok, value} -> {:ok, value}
      :error -> {:error, :invalid_value}
    end
  end

  # Inside a `Form` a value-carrying input is named by its id, not
  # `"value"`, and its push names that field in `"lvn_value_name"`
  # (`docs/adr/R-028.md`, D4). An explicit `"value"` always wins.
  defp raw_value(%{"value" => value}), do: value

  defp raw_value(%{"lvn_value_name" => name} = params) when is_binary(name) do
    case Map.get(params, name) do
      value when is_binary(value) -> value
      _other -> nil
    end
  end

  defp raw_value(_params), do: nil

  defp index_definitions!(widgets) do
    unless is_list(widgets) and proper_list?(widgets) do
      raise ArgumentError,
            "#{inspect(__MODULE__)}.decode/3 expects a list of widget definition modules, " <>
              "got: #{inspect(widgets)}"
    end

    Map.new(widgets, fn module ->
      unless is_atom(module) and Code.ensure_loaded?(module) and
               function_exported?(module, :__widget_def__, 0) do
        raise ArgumentError,
              "#{inspect(__MODULE__)}.decode/3: #{inspect(module)} is not a widget " <>
                "definition, add `use LiveViewNative.UI.WidgetDef, type: ...` to it"
      end

      definition = module.__widget_def__()
      {definition.type, definition}
    end)
  end

  defp proper_list?([]), do: true
  defp proper_list?([_ | rest]), do: proper_list?(rest)
  defp proper_list?(_other), do: false
end
