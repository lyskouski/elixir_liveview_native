defmodule LiveViewNativeTest.UI.DisplayScreens do
  @moduledoc false
  # Test-only widget data for the display widgets (docs/adr/R-032.md). Only
  # widget data: the tree is shown by `DisplayAppLive`, an App mounted with
  # `live_isolated/3`.
  #
  # The page:
  #
  #   * `Card#account` ("Account") holds `ListView#settings` with a static
  #     `ListTile#wifi`, the pressable `ListTile#bt` (subtitle, `selected`
  #     from `:bt_selected`, action `toggle_bt`, Alt+B), the disabled
  #     pressable `ListTile#nfc` and `ListTile#ada` with a decorative
  #     `Avatar`; then a decorative and a plain `Divider`.
  #   * `Wrap#tags` holds the static `Chip#beta`, the toggle `Chip#py`
  #     (`selected` from `:py_selected`, action `tag_py`, the single key P)
  #     and `Chip#ex` with a remove button (`remove_tag`, Alt+X).
  #     `:chip_disabled` disables `Chip#py` and `Chip#ex`.
  #   * `Badge#mail-badge` marks `IconButton#mail` with `:count`.
  #   * three `Avatar`s: a picture, initials and a decorative one.
  #   * `LinearProgress#upload` with `:upload` (`nil` for indeterminate) and
  #     the indeterminate `CircularProgress#spin`.

  alias LiveViewNative.UI.{Action, Widget}
  alias LiveViewNative.UI.Action.Keymap

  @doc false
  @spec initial() :: keyword()
  def initial do
    [
      bt_selected: true,
      py_selected: false,
      chip_disabled: false,
      count: 3,
      upload: 40,
      last: "none"
    ]
  end

  @doc false
  @spec default_keymap() :: Keymap.t()
  def default_keymap do
    {:ok, keymap} =
      Keymap.new([
        Action.new!(id: :toggle_bt, label: "Bluetooth", hotkeys: %{web: "Alt+B"}),
        Action.new!(id: :tag_py, label: "Python tag", hotkeys: %{web: "P"}),
        Action.new!(id: :remove_tag, label: "Remove tag", hotkeys: %{web: "Alt+X"})
      ])

    keymap
  end

  @doc false
  @spec tree(map()) :: Widget.t()
  def tree(assigns) do
    Widget.new("Column", [id: "page"], [
      Widget.new("Text", [id: "last"], [assigns.last]),
      Widget.new("Card", [id: "account", label: "Account"], [
        Widget.new("ListView", [id: "settings", label: "Settings"], [
          Widget.new("ListTile",
            id: "wifi",
            title: "Wi-Fi",
            subtitle: "Connected",
            trailing_text: "2 networks",
            leading_icon: "settings"
          ),
          Widget.new("ListTile",
            id: "bt",
            title: "Bluetooth",
            subtitle: "On",
            selected: assigns.bt_selected,
            action: "toggle_bt",
            events: [on_press: "toggle_bt"]
          ),
          Widget.new("ListTile",
            id: "nfc",
            title: "NFC",
            disabled: true,
            events: [on_press: "nfc"]
          ),
          Widget.new("ListTile", [id: "ada", title: "Ada Lovelace", subtitle: "Owner"], [
            Widget.new("Avatar", initials: "AL", decorative: true)
          ])
        ]),
        Widget.new("Divider", id: "rule-deco", decorative: true),
        Widget.new("Divider", id: "rule")
      ]),
      Widget.new("Wrap", [id: "tags"], [
        Widget.new("Chip", id: "beta", label: "Beta"),
        Widget.new("Chip",
          id: "py",
          label: "Python",
          selected: assigns.py_selected,
          disabled: assigns.chip_disabled,
          action: "tag_py",
          events: [on_press: "toggle_tag"]
        ),
        Widget.new("Chip",
          id: "ex",
          label: "Elixir",
          icon: "star",
          disabled: assigns.chip_disabled,
          delete_label: "Remove Elixir",
          delete_action: "remove_tag",
          events: [on_delete: "remove_tag"]
        )
      ]),
      Widget.new(
        "Badge",
        [id: "mail-badge", label: "#{assigns.count} unread messages", count: assigns.count],
        [
          Widget.new("IconButton",
            id: "mail",
            icon: "mail",
            label: "Mail",
            events: [on_press: "mail"]
          )
        ]
      ),
      Widget.new("Avatar", id: "pic", url: "https://example.com/ada.png", label: "Ada Lovelace"),
      Widget.new("Avatar", id: "ini", initials: "GH", label: "Grace Hopper"),
      Widget.new("Avatar", id: "deco", decorative: true),
      Widget.new("LinearProgress",
        id: "upload",
        label: "Uploading",
        value: assigns.upload,
        value_text: if(assigns.upload, do: "#{assigns.upload} %")
      ),
      Widget.new("CircularProgress", id: "spin", label: "Saving")
    ])
  end

  @doc false
  # The assigns an event changes.
  @spec handle(String.t(), map()) :: keyword()
  def handle("toggle_bt", assigns), do: [bt_selected: not assigns.bt_selected, last: "bt"]
  def handle("toggle_tag", assigns), do: [py_selected: not assigns.py_selected, last: "py"]
  def handle("remove_tag", _assigns), do: [last: "removed"]
  def handle("mail", _assigns), do: [count: 0, last: "mail"]
  def handle("nfc", _assigns), do: [last: "nfc"]
end
