defmodule LiveViewNative.UI.Action.SystemShortcuts do
  @moduledoc """
  The hotkeys that the operating system or a screen reader owns on each
  desktop platform, as data (`docs/adr/R-064.md`, D2).

  An app hotkey must never take one of these keys. Taking a system key such
  as `Alt+F4` or `Cmd+Tab` either does nothing (the OS sees the key first)
  or takes a basic function away from the user. Taking a screen reader key
  such as NVDA's `Insert+…` or VoiceOver's `Ctrl+Option+…` cuts screen
  reader users off from their tools (WCAG 2.1.1, 2.1.4).

  `LiveViewNative.UI.Action.Keymap` uses this list: on a platform where a
  hotkey is reserved, the keymap treats it as turned off, `Keymap.remap/4`
  refuses it with `:system_shortcut`, and `Keymap.system_conflicts/1` and
  `LiveViewNative.UI.Test.assert_accessible/1` report it. Declaring one is
  not an error, because a `:default` hotkey is legal on other platforms.

  ## The list

  Entries are checked in order and the first match wins, so a specific
  screen reader key comes before a broad system pattern (`Super+Alt+S` is
  Orca's, although every other `Super+…` belongs to the desktop).

  | Platform | Screen reader (`:screen_reader`) | System (`:system`) |
  |---|---|---|
  | `:windows` | Narrator `Ctrl+Win+Enter`; NVDA `Ctrl+Alt+N`; any hotkey whose key is `Insert` (the NVDA key) | `Alt+F4`, `Alt+Tab`, `Alt+Shift+Tab`, `Alt+Space`, `Alt+Escape`, `Ctrl+Escape`, `Ctrl+Shift+Escape`, `Ctrl+Alt+Delete`, `F10`, `Shift+F10`, every `Win+…` |
  | `:linux` | Orca `Super+Alt+S`; any hotkey whose key is `Insert` (the Orca key) | `Alt+F2`, `Alt+F4`, `Alt+Tab`, `Alt+Shift+Tab`, `Ctrl+Alt+T`, `Ctrl+Alt+Delete`, `Ctrl+Tab`, `Ctrl+Shift+Tab`, `F10`, `Shift+F10`, every `Super+…` |
  | `:macos` | VoiceOver `Cmd+F5`; every `Ctrl+Option+…` (VoiceOver keys) | `Cmd+Q` (except for the action `:quit`), `Cmd+Tab`, `Cmd+Shift+Tab`, `Cmd+Space`, `Cmd+H`, `Cmd+M`, `Cmd+Option+Escape`, `Ctrl+F2` … `Ctrl+F8` |

  `:web`, `:ios` and `:android` have no entries: a browser page cannot know
  the OS, and mobile hotkeys are R-065.

  Assumptions recorded in the ADR:

    * `Insert` cannot be named as a modifier, because a hotkey has one key,
      so every hotkey whose key is `Insert` is reserved on Windows and
      Linux. This also keeps `Ctrl+Insert` and `Shift+Insert` (copy and
      paste) away from apps.
    * On macOS `Cmd+Q` always quits the app, so only an action with the id
      `:quit` may use it.
    * On Linux `Ctrl+Tab` and `Ctrl+Shift+Tab` move keyboard focus out of a
      GTK widget that uses Tab itself (2.1.1, 2.1.2), and GTK refuses
      `Ctrl+Tab` as a menu accelerator. If they were left free, the page
      would show a hint that the native menu cannot draw.
    * The list covers GNOME, KDE, Windows, NVDA, Narrator, Orca and
      VoiceOver defaults, not every screen reader or custom binding. Users
      with other bindings can remap any hotkey.

  ## Accessibility

  This module renders nothing. It exists for WCAG 2.1.1 and 2.1.4: keys of
  the OS and of assistive technology stay with them, and `F10` /
  `Shift+F10` on Linux and Windows and `Ctrl+F2` on macOS keep the menu bar
  and the context menu reachable from the keyboard (2.1.1, 2.1.2).

  ## Examples

      iex> alias LiveViewNative.UI.Action.{Hotkey, SystemShortcuts}
      iex> SystemShortcuts.reserved?(Hotkey.parse!("Alt+F4"), :windows)
      true
      iex> SystemShortcuts.owner(Hotkey.parse!("Ctrl+Option+A"), :macos)
      :screen_reader
      iex> SystemShortcuts.reserved?(Hotkey.parse!("Ctrl+S"), :linux)
      false
  """

  alias LiveViewNative.UI.Action
  alias LiveViewNative.UI.Action.Hotkey

  @typedoc "Who owns a reserved hotkey."
  @type owner :: :system | :screen_reader

  @typedoc """
  How an entry matches a resolved hotkey:

    * `{:exact, modifiers, key}`: exactly these modifiers and this key;
    * `{:with_modifiers, modifiers}`: these modifiers are present, others
      are allowed, any key;
    * `{:key, key}`: this key, with any modifiers.
  """
  @type rule ::
          {:exact, [Hotkey.modifier()], String.t()}
          | {:with_modifiers, [Hotkey.modifier()]}
          | {:key, String.t()}

  @typedoc """
  One reserved hotkey or pattern. `note` names what uses it, for messages.
  `except_action` is an action id that may use it anyway, or `nil`.
  """
  @type entry :: %{rule: rule(), owner: owner(), note: String.t(), except_action: atom() | nil}

  @f10 [
    {{:exact, [], "F10"}, :system, "opens the menu bar"},
    {{:exact, [:shift], "F10"}, :system, "opens the context menu"}
  ]

  @windows [
             {{:exact, [:ctrl, :meta], "Enter"}, :screen_reader, "turns Narrator on and off"},
             {{:exact, [:ctrl, :alt], "N"}, :screen_reader, "starts NVDA"},
             {{:key, "Insert"}, :screen_reader, "Insert is the NVDA key"},
             {{:exact, [:alt], "F4"}, :system, "closes the window"},
             {{:exact, [:alt], "Tab"}, :system, "switches windows"},
             {{:exact, [:alt, :shift], "Tab"}, :system, "switches windows"},
             {{:exact, [:alt], "Space"}, :system, "opens the window menu"},
             {{:exact, [:alt], "Escape"}, :system, "switches windows"},
             {{:exact, [:ctrl], "Escape"}, :system, "opens the Start menu"},
             {{:exact, [:ctrl, :shift], "Escape"}, :system, "opens the Task Manager"},
             {{:exact, [:ctrl, :alt], "Delete"}, :system, "opens the security screen"}
           ] ++
             @f10 ++
             [{{:with_modifiers, [:meta]}, :system, "Win shortcuts belong to Windows"}]

  @linux [
           {{:exact, [:alt, :meta], "S"}, :screen_reader, "turns Orca on and off"},
           {{:key, "Insert"}, :screen_reader, "Insert is the Orca key"},
           {{:exact, [:alt], "F2"}, :system, "runs a command"},
           {{:exact, [:alt], "F4"}, :system, "closes the window"},
           {{:exact, [:alt], "Tab"}, :system, "switches windows"},
           {{:exact, [:alt, :shift], "Tab"}, :system, "switches windows"},
           {{:exact, [:ctrl, :alt], "T"}, :system, "opens a terminal"},
           {{:exact, [:ctrl, :alt], "Delete"}, :system, "logs out"},
           {{:exact, [:ctrl], "Tab"}, :system, "moves focus out of a widget that uses Tab (GTK)"},
           {{:exact, [:ctrl, :shift], "Tab"}, :system,
            "moves focus out of a widget that uses Tab (GTK)"}
         ] ++
           @f10 ++
           [{{:with_modifiers, [:meta]}, :system, "Super shortcuts belong to the desktop"}]

  @macos [
           {{:exact, [:meta], "F5"}, :screen_reader, "turns VoiceOver on and off"},
           {{:with_modifiers, [:ctrl, :alt]}, :screen_reader, "Ctrl+Option is the VoiceOver key"},
           {{:exact, [:meta], "Q"}, :system, "quits the app", :quit},
           {{:exact, [:meta], "Tab"}, :system, "switches apps"},
           {{:exact, [:shift, :meta], "Tab"}, :system, "switches apps"},
           {{:exact, [:meta], "Space"}, :system, "opens Spotlight"},
           {{:exact, [:meta], "H"}, :system, "hides the app"},
           {{:exact, [:meta], "M"}, :system, "minimizes the window"},
           {{:exact, [:alt, :meta], "Escape"}, :system, "opens Force Quit"}
         ] ++
           for(
             n <- 2..8,
             do:
               {{:exact, [:ctrl], "F#{n}"}, :system, "moves keyboard focus (keyboard navigation)"}
           )

  @entries %{windows: @windows, linux: @linux, macos: @macos}

  @doc """
  Returns the reserved entries of `platform`, in match order. `[]` for
  `:web`, `:ios` and `:android`.
  """
  @spec entries(Action.platform()) :: [entry()]
  def entries(platform) do
    @entries
    |> Map.get(platform, [])
    |> Enum.map(fn
      {rule, owner, note} ->
        %{rule: rule, owner: owner, note: note, except_action: nil}

      {rule, owner, note, except} ->
        %{rule: rule, owner: owner, note: note, except_action: except}
    end)
  end

  @doc """
  Returns `true` when `hotkey` is reserved on `platform`.

  `hotkey` must be resolved (`LiveViewNative.UI.Action.Hotkey.resolve/2`);
  an unresolved one raises `ArgumentError`. The only option is `action:`,
  the id of the action that wants the hotkey; it lets the action `:quit`
  use `Cmd+Q` on macOS.
  """
  @spec reserved?(Hotkey.t(), Action.platform(), keyword()) :: boolean()
  def reserved?(%Hotkey{} = hotkey, platform, opts \\ []),
    do: match(hotkey, platform, opts) != nil

  @doc """
  Returns who owns `hotkey` on `platform` (`:system` or `:screen_reader`),
  or `nil` when it is free. Takes the same arguments as `reserved?/3`.
  """
  @spec owner(Hotkey.t(), Action.platform(), keyword()) :: owner() | nil
  def owner(%Hotkey{} = hotkey, platform, opts \\ []) do
    case match(hotkey, platform, opts) do
      %{owner: owner} -> owner
      nil -> nil
    end
  end

  @doc """
  Returns the first entry of `platform` that reserves `hotkey`, or `nil`.
  Takes the same arguments as `reserved?/3`.
  """
  @spec match(Hotkey.t(), Action.platform(), keyword()) :: entry() | nil
  def match(%Hotkey{modifiers: modifiers, key: key} = hotkey, platform, opts \\ []) do
    unless Hotkey.resolved?(hotkey) do
      raise ArgumentError,
            "SystemShortcuts needs a resolved hotkey; resolve it for #{inspect(platform)} " <>
              "first with Hotkey.resolve/2"
    end

    action = Keyword.get(opts, :action)
    mods = Enum.sort(modifiers)

    Enum.find(entries(platform), fn entry ->
      (entry.except_action == nil or entry.except_action != action) and
        rule_matches?(entry.rule, mods, key)
    end)
  end

  @doc """
  Says who owns a reserved hotkey, in words for messages:
  `"the operating system"` or `"the screen reader"`.
  """
  @spec owner_text(owner()) :: String.t()
  def owner_text(:system), do: "the operating system"
  def owner_text(:screen_reader), do: "the screen reader"

  defp rule_matches?({:exact, rule_mods, rule_key}, mods, key),
    do: key == rule_key and Enum.sort(rule_mods) == mods

  defp rule_matches?({:with_modifiers, rule_mods}, mods, _key),
    do: Enum.all?(rule_mods, &(&1 in mods))

  defp rule_matches?({:key, rule_key}, _mods, key), do: key == rule_key
end
