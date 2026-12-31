defmodule LiveViewNative.UI.Services do
  @moduledoc """
  Runs `LiveViewNative.UI.Command`s on the running platform: native menus,
  a tray icon, open and save file dialogs and notifications
  (`docs/adr/R-040.md`).

  Screens and Apps do not call `run/2` themselves. They queue commands with
  `LiveViewNative.UI.Screen.command/2` or `LiveViewNative.UI.App.command/2`,
  and the host runs them once the callback has returned. This module is the
  only place in the framework's screen layer that reads
  `LiveViewNative.UI.Target`:

    * desktop targets (`:linux`, `:windows`, `:macos`) use
      `LiveViewNative.UI.Desktop.Services`;
    * the Web and mobile use the default
      `LiveViewNative.UI.Services.Unsupported`, which answers every command
      with `{:error, :unsupported}`.

  So every target runs every command, and a screen never branches on the
  platform. To hide a control, ask `supported?/1` about the service, never
  about the platform name.

  ## Results

  Results reach the `reply` handler of the command as
  `%LiveViewNative.UI.Event{event: :on_result, widget_id: <command id>,
  widget_type: "Service", value: value}`, where `value` is:

    * `{:ok, [path]}` for an open-file dialog;
    * `{:ok, path}` for a save-file dialog;
    * `:cancel` when a dialog was closed without a choice;
    * `:shown`, `:activated` or `:dismissed` for a notification;
    * `{:error, :unsupported}` when the platform or the desktop session has
      no such service, or no window is open;
    * `{:error, {:backend, reason}}` when the native call failed.

  `set_menu` and `set_tray` deliver no result on success. A menu or tray
  selection arrives as `%LiveViewNative.UI.Event{event: :on_select,
  widget_id: "<action id>", widget_type: "MenuItem" | "TrayItem", value:
  nil}`. A selection of an action with `enabled: false` is dropped on the
  server and logged with reason `:disabled`.

  A command is never built from client params, so a web page cannot open a
  dialog or post a notification. Result values, paths and notification
  texts are never logged.

  ## Example

  A screen that posts a notification and, where notifications are not
  available, shows the same text in the page:

      defmodule MyApp.Screens.Notes do
        use LiveViewNative.UI.Screen, name: :notes, title: "Notes"

        alias LiveViewNative.UI.{Command, Event, Screen, Widget}

        @impl true
        def mount(_params, screen), do: {:ok, assign(screen, status: nil)}

        @impl true
        def render(assigns) do
          Widget.new("Column", [], [
            Widget.new("Button", id: "save", label: "Save", events: [on_press: "save"]),
            Widget.new("Snackbar",
              id: "status",
              message: assigns.status || "No status",
              open: assigns.status != nil,
              events: [on_dismiss: "hide_status"]
            )
          ])
        end

        @impl true
        def handle_event("save", _event, screen) do
          {:ok, notify} = Command.notify(id: "saved", title: "Notes saved", reply: "notified")
          {:noreply, Screen.command(screen, notify)}
        end

        def handle_event("notified", %Event{value: {:error, _}}, screen) do
          {:noreply, assign(screen, status: "Notes saved")}
        end

        def handle_event("notified", %Event{}, screen), do: {:noreply, screen}
        def handle_event("hide_status", _event, screen), do: {:noreply, assign(screen, status: nil)}
      end

  ## Accessibility

    * **Every menu and tray action is also on the screen (2.1.1).** Native
      menus exist only on desktop, and some Linux desktops have no tray.
      Each action of a menu or tray must also be reachable from the screen,
      normally as a `Button` bound to the same action, which can carry a
      hotkey through `LiveViewNative.UI.Action.Keymap`.
    * **Not only one channel (1.4.1, 4.1.3).** When a notification is
      unsupported, the screen gets `{:error, :unsupported}` and shows the
      message in the page, as in the example above. A `Snackbar` is a
      `role="status"` live region, so the text is announced.
    * **Focus (2.1.2, 2.4.3).** Desktop file dialogs are modal to the window
      and close with Escape. After each dialog result the framework puts
      keyboard focus back on the WebView. Notifications never take focus.
    * **No hotkeys (2.1.4).** Services add no keyboard shortcut.
  """

  alias LiveViewNative.UI.{Action, Command, Event, Target}
  alias LiveViewNative.UI.Desktop.Services, as: DesktopServices

  @services [:menu, :tray, :open_file, :save_file, :notify]

  @typedoc "A service that `supported?/1` can be asked about."
  @type service :: :menu | :tray | :open_file | :save_file | :notify

  @typedoc """
  A result sent by an implementation as `{:lvn_service, ref, result}`.
  `{:select, kind, action_id}` is turned into an `:on_select` event.
  """
  @type result ::
          {:ok, [Path.t()]}
          | {:ok, Path.t()}
          | :cancel
          | :shown
          | :activated
          | :dismissed
          | {:error, :unsupported}
          | {:error, {:backend, term()}}
          | {:select, :menu | :tray, atom()}

  @doc """
  Returns the services `supported?/1` knows about.

      iex> LiveViewNative.UI.Services.services()
      [:menu, :tray, :open_file, :save_file, :notify]
  """
  @spec services() :: [service(), ...]
  def services, do: @services

  @doc """
  Runs `command` and returns `{:ok, ref}` at once. Every result arrives
  later in `reply_to` as `{:lvn_service, ref, result}`, also when the
  answer is immediate, so every target follows one path.

  Never raises for a failing implementation: an exception is reported as
  `{:error, {:backend, {kind, tag}}}`, where `tag` is the exception module
  or an atom, never a message.
  """
  @spec run(Command.t(), reply_to: pid()) :: {:ok, reference()}
  def run(%Command{} = command, opts) do
    pid = Keyword.fetch!(opts, :reply_to)
    ref = make_ref()
    impl = impl()

    try do
      impl.run(command, {pid, ref})
    catch
      kind, reason -> send(pid, {:lvn_service, ref, {:error, {:backend, {kind, tag(reason)}}}})
    end

    {:ok, ref}
  end

  @doc """
  Returns `true` when `service` can be used now. Always `false` on the Web
  and on mobile, and for an unknown service. On desktop the backend
  answers; for example `:tray` is `false` on a desktop session without a
  tray.
  """
  @spec supported?(service()) :: boolean()
  def supported?(service) when service in @services do
    impl().supported?(service) == true
  catch
    _, _ -> false
  end

  def supported?(_service), do: false

  @doc false
  # Called by the host after the last result of a file dialog, so keyboard
  # focus goes back to the page (docs/adr/R-040.md, D4 and D5).
  @spec dialog_closed() :: :ok
  def dialog_closed do
    if impl() == DesktopServices, do: DesktopServices.restore_focus()
    :ok
  catch
    _, _ -> :ok
  end

  # The only place that reads the target (docs/adr/R-040.md, D4).
  defp impl do
    case Target.family(Target.current()) do
      :desktop -> DesktopServices
      _web_or_mobile -> LiveViewNative.UI.Services.Unsupported
    end
  end

  @doc false
  # Turns one result for `command` into what the host does with it:
  #
  #   * `{:deliver, event, keep?}` - call the `reply` handler with `event`;
  #     keep the pending entry when `keep?` is true;
  #   * `{:drop, reason, keep?}` - deliver nothing.
  #
  # A selection is checked against the server's copy of the actions, so a
  # backend cannot invent an id, and a disabled action is dropped.
  @spec __resolve__(Command.t(), term()) ::
          {:deliver, Event.t(), boolean()} | {:drop, atom(), boolean()}
  def __resolve__(%Command{kind: kind} = command, {:select, source, action_id})
      when kind in [:set_menu, :set_tray] do
    expected = if kind == :set_menu, do: :menu, else: :tray

    case find_action(command, action_id) do
      %Action{enabled: true} = action when source == expected ->
        type = if kind == :set_menu, do: "MenuItem", else: "TrayItem"

        event = %Event{
          event: :on_select,
          widget_id: Atom.to_string(action.id),
          widget_type: type,
          value: nil
        }

        {:deliver, event, true}

      %Action{enabled: false} when source == expected ->
        {:drop, :disabled, true}

      _ ->
        {:drop, :unknown_action, true}
    end
  end

  def __resolve__(%Command{}, {:select, _source, _action_id}), do: {:drop, :unknown_action, true}

  def __resolve__(%Command{reply: nil}, _result), do: {:drop, :no_reply, false}

  def __resolve__(%Command{kind: kind} = command, result) do
    result = if valid_result?(kind, result), do: result, else: {:error, {:backend, :bad_result}}

    keep? =
      case {kind, result} do
        {:notify, :shown} -> true
        {kind, {:error, _}} when kind in [:set_menu, :set_tray] -> false
        {kind, _} when kind in [:set_menu, :set_tray] -> true
        _ -> false
      end

    if kind in [:set_menu, :set_tray] and not match?({:error, _}, result) do
      # A menu or tray has no result of its own, only selections.
      {:drop, :no_result, keep?}
    else
      event = %Event{
        event: :on_result,
        widget_id: command.id,
        widget_type: "Service",
        value: result
      }

      {:deliver, event, keep?}
    end
  end

  defp valid_result?(_kind, {:error, :unsupported}), do: true
  defp valid_result?(_kind, {:error, {:backend, _}}), do: true

  defp valid_result?(:open_file, {:ok, paths}),
    do: is_list(paths) and Enum.all?(paths, &is_binary/1)

  defp valid_result?(:save_file, {:ok, path}), do: is_binary(path)
  defp valid_result?(kind, :cancel) when kind in [:open_file, :save_file], do: true
  defp valid_result?(:notify, value) when value in [:shown, :activated, :dismissed], do: true
  defp valid_result?(_kind, _result), do: false

  defp find_action(%Command{kind: :set_menu, params: %{menus: menus}}, id) do
    menus |> Enum.flat_map(& &1.items) |> Enum.find(&match?(%Action{id: ^id}, &1))
  end

  defp find_action(%Command{kind: :set_tray, params: %{items: items}}, id) do
    Enum.find(items, &match?(%Action{id: ^id}, &1))
  end

  @doc false
  # Whether a terminal file dialog result was delivered, so focus goes back
  # to the page.
  @spec __dialog_closed__?(Command.t(), term()) :: boolean()
  def __dialog_closed__?(%Command{kind: kind}, result) when kind in [:open_file, :save_file],
    do: result == :cancel or match?({:ok, _}, result)

  def __dialog_closed__?(_command, _result), do: false

  # Only the exception module or an atom: a message could hold a path.
  defp tag(%module{__exception__: true}), do: module
  defp tag(reason) when is_atom(reason), do: reason
  defp tag({reason, _}) when is_atom(reason), do: reason
  defp tag(_), do: :error
end
