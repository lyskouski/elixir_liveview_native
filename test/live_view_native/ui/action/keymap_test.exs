defmodule LiveViewNative.UI.Action.KeymapTest do
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.Action
  alias LiveViewNative.UI.Action.{Hotkey, Keymap}

  doctest Keymap

  defp hk(string), do: Hotkey.parse!(string)

  defp actions do
    [
      Action.new!(
        id: :save,
        label: "Save",
        hotkeys: %{default: "Ctrl+S", macos: "Cmd+S", ios: "Cmd+S"}
      ),
      Action.new!(id: :open, label: "Open", hotkeys: %{default: "Ctrl+O"}),
      Action.new!(id: :search, label: "Search", hotkeys: %{default: "/"}),
      Action.new!(id: :help, label: "Help")
    ]
  end

  defp keymap do
    {:ok, keymap} = Keymap.new(actions())
    keymap
  end

  defp all_hotkeys(keymap) do
    for %Action{id: id} <- actions(), platform <- Action.platforms(), into: %{} do
      {{id, platform}, Keymap.hotkey(keymap, id, platform)}
    end
  end

  describe "new/1" do
    test "builds a keymap with the declared hotkeys" do
      keymap = keymap()
      assert Keymap.hotkey(keymap, :save, :windows) == hk("Ctrl+S")
      assert Keymap.hotkey(keymap, :save, :macos) == hk("Cmd+S")
      assert Keymap.hotkey(keymap, :help, :web) == nil
      assert Keymap.overrides(keymap) == %{}
      assert Keymap.conflicts(keymap) == []
      assert Enum.map(Keymap.actions(keymap), & &1.id) == [:save, :open, :search, :help]
      assert {:ok, %Action{id: :open}} = Keymap.action(keymap, :open)
      assert Keymap.action(keymap, :nope) == :error
    end

    test "reports a conflict naming both actions and the platform" do
      a = Action.new!(id: :save, label: "Save", hotkeys: %{default: "Ctrl+S", macos: "Cmd+S"})
      b = Action.new!(id: :sort, label: "Sort", hotkeys: %{macos: "Cmd+S"})

      assert {:error, [error]} = Keymap.new([a, b])
      assert error.reason == :conflict
      assert error.action == :save
      assert error.conflicts_with == :sort
      assert error.platform == :macos
      assert error.hotkey == hk("Cmd+S")
      assert error.message =~ ":save"
      assert error.message =~ ":sort"
      assert error.message =~ ":macos"
    end

    test "a conflict of three actions gives two errors per platform" do
      make = fn id -> Action.new!(id: id, label: "#{id}", hotkeys: %{web: "Ctrl+K"}) end

      assert {:error, errors} = Keymap.new([make.(:a), make.(:b), make.(:c)])

      assert Enum.map(errors, &{&1.reason, &1.action, &1.conflicts_with, &1.platform}) == [
               {:conflict, :a, :b, :web},
               {:conflict, :a, :c, :web}
             ]
    end

    test "disabled actions still conflict, their hotkey stays assigned" do
      a = Action.new!(id: :a, label: "A", enabled: false, hotkeys: %{web: "Ctrl+K"})
      b = Action.new!(id: :b, label: "B", hotkeys: %{web: "Ctrl+K"})
      assert {:error, [%{reason: :conflict}]} = Keymap.new([a, b])
    end

    test "a repeated id gives exactly one :duplicate_action" do
      a = Action.new!(id: :save, label: "Save", hotkeys: %{default: "Ctrl+S"})
      assert {:error, [%{reason: :duplicate_action, action: :save}]} = Keymap.new([a, a])
    end

    test "rejects anything that is not a list of actions" do
      assert {:error, [%{reason: :invalid_actions}]} = Keymap.new(:nope)
      assert {:error, [%{reason: :invalid_actions}]} = Keymap.new([%{id: :save}])
      assert Keymap.new([]) == {:ok, %Keymap{}}
      assert {:error, [%{reason: :invalid_actions}]} = Keymap.new([hd(actions()) | :tail])
    end

    test "rejects a hand-built action with bad data instead of raising" do
      bad = %Action{id: :bad, label: "Bad", hotkeys: "Ctrl+S"}
      blank = %{hd(actions()) | label: "  "}

      assert {:error, [first, second]} = Keymap.new([bad, blank])
      assert %{reason: :invalid_actions, message: message} = first
      assert message =~ "element 0"
      assert %{reason: :invalid_actions} = second
    end

    test "normalizes hand-built hotkey structs so conflicts are still found" do
      a = Action.new!(id: :a, label: "A", hotkeys: %{web: "Ctrl+Shift+K"})

      b = %Action{
        id: :b,
        label: "B",
        hotkeys: %{web: %Hotkey{modifiers: [:shift, :ctrl], key: "k"}}
      }

      assert {:error, [%{reason: :conflict, action: :a, conflicts_with: :b}]} = Keymap.new([a, b])
    end
  end

  describe "remap/4" do
    test "changes one platform" do
      {:ok, keymap} = Keymap.remap(keymap(), :save, :linux, "Ctrl+Shift+S")

      assert Keymap.hotkey(keymap, :save, :linux) == hk("Ctrl+Shift+S")
      assert Keymap.hotkey(keymap, :save, :windows) == hk("Ctrl+S")
      assert Keymap.lookup(keymap, :linux, "Ctrl+Shift+S") == {:ok, :save}
      assert Keymap.lookup(keymap, :linux, "Ctrl+S") == :error
      assert Keymap.lookup(keymap, :windows, "Ctrl+S") == {:ok, :save}
    end

    test "changes every platform with :all and accepts structs" do
      {:ok, keymap} = Keymap.remap(keymap(), :save, :all, hk("Alt+S"))

      for platform <- Action.platforms() do
        assert Keymap.hotkey(keymap, :save, platform) == hk("Alt+S")
        assert Keymap.lookup(keymap, platform, hk("Alt+S")) == {:ok, :save}
        assert Keymap.lookup(keymap, platform, "Ctrl+S") == :error
        assert Keymap.lookup(keymap, platform, "Cmd+S") == :error
      end
    end

    test "refuses a hotkey used by another action and leaves the keymap unchanged" do
      keymap = keymap()

      assert {:error, error} = Keymap.remap(keymap, :save, :windows, "Ctrl+O")

      assert %{reason: :conflict, conflicts_with: :open, action: :save, platform: :windows} =
               error

      assert error.message =~ ":open"

      assert Keymap.hotkey(keymap, :save, :windows) == hk("Ctrl+S")
    end

    test "with :all reports the first conflicting platform in platform order" do
      open = Action.new!(id: :open, label: "Open", hotkeys: %{linux: "Alt+O", android: "Alt+O"})
      save = Action.new!(id: :save, label: "Save")
      {:ok, keymap} = Keymap.new([save, open])

      assert {:error, %{reason: :conflict, platform: :linux}} =
               Keymap.remap(keymap, :save, :all, "Alt+O")
    end

    test "refuses a hotkey used by a disabled action" do
      {:ok, keymap} = Keymap.set_enabled(keymap(), :open, false)

      assert {:error, %{reason: :conflict, conflicts_with: :open}} =
               Keymap.remap(keymap, :save, :web, "Ctrl+O")
    end

    test "to the hotkey it already has returns the same keymap" do
      keymap = keymap()
      assert Keymap.remap(keymap, :save, :windows, "ctrl+s") == {:ok, keymap}
    end

    test "back to the declared hotkey drops the override" do
      {:ok, changed} = Keymap.remap(keymap(), :save, :windows, "Ctrl+Shift+S")
      assert Keymap.overrides(changed) == %{save: %{windows: "Control+Shift+S"}}

      {:ok, back} = Keymap.remap(changed, :save, :windows, "Ctrl+S")
      assert Keymap.overrides(back) == %{}
      assert back == keymap()
    end

    test "reports unknown actions, unknown platforms and invalid hotkeys" do
      keymap = keymap()

      assert {:error, %{reason: :unknown_action}} = Keymap.remap(keymap, :nope, :web, "Ctrl+K")
      assert {:error, %{reason: :unknown_platform}} = Keymap.remap(keymap, :save, :mac, "Ctrl+K")

      assert {:error, %{reason: :unknown_platform}} =
               Keymap.remap(keymap, :save, :default, "Ctrl+K")

      assert {:error, %{reason: :invalid_hotkey, hotkey_reason: :reserved_key}} =
               Keymap.remap(keymap, :save, :web, "Tab")

      assert {:error, %{reason: :invalid_hotkey, message: message}} =
               Keymap.remap(keymap, :save, :web, nil)

      assert message =~ "disable/3"

      assert {:error, %{reason: :invalid_hotkey}} = Keymap.remap(keymap, :save, :web, 42)
    end

    test "a swap needs a disable first" do
      keymap = keymap()
      assert {:error, %{reason: :conflict}} = Keymap.remap(keymap, :save, :web, "Ctrl+O")

      {:ok, keymap} = Keymap.disable(keymap, :open, :web)
      {:ok, keymap} = Keymap.remap(keymap, :save, :web, "Ctrl+O")
      {:ok, keymap} = Keymap.remap(keymap, :open, :web, "Ctrl+S")

      assert Keymap.lookup(keymap, :web, "Ctrl+O") == {:ok, :save}
      assert Keymap.lookup(keymap, :web, "Ctrl+S") == {:ok, :open}
    end
  end

  describe "turning hotkeys off" do
    test "disable/3 for one platform" do
      {:ok, keymap} = Keymap.disable(keymap(), :save, :windows)

      assert Keymap.hotkey(keymap, :save, :windows) == nil
      assert Keymap.lookup(keymap, :windows, "Ctrl+S") == :error
      assert Keymap.lookup(keymap, :linux, "Ctrl+S") == {:ok, :save}
      assert Keymap.lookup(keymap, :windows, "Ctrl+O") == {:ok, :open}
    end

    test "disable/3 for :all" do
      {:ok, keymap} = Keymap.disable(keymap(), :save, :all)

      for platform <- Action.platforms() do
        assert Keymap.hotkey(keymap, :save, platform) == nil
        assert Keymap.lookup(keymap, platform, "Ctrl+S") == :error
        assert Keymap.lookup(keymap, platform, "Cmd+S") == :error
        assert Keymap.lookup(keymap, platform, "Ctrl+O") == {:ok, :open}
      end
    end

    test "disable/3 where nothing is declared stores nothing" do
      {:ok, keymap} = Keymap.disable(keymap(), :help, :all)
      assert Keymap.overrides(keymap) == %{}
    end

    test "disable/3 errors" do
      assert {:error, %{reason: :unknown_action}} = Keymap.disable(keymap(), :nope, :web)
      assert {:error, %{reason: :unknown_platform}} = Keymap.disable(keymap(), :save, :mac)
    end

    test "disable_all/1" do
      keymap = Keymap.disable_all(keymap())

      for {{_id, _platform}, hotkey} <- all_hotkeys(keymap), do: assert(hotkey == nil)

      for platform <- Action.platforms(), string <- ["Ctrl+S", "Cmd+S", "Ctrl+O", "/"] do
        assert Keymap.lookup(keymap, platform, string) == :error
      end
    end

    test "disable_all/1 also turns off remapped hotkeys on undeclared platforms" do
      {:ok, keymap} = Keymap.remap(keymap(), :help, :web, "F1")
      keymap = Keymap.disable_all(keymap)
      assert Keymap.hotkey(keymap, :help, :web) == nil
      assert Keymap.lookup(keymap, :web, "F1") == :error
    end

    test "disable_single_character/1 turns off only character key shortcuts" do
      {:ok, keymap} = Keymap.remap(keymap(), :help, :web, "Shift+/")
      keymap = Keymap.disable_single_character(keymap)

      for platform <- Action.platforms() do
        assert Keymap.hotkey(keymap, :search, platform) == nil
        assert Keymap.lookup(keymap, platform, "/") == :error
        assert Keymap.lookup(keymap, platform, "Ctrl+O") == {:ok, :open}
      end

      assert Keymap.hotkey(keymap, :help, :web) == nil
      assert Keymap.lookup(keymap, :web, "Ctrl+S") == {:ok, :save}
      assert Keymap.lookup(keymap, :macos, "Cmd+S") == {:ok, :save}

      # The user may still choose a single-character hotkey afterwards.
      assert {:ok, keymap} = Keymap.remap(keymap, :search, :web, "/")
      assert Keymap.lookup(keymap, :web, "/") == {:ok, :search}
    end
  end

  describe "reset/2 and reset_all/1" do
    test "restore the declared hotkeys" do
      original = keymap()
      {:ok, keymap} = Keymap.remap(original, :save, :all, "Alt+S")
      {:ok, keymap} = Keymap.disable(keymap, :open, :web)

      {:ok, reset} = Keymap.reset(keymap, :save)
      assert Keymap.hotkey(reset, :save, :macos) == hk("Cmd+S")
      assert Keymap.hotkey(reset, :open, :web) == nil
      {:ok, reset} = Keymap.reset(reset, :open)
      assert reset == original

      assert Keymap.reset_all(keymap) == original
      assert all_hotkeys(Keymap.reset_all(Keymap.disable_all(original))) == all_hotkeys(original)

      assert {:error, %{reason: :unknown_action}} = Keymap.reset(keymap, :nope)
    end
  end

  describe "set_enabled/3 and lookup/3" do
    test "reports a disabled action" do
      {:ok, keymap} = Keymap.set_enabled(keymap(), :save, false)
      assert Keymap.lookup(keymap, :windows, "Ctrl+S") == {:disabled, :save}
      assert Keymap.hotkey(keymap, :save, :windows) == hk("Ctrl+S")
      assert Keymap.overrides(keymap) == %{}

      {:ok, keymap} = Keymap.set_enabled(keymap, :save, true)
      assert Keymap.lookup(keymap, :windows, "Ctrl+S") == {:ok, :save}
    end

    test "set_enabled/3 errors" do
      assert {:error, %{reason: :unknown_action}} = Keymap.set_enabled(keymap(), :nope, true)
      assert {:error, %{reason: :invalid_enabled}} = Keymap.set_enabled(keymap(), :save, "no")
    end

    test "lookup/3 with structs, invalid strings and unknown platforms" do
      keymap = keymap()
      assert Keymap.lookup(keymap, :web, hk("Ctrl+S")) == {:ok, :save}
      assert Keymap.lookup(keymap, :web, "Ctrl+K") == :error
      assert Keymap.lookup(keymap, :web, "Hyper+S") == :error
      assert Keymap.lookup(keymap, :web, nil) == :error
      assert Keymap.lookup(keymap, :mac, "Ctrl+S") == :error
    end

    test "hotkey/3 for unknown ids and platforms" do
      assert Keymap.hotkey(keymap(), :nope, :web) == nil
      assert Keymap.hotkey(keymap(), :save, :default) == nil
    end
  end

  describe "conflicts/1" do
    test "is empty after any sequence of public calls" do
      {:ok, keymap} = Keymap.remap(keymap(), :save, :all, "Alt+S")
      {:ok, keymap} = Keymap.disable(keymap, :open, :linux)
      {:ok, keymap} = Keymap.remap(keymap, :help, :linux, "Ctrl+O")
      keymap = Keymap.disable_single_character(keymap)
      assert Keymap.conflicts(keymap) == []
    end

    test "lists conflicts of a hand-built keymap, sorted" do
      a = Action.new!(id: :zed, label: "Zed", hotkeys: %{default: "Ctrl+K", web: "Alt+A"})
      b = Action.new!(id: :alpha, label: "Alpha", hotkeys: %{default: "Ctrl+K", web: "Alt+A"})
      c = Action.new!(id: :mid, label: "Mid", hotkeys: %{windows: "Alt+A"})

      keymap = %Keymap{
        actions: %{zed: a, alpha: b, mid: c},
        order: [:zed, :alpha, :mid]
      }

      expected =
        [{:web, "Alt+A"}] ++
          Enum.map([:windows, :linux, :macos, :ios, :android], &{&1, "Ctrl+K"})

      expected =
        Enum.map(expected, fn {platform, string} ->
          %{platform: platform, hotkey: hk(string), actions: [:alpha, :zed]}
        end)

      assert Keymap.conflicts(keymap) == expected

      # In a hand-built conflict the first declared action wins the lookup.
      assert Keymap.lookup(keymap, :linux, "Ctrl+K") == {:ok, :zed}
    end

    test "sorts by aria text within a platform" do
      a = Action.new!(id: :a, label: "A", hotkeys: %{web: "Ctrl+Z"})
      b = Action.new!(id: :b, label: "B", hotkeys: %{web: "Ctrl+Z"})
      c = Action.new!(id: :c, label: "C", hotkeys: %{web: "Alt+B"})
      d = Action.new!(id: :d, label: "D", hotkeys: %{web: "Alt+B"})

      keymap = %Keymap{actions: %{a: a, b: b, c: c, d: d}, order: [:a, :b, :c, :d]}

      assert Enum.map(Keymap.conflicts(keymap), &Hotkey.to_aria(&1.hotkey)) == [
               "Alt+B",
               "Control+Z"
             ]
    end
  end

  describe "overrides/1 and apply_overrides/2" do
    test "round-trip through a fresh keymap" do
      {:ok, keymap} = Keymap.remap(keymap(), :save, :all, "Alt+S")
      {:ok, keymap} = Keymap.remap(keymap, :save, :macos, "Cmd+Shift+S")
      {:ok, keymap} = Keymap.disable(keymap, :open, :web)
      {:ok, keymap} = Keymap.remap(keymap, :help, :linux, "F1")

      stored = Keymap.overrides(keymap)

      assert stored == %{
               save: %{
                 web: "Alt+S",
                 windows: "Alt+S",
                 linux: "Alt+S",
                 macos: "Meta+Shift+S",
                 ios: "Alt+S",
                 android: "Alt+S"
               },
               open: %{web: :disabled},
               help: %{linux: "F1"}
             }

      {:ok, loaded} = Keymap.apply_overrides(keymap(), stored)
      assert all_hotkeys(loaded) == all_hotkeys(keymap)
      assert loaded == keymap
    end

    test "loads swapped hotkeys" do
      stored = %{save: %{web: "Ctrl+O"}, open: %{web: "Ctrl+S"}}
      {:ok, keymap} = Keymap.apply_overrides(keymap(), stored)
      assert Keymap.lookup(keymap, :web, "Ctrl+O") == {:ok, :save}
      assert Keymap.lookup(keymap, :web, "Ctrl+S") == {:ok, :open}
      assert Keymap.overrides(keymap) == %{save: %{web: "Control+O"}, open: %{web: "Control+S"}}
    end

    test "replaces earlier overrides and expands :all before specific platforms" do
      {:ok, keymap} = Keymap.remap(keymap(), :open, :web, "Alt+O")

      {:ok, keymap} =
        Keymap.apply_overrides(keymap, %{save: %{all: "Alt+S", macos: hk("Cmd+Shift+S")}})

      assert Keymap.hotkey(keymap, :open, :web) == hk("Ctrl+O")
      assert Keymap.hotkey(keymap, :save, :linux) == hk("Alt+S")
      assert Keymap.hotkey(keymap, :save, :macos) == hk("Cmd+Shift+S")
    end

    test "drops entries equal to the declared hotkey" do
      {:ok, keymap} = Keymap.apply_overrides(keymap(), %{save: %{web: "Control+S"}})
      assert Keymap.overrides(keymap) == %{}
    end

    test "returns the same errors as remap/4 and leaves the keymap unchanged" do
      keymap = keymap()

      # The conflict error is the one remap/4 gives for the same entry, whether
      # the remapped action is declared before or after the other one.
      for {id, other, string} <- [{:save, :open, "Ctrl+O"}, {:open, :save, "Ctrl+S"}] do
        assert {:error, error} = Keymap.apply_overrides(keymap, %{id => %{web: string}})
        assert %{reason: :conflict, action: ^id, conflicts_with: ^other} = error
        assert {:error, error} == Keymap.remap(keymap, id, :web, string)
      end

      assert {:error, %{reason: :unknown_action}} =
               Keymap.apply_overrides(keymap, %{nope: %{web: "Ctrl+K"}})

      assert {:error, %{reason: :unknown_platform}} =
               Keymap.apply_overrides(keymap, %{save: %{mac: "Ctrl+K"}})

      assert {:error, %{reason: :invalid_hotkey, hotkey_reason: :unknown_modifier}} =
               Keymap.apply_overrides(keymap, %{save: %{web: "Hyper+K"}})

      assert {:error, %{reason: :invalid_hotkey}} =
               Keymap.apply_overrides(keymap, %{save: %{web: nil}})

      assert {:error, %{reason: :invalid_overrides}} = Keymap.apply_overrides(keymap, [:x])
      assert {:error, %{reason: :invalid_overrides}} = Keymap.apply_overrides(keymap, %{save: 1})
    end
  end

  describe "describe/3" do
    test "gives the label, state, shown text and aria value" do
      keymap = keymap()

      assert Keymap.describe(keymap, :save, :macos) == %{
               label: "Save",
               enabled: true,
               hotkey_text: "⌘S",
               aria_keyshortcuts: "Meta+S"
             }

      assert Keymap.describe(keymap, :save, :windows) == %{
               label: "Save",
               enabled: true,
               hotkey_text: "Ctrl+S",
               aria_keyshortcuts: "Control+S"
             }

      {:ok, disabled} = Keymap.disable(keymap, :save, :macos)

      assert Keymap.describe(disabled, :save, :macos) == %{
               label: "Save",
               enabled: true,
               hotkey_text: nil,
               aria_keyshortcuts: nil
             }
    end

    test "follows remapping and the enabled state" do
      {:ok, keymap} = Keymap.remap(keymap(), :save, :macos, "Cmd+Shift+S")
      {:ok, keymap} = Keymap.set_enabled(keymap, :save, false)

      assert Keymap.describe(keymap, :save, :macos) == %{
               label: "Save",
               enabled: false,
               hotkey_text: "⇧⌘S",
               aria_keyshortcuts: "Meta+Shift+S"
             }
    end

    test "returns nil for unknown actions and platforms" do
      assert Keymap.describe(keymap(), :nope, :web) == nil
      assert Keymap.describe(keymap(), :save, :default) == nil
    end
  end

  # R-064 (docs/adr/R-064.md, D3).
  describe "Mod hotkeys per platform (R-064)" do
    defp mod_keymap(extra \\ []) do
      {:ok, keymap} =
        Keymap.new([Action.new!(id: :save, label: "Save", hotkeys: %{default: "Mod+S"}) | extra])

      keymap
    end

    test "describe/3 shows and exposes the platform's modifier (2.1.4 shown and exposed)" do
      km = mod_keymap()

      assert %{hotkey_text: "⌘S", aria_keyshortcuts: "Meta+S"} =
               Keymap.describe(km, :save, :macos)

      assert %{hotkey_text: "⌘S", aria_keyshortcuts: "Meta+S"} = Keymap.describe(km, :save, :ios)

      for platform <- [:windows, :linux, :web, :android] do
        assert %{hotkey_text: "Ctrl+S", aria_keyshortcuts: "Control+S"} =
                 Keymap.describe(km, :save, platform)
      end
    end

    test "an explicit Ctrl stays Control on macOS" do
      {:ok, km} =
        Keymap.new([Action.new!(id: :save, label: "Save", hotkeys: %{default: "Ctrl+S"})])

      assert %{hotkey_text: "⌃S", aria_keyshortcuts: "Control+S"} =
               Keymap.describe(km, :save, :macos)
    end

    test "hotkey/3 and lookup/3 work on resolved hotkeys" do
      km = mod_keymap()

      assert Keymap.hotkey(km, :save, :macos) == hk("Cmd+S")
      assert Keymap.hotkey(km, :save, :linux) == hk("Ctrl+S")
      assert Keymap.lookup(km, :linux, "Control+S") == {:ok, :save}
      assert Keymap.lookup(km, :linux, "Mod+S") == {:ok, :save}
      assert Keymap.lookup(km, :macos, "Meta+S") == {:ok, :save}
      assert Keymap.lookup(km, :macos, "Control+S") == :error
      assert Keymap.lookup(km, :linux, "Mod+Ctrl+S") == :error
    end

    test "conflicts compare resolved hotkeys: Mod+S and Cmd+S clash only on macOS" do
      store = Action.new!(id: :store, label: "Store", hotkeys: %{macos: "Cmd+S"})

      assert {:error, [%{reason: :conflict, platform: :macos, conflicts_with: :store}]} =
               Keymap.new([
                 Action.new!(id: :save, label: "Save", hotkeys: %{default: "Mod+S"}),
                 store
               ])

      # Win+S on Linux is not Ctrl+S, so no clash there.
      linux_store = Action.new!(id: :store, label: "Store", hotkeys: %{linux: "Ctrl+Shift+S"})
      km = mod_keymap([linux_store])
      assert Keymap.conflicts(km) == []

      assert {:error, %{reason: :conflict, platform: :linux, conflicts_with: :save}} =
               Keymap.remap(km, :store, :linux, "Mod+S")
    end

    test "overrides/1 never contains Mod, and apply_overrides/2 accepts it" do
      km = mod_keymap()
      {:ok, km} = Keymap.remap(km, :save, :all, "Mod+Shift+S")

      overrides = Keymap.overrides(km)
      refute inspect(overrides) =~ "Mod"
      assert overrides.save.macos == "Meta+Shift+S"
      assert overrides.save.linux == "Control+Shift+S"

      assert {:ok, loaded} = Keymap.apply_overrides(mod_keymap(), %{save: %{all: "Mod+Shift+S"}})
      assert loaded == km
      assert Keymap.describe(loaded, :save, :macos).hotkey_text == "⇧⌘S"
      assert Keymap.describe(loaded, :save, :windows).hotkey_text == "Ctrl+Shift+S"
      refute inspect(Keymap.overrides(loaded)) =~ "Mod"
    end

    test "remap/4 with Mod+Ctrl on a platform where it clashes is :invalid_hotkey" do
      km = mod_keymap()

      assert {:error,
              %{reason: :invalid_hotkey, hotkey_reason: :duplicate_modifier, platform: :web}} =
               Keymap.remap(km, :save, :all, "Mod+Ctrl+S")

      assert {:ok, km2} = Keymap.remap(km, :save, :macos, "Mod+Ctrl+S")
      assert Keymap.hotkey(km2, :save, :macos) == hk("Ctrl+Cmd+S")
    end
  end

  describe "system and screen reader shortcuts (R-064, 2.1.4, 2.1.1)" do
    test "remap/4 refuses Alt+F4 on :windows and leaves the keymap unchanged" do
      km = mod_keymap_with_save()

      assert {:error, error} = Keymap.remap(km, :save, :windows, "Alt+F4")

      assert %{
               reason: :system_shortcut,
               owner: :system,
               platform: :windows,
               action: :save,
               hotkey: hotkey,
               message: message
             } = error

      assert hotkey == hk("Alt+F4")
      assert message =~ "Alt+F4" and message =~ ":windows" and message =~ "operating system"
      assert Keymap.remap(km, :save, :windows, "Alt+F4") |> elem(0) == :error
      assert Keymap.hotkey(km, :save, :windows) == hk("Ctrl+S")
    end

    test "remap/4 with :all names the first platform in Action.platforms/0 order" do
      km = mod_keymap_with_save()

      # Win+E is reserved too, and :windows comes before :linux (ADR departure).
      assert {:error, %{reason: :system_shortcut, platform: :windows, owner: :system}} =
               Keymap.remap(km, :save, :all, "Super+E")

      # Ctrl+Alt+T is reserved only on Linux before macOS in the order.
      assert {:error, %{reason: :system_shortcut, platform: :linux}} =
               Keymap.remap(km, :save, :all, "Ctrl+Alt+T")

      assert {:error, %{reason: :system_shortcut, platform: :macos, owner: :screen_reader}} =
               Keymap.remap(km, :save, :all, "Ctrl+Option+A")

      assert Keymap.overrides(km) == %{}
    end

    test "apply_overrides/2 refuses a reserved hotkey with :system_shortcut" do
      km = mod_keymap_with_save()

      assert {:error, %{reason: :system_shortcut, platform: :macos, owner: :screen_reader}} =
               Keymap.apply_overrides(km, %{save: %{macos: "Ctrl+Option+S"}})
    end

    test "a declared reserved hotkey is accepted but off on that platform and listed by system_conflicts/1" do
      vo = Action.new!(id: :speak, label: "Speak", hotkeys: %{default: "Ctrl+Option+A"})
      assert {:ok, km} = Keymap.new([vo])

      assert Keymap.hotkey(km, :speak, :macos) == nil
      assert Keymap.describe(km, :speak, :macos).hotkey_text == nil
      assert Keymap.describe(km, :speak, :macos).aria_keyshortcuts == nil
      assert Keymap.lookup(km, :macos, "Control+Alt+A") == :error

      assert Keymap.hotkey(km, :speak, :windows) == hk("Ctrl+Alt+A")
      assert Keymap.lookup(km, :windows, "Control+Alt+A") == {:ok, :speak}

      assert Keymap.system_conflicts(km) == [
               %{
                 action: :speak,
                 platform: :macos,
                 owner: :screen_reader,
                 hotkey: hk("Ctrl+Alt+A")
               }
             ]
    end

    test "two actions on one reserved hotkey do not conflict where it is off" do
      a = Action.new!(id: :a, label: "A", hotkeys: %{macos: "Cmd+Tab"})
      b = Action.new!(id: :b, label: "B", hotkeys: %{macos: "Cmd+Tab"})
      assert {:ok, km} = Keymap.new([a, b])
      assert Keymap.conflicts(km) == []
      assert [%{action: :a}, %{action: :b}] = Keymap.system_conflicts(km)
    end

    test "Cmd+Q on macOS is allowed only for the action :quit" do
      quit = Action.new!(id: :quit, label: "Quit", hotkeys: %{default: "Mod+Q"})
      other = Action.new!(id: :queue, label: "Queue", hotkeys: %{default: "Mod+Q"})

      {:ok, km} = Keymap.new([quit])
      assert Keymap.hotkey(km, :quit, :macos) == hk("Cmd+Q")
      assert Keymap.system_conflicts(km) == []

      {:ok, km} = Keymap.new([other])
      assert Keymap.hotkey(km, :queue, :macos) == nil
      assert Keymap.hotkey(km, :queue, :linux) == hk("Ctrl+Q")
      assert [%{action: :queue, platform: :macos, owner: :system}] = Keymap.system_conflicts(km)

      {:ok, km} = Keymap.new([Action.new!(id: :queue, label: "Queue")])
      assert {:error, %{reason: :system_shortcut}} = Keymap.remap(km, :queue, :macos, "Cmd+Q")

      {:ok, km} = Keymap.new([Action.new!(id: :quit, label: "Quit")])
      assert {:ok, _} = Keymap.remap(km, :quit, :macos, "Cmd+Q")
    end

    test "F10 and Shift+F10 are never effective on :linux and :windows, so the menu bar stays reachable" do
      menu = Action.new!(id: :menu, label: "Menu", hotkeys: %{default: "F10"})
      ctx = Action.new!(id: :ctx, label: "Context", hotkeys: %{default: "Shift+F10"})
      {:ok, km} = Keymap.new([menu, ctx])

      for platform <- [:linux, :windows], id <- [:menu, :ctx] do
        assert Keymap.hotkey(km, id, platform) == nil
        assert {:error, %{reason: :system_shortcut}} = Keymap.remap(km, :ctx, platform, "F10")
      end

      assert Keymap.hotkey(km, :menu, :macos) == hk("F10")
    end

    test "Tab, Shift+Tab, Enter and Space can never be a hotkey (R-060 reserved keys)" do
      km = mod_keymap_with_save()

      for key <- ["Tab", "Shift+Tab", "Enter", "Space"] do
        assert {:error, %{reason: :invalid_hotkey, hotkey_reason: :reserved_key}} =
                 Keymap.remap(km, :save, :all, key)
      end
    end

    defp mod_keymap_with_save do
      {:ok, km} =
        Keymap.new([Action.new!(id: :save, label: "Save", hotkeys: %{default: "Mod+S"})])

      km
    end
  end
end
