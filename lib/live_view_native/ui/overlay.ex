defmodule LiveViewNative.UI.Overlay do
  @moduledoc """
  Pure rules shared by the overlay widgets (`docs/adr/R-031.md`):
  `LiveViewNative.UI.Widgets.Dialog`, `DialogAction`, `BottomSheet`,
  `Snackbar` and `Tooltip`.

  Nothing here knows a platform. Every renderer, `LiveViewNative.UI.App`
  and `LiveViewNative.UI.Test` call the same functions, so modality, the
  allowed results and the focus after a close are the same everywhere.

    * **Open or closed.** The server owns every overlay through its `:open`
      prop. `open?/1` is `true` only for `open: true`. A `Tooltip` whose
      `:open` is `nil` is in automatic mode: the platform shows it on hover,
      focus or long press, and for events it counts as closed.
    * **Modal.** A `Dialog` or `BottomSheet` with `open: true` is modal
      (`open_modal/1`): while it is open, nothing outside it can be used.
    * **`check_event/2`** rejects a message for a closed overlay
      (`:closed`) or for a widget behind an open modal (`:inert`).
    * **`check_request/2`** and **`check_result/2`** apply the rules that
      depend on the event: a forged or disabled `on_result` value, an
      `on_dismiss` of a dialog that cannot be dismissed, and an `on_action`
      of a snackbar without an action.
    * **`focus_target/2`** names the opener that gets focus back after a
      modal closed.
    * **`references/1`** lists the openers and the tooltip targets, so a
      renderer can give them their extra attributes.

  The reasons are those of `LiveViewNative.UI.Event`, so a rejected
  message is logged like any other rejected event. The `__*_errors__`
  functions hold the structure rules that the widget modules return from
  `c:LiveViewNative.UI.WidgetDef.structure_errors/2`.
  """

  alias LiveViewNative.UI.{Event, Widget, WidgetDef}

  @modal_types ~w(Dialog BottomSheet)
  @overlay_types @modal_types ++ ~w(Snackbar Tooltip)

  # The roles a `Tooltip` child may have: a control that takes keyboard
  # focus, so the description can be reached without a pointer.
  @focusable_roles [
    :button,
    :link,
    :checkbox,
    :radio,
    :switch,
    :slider,
    :textbox,
    :combobox,
    :tab
  ]

  @typedoc "The reason of a structure error of the overlay widgets."
  @type structure_reason ::
          :blank_prop
          | :misplaced_item
          | :too_few_items
          | :duplicate_value
          | :actions_not_last
          | :no_way_out
          | :unknown_opener
          | :invalid_child
          | :duration_too_short
          | :nested_overlay
          | :stacked_modal

  @typedoc """
  The widgets the overlays of a tree name by id: each opener of a `Dialog`
  or `BottomSheet` with the overlay's id and whether it is open, and each
  child of a `Tooltip` (by the child's id) with the tooltip's id and
  message. When two overlays name the same id, the first in pre-order
  wins.
  """
  @type references :: %{
          openers: %{optional(String.t()) => %{overlay_id: String.t() | nil, open: boolean()}},
          tooltips: %{
            optional(String.t()) => %{tooltip_id: String.t() | nil, message: String.t() | nil}
          }
        }

  @doc """
  Returns the modal overlay types: `"Dialog"` and `"BottomSheet"`.

      iex> LiveViewNative.UI.Overlay.modal_types()
      ["Dialog", "BottomSheet"]

  """
  @spec modal_types() :: [String.t()]
  def modal_types, do: @modal_types

  @doc """
  Returns every overlay type: the modal ones, `"Snackbar"` and
  `"Tooltip"`.

      iex> LiveViewNative.UI.Overlay.overlay_types()
      ["Dialog", "BottomSheet", "Snackbar", "Tooltip"]

  """
  @spec overlay_types() :: [String.t()]
  def overlay_types, do: @overlay_types

  @doc """
  Returns whether `widget` is an overlay whose `:open` is `true`. An
  automatic-mode `Tooltip` (`open: nil`) and any other widget are `false`.

      iex> alias LiveViewNative.UI.{Overlay, Widget}
      iex> Overlay.open?(Widget.new("Snackbar", id: "s", message: "Saved", open: true))
      true
      iex> Overlay.open?(Widget.new("Tooltip", id: "t", message: "Delete"))
      false
      iex> Overlay.open?(Widget.new("Column", open: true))
      false

  """
  @spec open?(Widget.t() | String.t()) :: boolean()
  def open?(%Widget{type: type, props: props}) when type in @overlay_types,
    do: Map.get(props, :open) == true

  def open?(_widget), do: false

  @doc """
  Returns the first `Dialog` or `BottomSheet` with `open: true` in
  pre-order, or `nil`. A valid tree has at most one (`:stacked_modal`).

      iex> alias LiveViewNative.UI.{Overlay, Widget}
      iex> sheet = Widget.new("BottomSheet", [id: "s", title: "More", open: true], [])
      iex> Overlay.open_modal(Widget.new("Column", [], [sheet])).id
      "s"
      iex> Overlay.open_modal(Widget.new("Column"))
      nil

  """
  @spec open_modal(Widget.t() | String.t()) :: Widget.t() | nil
  def open_modal(%Widget{type: type} = widget) when type in @modal_types do
    if open?(widget), do: widget, else: Enum.find_value(widget.children, &open_modal/1)
  end

  def open_modal(%Widget{children: children}), do: Enum.find_value(children, &open_modal/1)
  def open_modal(_text), do: nil

  @doc """
  Checks a message for the widget with `widget_id` against the overlays of
  `tree`.

  Returns `{:error, :closed}` when the widget is an overlay that is not
  open, or lies inside one. The child of a `Tooltip` is always rendered,
  so a `Tooltip` around a widget does not close it. Returns `{:error,
  :inert}` when a modal is open and the widget is neither the modal nor
  inside it. Otherwise, and for an id that is not in `tree`, `:ok`.

      iex> alias LiveViewNative.UI.{Overlay, Widget}
      iex> button = Widget.new("Button", id: "b", label: "Go", events: [on_press: "go"])
      iex> dialog = Widget.new("Dialog", [id: "d", title: "Sure?", open: true], [
      ...>   Widget.new("DialogAction", label: "OK", value: "ok")
      ...> ])
      iex> Overlay.check_event(Widget.new("Column", [], [button, dialog]), "b")
      {:error, :inert}
      iex> Overlay.check_event(Widget.new("Column", [], [button]), "b")
      :ok

  """
  @spec check_event(Widget.t(), String.t() | term()) :: :ok | {:error, :closed | :inert}
  def check_event(tree, widget_id) when is_binary(widget_id) do
    case chain(tree, widget_id, []) do
      nil ->
        :ok

      chain ->
        {ancestors, [widget]} = Enum.split(chain, -1)

        closed? =
          not_open_overlay?(widget) or
            Enum.any?(ancestors, &(&1.type != "Tooltip" and not_open_overlay?(&1)))

        modal = open_modal(tree)

        cond do
          closed? -> {:error, :closed}
          modal != nil and not Enum.any?(chain, &(&1 === modal)) -> {:error, :inert}
          true -> :ok
        end
    end
  end

  def check_event(_tree, _widget_id), do: :ok

  defp not_open_overlay?(%Widget{type: type} = widget) when type in @overlay_types,
    do: not open?(widget)

  defp not_open_overlay?(_widget), do: false

  @doc """
  Checks an event sent for `overlay` by its name and value.

    * `on_result` of a `Dialog`: `check_result/2`.
    * `on_dismiss` of a `Dialog` with `dismissible: false`: `{:error,
      :unbound_event}`, because the dialog offers no way to send it.
    * `on_action` of a `Snackbar` without `:action_label`: `{:error,
      :unbound_event}`; with `action_disabled: true`: `{:error, :disabled}`.
    * Anything else: `:ok`.

      iex> alias LiveViewNative.UI.{Event, Overlay, Widget}
      iex> dialog = Widget.new("Dialog", [id: "d", title: "Sure?", dismissible: false], [
      ...>   Widget.new("DialogAction", label: "OK", value: "ok")
      ...> ])
      iex> Overlay.check_request(dialog, %Event{event: :on_dismiss, widget_id: "d"})
      {:error, :unbound_event}
      iex> Overlay.check_request(dialog, %Event{event: :on_result, widget_id: "d", value: "ok"})
      :ok

  """
  @spec check_request(Widget.t(), Event.t()) ::
          :ok | {:error, :invalid_value | :disabled | :unbound_event}
  def check_request(%Widget{type: "Dialog"} = dialog, %Event{event: :on_result, value: value}),
    do: check_result(dialog, value)

  def check_request(%Widget{type: "Dialog", props: props}, %Event{event: :on_dismiss}) do
    if Map.get(props, :dismissible, true) == false,
      do: {:error, :unbound_event},
      else: :ok
  end

  def check_request(%Widget{type: "Snackbar", props: props}, %Event{event: :on_action}) do
    cond do
      not present?(Map.get(props, :action_label)) -> {:error, :unbound_event}
      Map.get(props, :action_disabled) == true -> {:error, :disabled}
      true -> :ok
    end
  end

  def check_request(_overlay, _event), do: :ok

  @doc """
  Checks an `on_result` value sent for `dialog`.

  Returns `:ok` when it is the `:value` of a `DialogAction` child,
  `{:error, :invalid_value}` when no action has it (a forged or stale
  message), and `{:error, :disabled}` when that action is disabled, as
  `LiveViewNative.UI.Navigation.check_selection/2` does for bars.

      iex> alias LiveViewNative.UI.{Overlay, Widget}
      iex> dialog = Widget.new("Dialog", [id: "d", title: "Delete?"], [
      ...>   Widget.new("DialogAction", label: "Cancel", value: "cancel"),
      ...>   Widget.new("DialogAction", label: "Delete", value: "delete", disabled: true)
      ...> ])
      iex> Overlay.check_result(dialog, "cancel")
      :ok
      iex> Overlay.check_result(dialog, "delete")
      {:error, :disabled}
      iex> Overlay.check_result(dialog, "nope")
      {:error, :invalid_value}

  """
  @spec check_result(Widget.t(), term()) :: :ok | {:error, :invalid_value | :disabled}
  def check_result(dialog, value) do
    case action(dialog, value) do
      {:ok, %Widget{props: %{disabled: true}}} -> {:error, :disabled}
      {:ok, _action} -> :ok
      :error -> {:error, :invalid_value}
    end
  end

  @doc """
  Returns `{:ok, action}`, the `DialogAction` child of `dialog` whose
  `:value` is `value`, or `:error`.

      iex> alias LiveViewNative.UI.{Overlay, Widget}
      iex> dialog = Widget.new("Dialog", [id: "d", title: "Delete?"], [
      ...>   Widget.new("DialogAction", id: "yes", label: "Delete", value: "delete")
      ...> ])
      iex> {:ok, action} = Overlay.action(dialog, "delete")
      iex> action.id
      "yes"
      iex> Overlay.action(dialog, "keep")
      :error

  """
  @spec action(Widget.t(), term()) :: {:ok, Widget.t()} | :error
  def action(%Widget{type: "Dialog", children: children}, value) when is_binary(value) do
    case Enum.find(children, &match?(%Widget{type: "DialogAction", props: %{value: ^value}}, &1)) do
      nil -> :error
      found -> {:ok, found}
    end
  end

  def action(_dialog, _value), do: :error

  @doc """
  Returns the id of the widget that gets focus back after a modal closed,
  or `nil`. `old_tree` and `new_tree` are the trees before and after an
  update.

  For each `Dialog` or `BottomSheet` with an `:opener` that is open in
  `old_tree` and closed or missing in `new_tree`, in pre-order, the first
  whose opener is in `new_tree` and not inside a closed overlay wins.

      iex> alias LiveViewNative.UI.{Overlay, Widget}
      iex> page = fn open ->
      ...>   Widget.new("Column", [], [
      ...>     Widget.new("Button", id: "more", label: "More", events: [on_press: "more"]),
      ...>     Widget.new("BottomSheet", [id: "s", title: "More", opener: "more", open: open], [])
      ...>   ])
      ...> end
      iex> Overlay.focus_target(page.(true), page.(false))
      "more"
      iex> Overlay.focus_target(page.(false), page.(false))
      nil

  """
  @spec focus_target(Widget.t(), Widget.t()) :: String.t() | nil
  def focus_target(old_tree, new_tree) do
    shown = shown_ids(new_tree)

    old_tree
    |> modals([])
    |> Enum.reverse()
    |> Enum.find_value(fn %Widget{id: id, props: props} = modal ->
      opener = Map.get(props, :opener)

      closed_now? =
        case find(new_tree, id) do
          %Widget{type: type} = now when type in @modal_types -> not open?(now)
          _missing -> true
        end

      if open?(modal) and is_binary(opener) and closed_now? and MapSet.member?(shown, opener),
        do: opener
    end)
  end

  @doc """
  Returns the widgets the overlays of `tree` name by id, in one pre-order
  walk (see `t:references/0`).

      iex> alias LiveViewNative.UI.{Overlay, Widget}
      iex> button = Widget.new("IconButton", id: "del", icon: "delete", label: "Delete",
      ...>   events: [on_press: "ask"])
      iex> tree = Widget.new("Column", [], [
      ...>   Widget.new("Tooltip", [id: "tip", message: "Delete the file"], [button]),
      ...>   Widget.new("Dialog", [id: "d", title: "Delete?", opener: "del"], [])
      ...> ])
      iex> Overlay.references(tree)
      %{
        openers: %{"del" => %{overlay_id: "d", open: false}},
        tooltips: %{"del" => %{tooltip_id: "tip", message: "Delete the file"}}
      }

  """
  @spec references(Widget.t()) :: references()
  def references(tree), do: collect(tree, %{openers: %{}, tooltips: %{}})

  defp collect(%Widget{type: type, props: props} = widget, acc) when type in @modal_types do
    acc =
      case Map.get(props, :opener) do
        opener when is_binary(opener) ->
          info = %{overlay_id: widget.id, open: open?(widget)}
          %{acc | openers: Map.put_new(acc.openers, opener, info)}

        _none ->
          acc
      end

    collect_children(widget, acc)
  end

  defp collect(%Widget{type: "Tooltip", props: props, children: children} = tip, acc) do
    acc =
      case children do
        [%Widget{id: child_id}] when is_binary(child_id) ->
          info = %{tooltip_id: tip.id, message: Map.get(props, :message)}
          %{acc | tooltips: Map.put_new(acc.tooltips, child_id, info)}

        _other ->
          acc
      end

    collect_children(tip, acc)
  end

  defp collect(%Widget{} = widget, acc), do: collect_children(widget, acc)
  defp collect(_text, acc), do: acc

  defp collect_children(%Widget{children: children}, acc),
    do: Enum.reduce(children, acc, &collect/2)

  # Structure rules (docs/adr/R-031.md, D3)

  @doc false
  # The child rules of a `Dialog`: `:too_few_items` without a
  # `DialogAction`, `:actions_not_last` on the first content child after an
  # action, and `:no_way_out` when it cannot be dismissed and has no
  # enabled action.
  @spec __dialog_errors__(Widget.t(), WidgetDef.structure_context()) :: [WidgetDef.error()]
  def __dialog_errors__(%Widget{props: props, children: children}, ctx) do
    path = ctx.path
    actions = Enum.filter(children, &match?(%Widget{type: "DialogAction"}, &1))

    too_few =
      if actions == [] do
        [
          error(
            path,
            :children,
            :too_few_items,
            nil,
            "a Dialog needs at least one DialogAction child, the buttons that answer it; " <>
              "add one after the content"
          )
        ]
      else
        []
      end

    not_last =
      children
      |> Enum.with_index()
      |> Enum.drop_while(fn {child, _i} -> not match?(%Widget{type: "DialogAction"}, child) end)
      |> Enum.find(fn {child, _i} -> not match?(%Widget{type: "DialogAction"}, child) end)
      |> case do
        nil ->
          []

        {child, i} ->
          what = if is_binary(child), do: "text", else: "a #{child.type}"

          [
            error(
              path ++ [i],
              :children,
              :actions_not_last,
              nil,
              "a Dialog lists its content first and its DialogActions last, but #{what} " <>
                "follows a DialogAction; move the content before the actions"
            )
          ]
      end

    no_way_out = __no_way_out__(props, actions, path)

    too_few ++ not_last ++ no_way_out
  end

  @doc false
  # `:no_way_out` for a dialog that cannot be dismissed and has no enabled
  # action, so a keyboard user would be trapped (2.1.2).
  @spec __no_way_out__(map(), [Widget.t()], Widget.path()) :: [WidgetDef.error()]
  def __no_way_out__(props, actions, path) do
    enabled? = Enum.any?(actions, &(Map.get(&1.props, :disabled, false) != true))

    if Map.get(props, :dismissible, true) == false and not enabled? do
      [
        error(
          path,
          :props,
          :no_way_out,
          :dismissible,
          "a Dialog with dismissible: false needs at least one enabled DialogAction, or " <>
            "nobody could close it (WCAG 2.1.2); enable an action or set dismissible: true"
        )
      ]
    else
      []
    end
  end

  @doc false
  # `:duplicate_value` for a `DialogAction` whose `:value` an earlier
  # sibling action already has, with `first_path`.
  @spec __action_errors__(Widget.t(), WidgetDef.structure_context()) :: [WidgetDef.error()]
  def __action_errors__(%Widget{props: props}, %{parent: %Widget{type: "Dialog"} = dialog} = ctx) do
    value = Map.get(props, :value)
    index = List.last(ctx.path)
    parent_path = Enum.drop(ctx.path, -1)

    first =
      dialog.children
      |> Enum.take(index)
      |> Enum.with_index()
      |> Enum.find(fn {child, _i} ->
        match?(%Widget{type: "DialogAction", props: %{value: ^value}}, child)
      end)

    case first do
      nil ->
        []

      {_child, i} ->
        [
          ctx.path
          |> error(
            :props,
            :duplicate_value,
            :value,
            "two DialogActions of one Dialog have the :value #{inspect(value)}, so a result " <>
              "could not tell them apart; give each action its own :value"
          )
          |> Map.put(:first_path, parent_path ++ [i])
        ]
    end
  end

  def __action_errors__(_action, _ctx), do: []

  @doc false
  # `:nested_overlay` for a modal inside another modal, then
  # `:stacked_modal` for an open modal after an earlier open one in
  # pre-order of the root, with `first_path`.
  @spec __modal_errors__(Widget.t(), WidgetDef.structure_context()) :: [WidgetDef.error()]
  def __modal_errors__(%Widget{type: type} = widget, ctx) do
    nested =
      if Enum.any?(ctx.ancestors, &(&1 in @modal_types)) do
        [
          error(
            ctx.path,
            :type,
            :nested_overlay,
            nil,
            "#{article(type)} #{type} can't be inside a Dialog or a BottomSheet, because one " <>
              "modal opens at a time; put it next to the other one and open it after that " <>
              "one closed"
          )
        ]
      else
        []
      end

    stacked =
      if open?(widget) do
        case ctx.root |> open_modal_paths([], []) |> Enum.reverse() do
          [first | _rest] when first != ctx.path -> [stacked_error(ctx.path, first)]
          _first_or_none -> []
        end
      else
        []
      end

    nested ++ stacked
  end

  @doc false
  # The rules checked again on the tree a renderer shows, after
  # `LiveViewNative.UI.Adaptive.resolve/2` and after a keymap disabled
  # actions: `:no_way_out` and `:stacked_modal` (docs/adr/R-031.md, D3).
  @spec __render_errors__(Widget.t()) :: [WidgetDef.error()]
  def __render_errors__(tree) do
    no_way_out =
      tree
      |> dialogs([], [])
      |> Enum.reverse()
      |> Enum.flat_map(fn {%Widget{props: props, children: children}, path} ->
        actions = Enum.filter(children, &match?(%Widget{type: "DialogAction"}, &1))
        __no_way_out__(props, actions, path)
      end)

    stacked =
      case tree |> open_modal_paths([], []) |> Enum.reverse() do
        [first | later] -> Enum.map(later, &stacked_error(&1, first))
        [] -> []
      end

    no_way_out ++ stacked
  end

  defp stacked_error(path, first_path) do
    path
    |> error(
      :props,
      :stacked_modal,
      :open,
      "only one Dialog or BottomSheet can be open at a time, but the one at " <>
        "#{inspect(first_path)} is already open; close it in the same update that opens " <>
        "this one"
    )
    |> Map.put(:first_path, first_path)
  end

  @doc false
  # `:invalid_child` for a `Tooltip` without exactly one child, or whose
  # child is text or a widget whose role does not take keyboard focus.
  @spec __tooltip_errors__(Widget.t(), WidgetDef.structure_context()) :: [WidgetDef.error()]
  def __tooltip_errors__(%Widget{children: children}, ctx) do
    problem =
      case children do
        [%Widget{} = child] ->
          case role(ctx.definitions, child) do
            role when role in @focusable_roles ->
              nil

            role ->
              "a Tooltip describes one control that takes keyboard focus, but its child is a " <>
                "#{child.type} with role #{inspect(role)}; wrap a button, link or input instead"
          end

        [text] when is_binary(text) ->
          "a Tooltip describes one control that takes keyboard focus, but its child is text; " <>
            "wrap a button, link or input instead"

        other ->
          "a Tooltip has exactly one child, the control it describes, but it has " <>
            "#{length(other)}; give it one child"
      end

    if problem, do: [error(ctx.path, :children, :invalid_child, nil, problem)], else: []
  end

  @doc false
  # `:duration_too_short` for a `Snackbar` whose `:duration` is an integer
  # below 4000 ms (2.2.1).
  @spec __snackbar_errors__(Widget.t(), WidgetDef.structure_context()) :: [WidgetDef.error()]
  def __snackbar_errors__(%Widget{props: props}, ctx) do
    case Map.get(props, :duration) do
      duration when is_integer(duration) and duration < 4000 ->
        [
          error(
            ctx.path,
            :props,
            :duration_too_short,
            :duration,
            "a Snackbar shows its message for at least 4000 ms, so people have time to read " <>
              "it (WCAG 2.2.1), got: #{duration}; set :duration to 4000 or more, or to " <>
              ":infinity to keep it until it is dismissed"
          )
        ]

      _ok ->
        []
    end
  end

  # Tree helpers. Copied from `Navigation` rather than shared, which would
  # be a refactor outside this item (docs/adr/R-031.md, D4).

  defp article(<<first, _rest::binary>>) when first in ~c"AEIOU", do: "an"
  defp article(_type), do: "a"

  # The role of the instance, so a static `ListTile` or `Chip` is not taken
  # for a button (docs/adr/R-032.md, D2.2).
  defp role(definitions, %Widget{type: type} = widget) do
    case Map.get(definitions, type) do
      %{accessibility: _} = definition -> WidgetDef.role(definition, widget)
      _none -> nil
    end
  end

  defp present?(text) when is_binary(text), do: String.trim(text) != ""
  defp present?(_text), do: false

  # The nodes from the root down to the widget with `id`, or `nil`.
  defp chain(%Widget{id: id} = widget, id, acc), do: Enum.reverse([widget | acc])

  defp chain(%Widget{children: children} = widget, id, acc),
    do: Enum.find_value(children, &chain(&1, id, [widget | acc]))

  defp chain(_text, _id, _acc), do: nil

  defp find(%Widget{id: id} = widget, id) when is_binary(id), do: widget
  defp find(%Widget{children: children}, id), do: Enum.find_value(children, &find(&1, id))
  defp find(_text, _id), do: nil

  # Every modal of `tree`, in reverse pre-order.
  defp modals(%Widget{type: type, children: children} = widget, acc) when type in @modal_types,
    do: Enum.reduce(children, [widget | acc], &modals/2)

  defp modals(%Widget{children: children}, acc), do: Enum.reduce(children, acc, &modals/2)
  defp modals(_text, acc), do: acc

  # The paths of every open modal, in reverse pre-order.
  defp open_modal_paths(%Widget{type: type} = widget, path, acc) do
    acc = if type in @modal_types and open?(widget), do: [path | acc], else: acc

    widget.children
    |> Enum.with_index()
    |> Enum.reduce(acc, fn {child, i}, acc -> open_modal_paths(child, path ++ [i], acc) end)
  end

  defp open_modal_paths(_text, _path, acc), do: acc

  # Every `Dialog` with its path, in reverse pre-order.
  defp dialogs(%Widget{type: type} = widget, path, acc) do
    acc = if type == "Dialog", do: [{widget, path} | acc], else: acc

    widget.children
    |> Enum.with_index()
    |> Enum.reduce(acc, fn {child, i}, acc -> dialogs(child, path ++ [i], acc) end)
  end

  defp dialogs(_text, _path, acc), do: acc

  # The ids a platform shows: nothing inside a closed `Dialog` or
  # `BottomSheet`, which renders nothing.
  defp shown_ids(tree), do: tree |> do_shown_ids([]) |> MapSet.new()

  defp do_shown_ids(%Widget{type: type} = widget, acc) when type in @modal_types do
    if open?(widget), do: own_and_children(widget, acc), else: acc
  end

  defp do_shown_ids(%Widget{} = widget, acc), do: own_and_children(widget, acc)
  defp do_shown_ids(_text, acc), do: acc

  defp own_and_children(%Widget{id: id, children: children}, acc) do
    acc = if is_binary(id), do: [id | acc], else: acc
    Enum.reduce(children, acc, &do_shown_ids/2)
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
