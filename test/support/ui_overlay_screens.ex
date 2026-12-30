defmodule LiveViewNativeTest.UI.OverlayScreens do
  @moduledoc false
  # Test-only widget data for the overlay widgets (docs/adr/R-031.md). Only
  # widget data: the same tree is shown by `OverlayAppLive` (an App) and by
  # the `Overlays` screen inside `OverlayHostLive` (a ScreenHost).
  #
  # The page:
  #
  #   * `Tooltip#del-tip` (automatic mode) wraps `IconButton#delete`, which
  #     sends "ask" and opens `Dialog#confirm` ("Delete file?", opener
  #     "delete"). Its actions are "cancel" and "delete"; "delete" carries
  #     the action `confirm_delete` (Alt+D on the web). "answer" records the
  #     value in `:last_result`, closes the dialog and, for "delete", opens
  #     the snackbar with an "Undo" action (`undo`, Alt+Z).
  #   * `Tooltip#hint` (server mode, `:hint_open`) wraps `Button#more`,
  #     which opens `BottomSheet#options` with `Button#rename`.
  #   * `Snackbar#saved` shows "Saved" (`:snackbar` is `:saved`) or "File
  #     deleted" with "Undo" (`:undo`), and is closed for `:none`.
  #
  # `:delete_disabled` disables the "delete" action,
  # `:confirm_dismissible` sets the dialog's `:dismissible`, and
  # `:confirm_binds_dismiss: false` leaves its `on_dismiss` unbound (valid
  # only with `confirm_dismissible: false`).

  alias LiveViewNative.UI.{Action, Widget}
  alias LiveViewNative.UI.Action.Keymap

  @doc false
  @spec initial() :: keyword()
  def initial do
    [
      confirm_open: false,
      confirm_dismissible: true,
      confirm_binds_dismiss: true,
      delete_disabled: false,
      sheet_open: false,
      snackbar: :none,
      hint_open: false,
      last_result: "none"
    ]
  end

  @doc false
  @spec default_keymap() :: Keymap.t()
  def default_keymap do
    {:ok, keymap} =
      Keymap.new([
        Action.new!(id: :confirm_delete, label: "Delete", hotkeys: %{web: "Alt+D"}),
        Action.new!(id: :undo, label: "Undo", hotkeys: %{web: "Alt+Z"})
      ])

    keymap
  end

  @doc false
  @spec tree(map()) :: Widget.t()
  def tree(assigns) do
    Widget.new("Column", [id: "page"], [
      Widget.new("Text", [id: "last-result"], [assigns.last_result]),
      Widget.new("Tooltip", [id: "del-tip", message: "Removes the file for good"], [
        Widget.new("IconButton",
          id: "delete",
          icon: "delete",
          label: "Delete",
          events: [on_press: "ask"]
        )
      ]),
      Widget.new(
        "Tooltip",
        [
          id: "hint",
          message: "More options are here",
          open: assigns.hint_open,
          events: [on_dismiss: "hide_hint"]
        ],
        [Widget.new("Button", id: "more", label: "More", events: [on_press: "more"])]
      ),
      Widget.new(
        "Dialog",
        [
          id: "confirm",
          title: "Delete file?",
          open: assigns.confirm_open,
          opener: "delete",
          dismissible: assigns.confirm_dismissible,
          events: confirm_events(assigns.confirm_binds_dismiss)
        ],
        [
          Widget.new("Text", [id: "confirm-body"], ["The file is removed for good."]),
          Widget.new("DialogAction", id: "confirm-cancel", label: "Cancel", value: "cancel"),
          Widget.new("DialogAction",
            id: "confirm-delete",
            label: "Delete",
            value: "delete",
            action: "confirm_delete",
            disabled: assigns.delete_disabled
          )
        ]
      ),
      Widget.new(
        "BottomSheet",
        [
          id: "options",
          title: "Options",
          open: assigns.sheet_open,
          opener: "more",
          events: [on_dismiss: "close_sheet"]
        ],
        [Widget.new("Button", id: "rename", label: "Rename", events: [on_press: "rename"])]
      ),
      snackbar(assigns.snackbar)
    ])
  end

  defp confirm_events(true), do: [on_result: "answer", on_dismiss: "close_confirm"]
  defp confirm_events(false), do: [on_result: "answer"]

  defp snackbar(:undo) do
    Widget.new("Snackbar",
      id: "saved",
      message: "File deleted",
      open: true,
      action_label: "Undo",
      action: "undo",
      events: [on_action: "undo", on_dismiss: "close_snackbar"]
    )
  end

  defp snackbar(state) do
    Widget.new("Snackbar",
      id: "saved",
      message: "Saved",
      open: state == :saved,
      events: [on_action: "undo", on_dismiss: "close_snackbar"]
    )
  end

  @doc false
  # The assigns an event changes, for both hosts.
  @spec handle(String.t(), term()) :: keyword()
  def handle("ask", _value), do: [confirm_open: true]

  def handle("answer", value) do
    snackbar = if value == "delete", do: [snackbar: :undo], else: []
    [last_result: value, confirm_open: false] ++ snackbar
  end

  def handle("close_confirm", _value), do: [confirm_open: false, last_result: "dismissed"]
  def handle("more", _value), do: [sheet_open: true]
  def handle("close_sheet", _value), do: [sheet_open: false]
  def handle("rename", _value), do: [sheet_open: false, last_result: "rename"]
  def handle("undo", _value), do: [snackbar: :none, last_result: "undone"]
  def handle("close_snackbar", _value), do: [snackbar: :none]
  def handle("hide_hint", _value), do: [hint_open: false]

  defmodule Overlays do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :overlays, title: "Files"

    alias LiveViewNativeTest.UI.OverlayScreens

    @impl true
    def mount(_params, screen), do: {:ok, assign(screen, OverlayScreens.initial())}

    @impl true
    def render(assigns), do: OverlayScreens.tree(assigns)

    @impl true
    def handle_event(name, event, screen),
      do: {:noreply, assign(screen, OverlayScreens.handle(name, event.value))}
  end
end
