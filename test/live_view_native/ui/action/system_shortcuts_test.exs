defmodule LiveViewNative.UI.Action.SystemShortcutsTest do
  # R-064 (docs/adr/R-064.md, D2): the hotkeys that the OS or a screen reader
  # owns on each desktop platform.
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.Action.{Hotkey, SystemShortcuts}

  doctest SystemShortcuts

  defp hk(string), do: Hotkey.parse!(string)

  @desktop [:linux, :windows, :macos]

  test "the ticket's examples are reserved, with their owner" do
    for {input, platform, owner} <- [
          {"Alt+F4", :windows, :system},
          {"Cmd+Tab", :macos, :system},
          {"Ctrl+Option+A", :macos, :screen_reader},
          {"Super+E", :linux, :system},
          {"Super+Alt+S", :linux, :screen_reader},
          {"Ctrl+Alt+N", :windows, :screen_reader},
          {"F10", :linux, :system}
        ] do
      assert SystemShortcuts.reserved?(hk(input), platform), "#{input} on #{platform}"
      assert SystemShortcuts.owner(hk(input), platform) == owner, "#{input} on #{platform}"
    end
  end

  test "Ctrl+S is free on every desktop platform" do
    for platform <- @desktop do
      refute SystemShortcuts.reserved?(hk("Ctrl+S"), platform)
      assert SystemShortcuts.owner(hk("Ctrl+S"), platform) == nil
    end
  end

  test "every key the ticket lists is reserved" do
    windows =
      ~w(F10 Shift+F10 Alt+F4 Alt+Tab Alt+Space Alt+Escape Ctrl+Escape Ctrl+Alt+Delete Win+E Win+D
         Win+Shift+S Insert+F7 Ctrl+Alt+N Ctrl+Win+Enter Alt+Shift+Tab Ctrl+Shift+Escape)

    linux =
      ~w(F10 Shift+F10 Super+A Super+Shift+Q Alt+F2 Alt+Tab Alt+F4 Ctrl+Alt+T Ctrl+Alt+Delete
         Super+Alt+S Insert+H Alt+Shift+Tab)

    macos =
      ~w(Cmd+Q Cmd+Tab Cmd+Space Cmd+H Cmd+M Cmd+Option+Escape Cmd+F5 Ctrl+Option+Space
         Ctrl+Option+Shift+ArrowDown Ctrl+F2 Ctrl+F3 Ctrl+F4 Ctrl+F5 Ctrl+F6 Ctrl+F7 Ctrl+F8
         Cmd+Shift+Tab)

    for {platform, keys} <- [windows: windows, linux: linux, macos: macos], key <- keys do
      # "Insert+F7" means the Insert key as a modifier; a hotkey has one key,
      # so the rule is "any hotkey whose key is Insert".
      hotkey = if key =~ "Insert+", do: hk("Insert"), else: hk(key)
      assert SystemShortcuts.reserved?(hotkey, platform), "#{key} on #{platform}"
    end
  end

  test "screen reader entries win over the broad system pattern" do
    assert SystemShortcuts.owner(hk("Super+Alt+S"), :linux) == :screen_reader
    assert SystemShortcuts.owner(hk("Super+Alt+T"), :linux) == :system
    assert SystemShortcuts.owner(hk("Ctrl+Win+Enter"), :windows) == :screen_reader
    assert SystemShortcuts.owner(hk("Ctrl+Insert"), :windows) == :screen_reader
    assert SystemShortcuts.owner(hk("Cmd+F5"), :macos) == :screen_reader
  end

  test "Cmd+Q is reserved on macOS except for the action :quit" do
    assert SystemShortcuts.reserved?(hk("Cmd+Q"), :macos)
    assert SystemShortcuts.reserved?(hk("Cmd+Q"), :macos, action: :queue)
    refute SystemShortcuts.reserved?(hk("Cmd+Q"), :macos, action: :quit)
    assert SystemShortcuts.owner(hk("Cmd+Q"), :macos, action: :quit) == nil
  end

  test "keys are reserved only on the platform that owns them" do
    refute SystemShortcuts.reserved?(hk("Alt+F4"), :macos)
    refute SystemShortcuts.reserved?(hk("Ctrl+Option+A"), :windows)
    refute SystemShortcuts.reserved?(hk("Ctrl+Option+A"), :linux)
    # Cmd is Super on Linux, which belongs to the desktop for every key.
    assert SystemShortcuts.reserved?(hk("Cmd+Q"), :linux)
    refute SystemShortcuts.reserved?(hk("F10"), :macos)
    refute SystemShortcuts.reserved?(hk("Ctrl+F2"), :windows)
    refute SystemShortcuts.reserved?(hk("Ctrl+F9"), :macos)
  end

  test "there are no entries for :web, :ios and :android" do
    for platform <- [:web, :ios, :android] do
      assert SystemShortcuts.entries(platform) == []
      refute SystemShortcuts.reserved?(hk("Alt+F4"), platform)
    end

    for platform <- @desktop do
      entries = SystemShortcuts.entries(platform)
      assert entries != []

      for entry <- entries do
        assert entry.owner in [:system, :screen_reader]
        assert is_binary(entry.note) and entry.note != ""
      end
    end
  end

  test "R-043 Alt+ArrowUp and Alt+ArrowDown, the counter's hotkeys, are free on :windows (2.1.4)" do
    for input <- ["Alt+ArrowUp", "Alt+ArrowDown"] do
      refute SystemShortcuts.reserved?(hk(input), :windows)
    end
  end

  test "an unresolved hotkey raises" do
    assert_raise ArgumentError, ~r/resolve/, fn ->
      SystemShortcuts.reserved?(hk("Mod+Q"), :macos)
    end
  end

  test "Ctrl+Tab and Ctrl+Shift+Tab are GTK focus keys on :linux only (2.1.1, 2.1.2)" do
    for input <- ["Ctrl+Tab", "Ctrl+Shift+Tab"] do
      assert SystemShortcuts.owner(hk(input), :linux) == :system
      refute SystemShortcuts.reserved?(hk(input), :windows)
      refute SystemShortcuts.reserved?(hk(input), :macos)
    end

    # Mod+Tab: no hint on the page and no menu shortcut on Linux, both on
    # Windows, so the page and the native menu never disagree.
    {:ok, keymap} =
      LiveViewNative.UI.Action.Keymap.new([
        LiveViewNative.UI.Action.new!(id: :next, label: "Next", hotkeys: %{default: "Mod+Tab"})
      ])

    assert LiveViewNative.UI.Action.Keymap.hotkey(keymap, :next, :linux) == nil
    assert LiveViewNative.UI.Action.Keymap.hotkey(keymap, :next, :windows) == hk("Ctrl+Tab")
  end

  test "Tab, Shift+Tab, Enter and Space with no other modifier stay R-060 reserved keys" do
    for key <- ["Tab", "Shift+Tab", "Enter", "Space"] do
      assert {:error, %{reason: :reserved_key}} = Hotkey.parse(key)
    end
  end
end
