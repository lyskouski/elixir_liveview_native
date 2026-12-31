defmodule LiveViewNative.UI.Action.HotkeyTest do
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.Action.Hotkey

  doctest Hotkey

  @platforms [:web, :windows, :linux, :macos, :ios, :android]

  defp reason(input) do
    {:error, %{reason: reason, message: message, input: ^input}} = Hotkey.parse(input)
    assert is_binary(message) and message != ""
    reason
  end

  describe "parse/1" do
    test "normalizes order and case" do
      expected = {:ok, %Hotkey{modifiers: [:ctrl, :shift], key: "S"}}
      assert Hotkey.parse("shift+ctrl+s") == Hotkey.parse("Ctrl+Shift+S")
      assert Hotkey.parse("shift+ctrl+s") == expected
      assert Hotkey.parse("  Shift + CTRL + s  ") == expected
    end

    test "stores modifiers in the fixed order ctrl, alt, shift, meta" do
      assert {:ok, %Hotkey{modifiers: [:ctrl, :alt, :shift, :meta], key: "K"}} =
               Hotkey.parse("Meta+Shift+Alt+Ctrl+K")

      assert {:ok, %Hotkey{modifiers: [:shift, :meta], key: "Z"}} = Hotkey.parse("Cmd+Shift+Z")
    end

    test "every modifier alias parses to its modifier, in any case" do
      aliases = [
        {"Ctrl", :ctrl},
        {"Control", :ctrl},
        {"Alt", :alt},
        {"Option", :alt},
        {"Opt", :alt},
        {"Shift", :shift},
        {"Cmd", :meta},
        {"Command", :meta},
        {"Meta", :meta},
        {"Super", :meta},
        {"Win", :meta}
      ]

      for {name, modifier} <- aliases,
          variant <- [name, String.upcase(name), String.downcase(name)] do
        assert {:ok, %Hotkey{modifiers: [^modifier], key: "S"}} = Hotkey.parse(variant <> "+S"),
               "#{variant} should parse to #{inspect(modifier)}"
      end
    end

    test "returns each error reason" do
      assert reason("") == :empty
      assert reason("   ") == :empty
      assert reason("Ctrl+Foo") == :unknown_key
      assert reason("Hyper+S") == :unknown_modifier
      assert reason("Ctrl+Shift") == :missing_key
      assert reason("Ctrl+S+D") == :multiple_keys
      assert reason("Ctrl+Control+S") == :duplicate_modifier
      assert reason("Cmd+Win+S") == :duplicate_modifier
      assert reason("Ctrl+") == :unknown_key
      assert reason("Ctrl++S") == :unknown_key
      assert reason(nil) == :not_a_string
      assert reason(<<255>>) == :not_a_string
    end

    test "reserves Tab, Shift+Tab, Enter and Space without other modifiers" do
      for input <- ["Tab", "Shift+Tab", "Enter", "Space", "tab", "shift+tab", "ENTER"] do
        assert reason(input) == :reserved_key, input
      end
    end

    test "allows the reserved keys with another modifier" do
      for input <- ["Ctrl+Tab", "Ctrl+Enter", "Shift+Enter", "Shift+Space", "Alt+Shift+Tab"] do
        assert {:ok, %Hotkey{}} = Hotkey.parse(input), input
      end

      assert Hotkey.parse("Ctrl+Tab") == {:ok, %Hotkey{modifiers: [:ctrl], key: "Tab"}}
      assert Hotkey.parse("Ctrl+Enter") == {:ok, %Hotkey{modifiers: [:ctrl], key: "Enter"}}
    end

    test "every key parses alone (unless reserved) and with Ctrl" do
      for key <- Hotkey.keys() do
        assert {:ok, %Hotkey{modifiers: [:ctrl], key: ^key}} = Hotkey.parse("Ctrl+" <> key)
        assert {:ok, %Hotkey{key: ^key}} = Hotkey.parse("ctrl+" <> String.downcase(key))

        if key in ["Tab", "Enter", "Space"] do
          assert reason(key) == :reserved_key
        else
          assert {:ok, %Hotkey{modifiers: [], key: ^key}} = Hotkey.parse(key)
        end
      end
    end

    test "never raises" do
      fixed = [nil, 1, 1.5, :s, [], %{}, {}, <<255>>, "+", " + ", "++", "\n", self()]

      :rand.seed(:exsss, {1, 2, 3})
      alphabet = ["Ctrl", "shift", "Cmd", "S", "Tab", "F13", "/", "+", " ", "x", "Enter", "ß"]

      random =
        for _ <- 1..500 do
          Enum.map_join(1..:rand.uniform(6), fn _ -> Enum.random(alphabet) end)
        end

      for input <- fixed ++ random do
        assert match?({:ok, %Hotkey{}}, Hotkey.parse(input)) or
                 match?({:error, %{reason: _, message: _}}, Hotkey.parse(input))
      end
    end
  end

  describe "parse!/1" do
    test "returns the hotkey or raises ArgumentError with the same message" do
      assert Hotkey.parse!("Ctrl+S") == %Hotkey{modifiers: [:ctrl], key: "S"}
      {:error, %{message: message}} = Hotkey.parse("Hyper+S")
      assert_raise ArgumentError, message, fn -> Hotkey.parse!("Hyper+S") end
    end
  end

  describe "cast/1" do
    test "accepts strings and valid structs, normalizing structs" do
      assert Hotkey.cast("Ctrl+S") == Hotkey.parse("Ctrl+S")

      assert Hotkey.cast(%Hotkey{modifiers: [:shift, :ctrl], key: "s"}) ==
               {:ok, %Hotkey{modifiers: [:ctrl, :shift], key: "S"}}
    end

    test "rejects invalid structs" do
      assert {:error, %{reason: :reserved_key}} = Hotkey.cast(%Hotkey{modifiers: [], key: "Tab"})
      assert {:error, %{reason: :unknown_key}} = Hotkey.cast(%Hotkey{modifiers: [], key: "Foo"})
      assert {:error, %{reason: :unknown_key}} = Hotkey.cast(%Hotkey{modifiers: [], key: nil})

      assert {:error, %{reason: :unknown_modifier}} =
               Hotkey.cast(%Hotkey{modifiers: [:hyper], key: "S"})

      assert {:error, %{reason: :duplicate_modifier}} =
               Hotkey.cast(%Hotkey{modifiers: [:ctrl, :ctrl], key: "S"})

      assert {:error, %{reason: :not_a_string}} = Hotkey.cast(42)
    end

    test "rejects a key that is a whole combination or padded, and never raises" do
      for key <- ["Ctrl+S", "S+D", " s", "Tab ", "", <<255>>] do
        assert {:error, %{reason: :unknown_key}} = Hotkey.cast(%Hotkey{modifiers: [], key: key}),
               inspect(key)
      end

      assert {:error, %{reason: :unknown_modifier}} =
               Hotkey.cast(%Hotkey{modifiers: [:ctrl | :shift], key: "S"})

      assert {:error, %{reason: :unknown_modifier}} =
               Hotkey.cast(%Hotkey{modifiers: :ctrl, key: "S"})
    end
  end

  describe "single_character?/1" do
    test "follows WCAG 2.1.4 character key shortcuts" do
      for input <- ["K", "Shift+K", "/", "Shift+/", "1", "`"] do
        assert Hotkey.single_character?(Hotkey.parse!(input)), input
      end

      for input <- ["Ctrl+K", "Alt+K", "Cmd+K", "F2", "Escape", "ArrowUp", "Shift+F2"] do
        refute Hotkey.single_character?(Hotkey.parse!(input)), input
      end
    end
  end

  describe "to_string/2" do
    test "uses Apple symbols on macOS and iOS" do
      for platform <- [:macos, :ios] do
        assert Hotkey.to_string(Hotkey.parse!("Cmd+S"), platform) == "⌘S"
        assert Hotkey.to_string(Hotkey.parse!("Cmd+Shift+Z"), platform) == "⇧⌘Z"
        assert Hotkey.to_string(Hotkey.parse!("Meta+Shift+Alt+Ctrl+K"), platform) == "⌃⌥⇧⌘K"
      end
    end

    test "uses names joined with + elsewhere" do
      for platform <- [:windows, :linux, :web, :android] do
        assert Hotkey.to_string(Hotkey.parse!("Ctrl+S"), platform) == "Ctrl+S"
        assert Hotkey.to_string(Hotkey.parse!("shift+ctrl+z"), platform) == "Ctrl+Shift+Z"
      end
    end

    test "names :meta per platform" do
      hotkey = Hotkey.parse!("Win+E")
      assert Hotkey.to_string(hotkey, :windows) == "Win+E"
      assert Hotkey.to_string(hotkey, :linux) == "Super+E"
      assert Hotkey.to_string(hotkey, :web) == "Meta+E"
      assert Hotkey.to_string(hotkey, :android) == "Meta+E"
      assert Hotkey.to_string(hotkey, :macos) == "⌘E"
    end

    test "formats named keys" do
      expectations = [
        {"Enter", "↩", "Enter"},
        {"Escape", "⎋", "Esc"},
        {"Tab", "⇥", "Tab"},
        {"Space", "Space", "Space"},
        {"Backspace", "⌫", "Backspace"},
        {"Delete", "⌦", "Delete"},
        {"Insert", "Insert", "Insert"},
        {"Home", "↖", "Home"},
        {"End", "↘", "End"},
        {"PageUp", "⇞", "PageUp"},
        {"PageDown", "⇟", "PageDown"},
        {"ArrowUp", "↑", "Up"},
        {"ArrowDown", "↓", "Down"},
        {"ArrowLeft", "←", "Left"},
        {"ArrowRight", "→", "Right"},
        {"F12", "F12", "F12"}
      ]

      for {key, apple, plain} <- expectations do
        hotkey = Hotkey.parse!("Ctrl+" <> key)
        assert Hotkey.to_string(hotkey, :macos) == "⌃" <> apple
        assert Hotkey.to_string(hotkey, :windows) == "Ctrl+" <> plain
      end
    end

    test "raises ArgumentError for an unknown platform" do
      assert_raise ArgumentError, ~r/unknown platform :default/, fn ->
        Hotkey.to_string(Hotkey.parse!("Ctrl+S"), :default)
      end
    end
  end

  describe "to_aria/1" do
    test "follows aria-keyshortcuts syntax" do
      assert Hotkey.to_aria(Hotkey.parse!("Ctrl+S")) == "Control+S"
      assert Hotkey.to_aria(Hotkey.parse!("Cmd+Shift+Z")) == "Meta+Shift+Z"
      assert Hotkey.to_aria(Hotkey.parse!("Ctrl+ArrowUp")) == "Control+ArrowUp"
      assert Hotkey.to_aria(Hotkey.parse!("opt+ctrl+delete")) == "Control+Alt+Delete"
    end

    test "round-trips through parse!/1 for every key and modifier subset" do
      subsets =
        for ctrl <- [[], [:ctrl]],
            alt <- [[], [:alt]],
            shift <- [[], [:shift]],
            meta <- [[], [:meta]],
            do: ctrl ++ alt ++ shift ++ meta

      for key <- Hotkey.keys(),
          modifiers <- subsets,
          {modifiers, key} not in [{[], "Tab"}, {[:shift], "Tab"}, {[], "Enter"}, {[], "Space"}] do
        hotkey = %Hotkey{modifiers: modifiers, key: key}
        assert Hotkey.parse!(Hotkey.to_aria(hotkey)) == hotkey
      end
    end
  end

  test "every platform formats every key" do
    for platform <- @platforms, key <- Hotkey.keys() do
      assert is_binary(Hotkey.to_string(Hotkey.parse!("Ctrl+" <> key), platform))
    end
  end

  # R-064 (docs/adr/R-064.md, D1): the platform-neutral Mod modifier.
  describe "Mod (R-064)" do
    test "Mod, CmdOrCtrl and Primary parse to the same stored :primary modifier" do
      assert {:ok, %Hotkey{modifiers: [:primary], key: "S"} = mod} = Hotkey.parse("Mod+S")
      assert Hotkey.parse("CmdOrCtrl+S") == {:ok, mod}
      assert Hotkey.parse("primary+s") == {:ok, mod}

      assert Hotkey.parse("Shift+mod+Z") ==
               {:ok, %Hotkey{modifiers: [:primary, :shift], key: "Z"}}
    end

    test "resolve/2 gives Command on :macos and :ios and Ctrl elsewhere" do
      mod = Hotkey.parse!("Mod+S")

      for platform <- [:macos, :ios] do
        assert Hotkey.resolve(mod, platform) == {:ok, %Hotkey{modifiers: [:meta], key: "S"}}
      end

      for platform <- [:linux, :windows, :web, :android] do
        assert Hotkey.resolve(mod, platform) == {:ok, %Hotkey{modifiers: [:ctrl], key: "S"}}
      end

      assert Hotkey.resolve!(Hotkey.parse!("Mod+Alt+Shift+K"), :macos) ==
               %Hotkey{modifiers: [:alt, :shift, :meta], key: "K"}
    end

    test "resolve/2 leaves a hotkey without Mod unchanged, so explicit Ctrl and Cmd keep their meaning" do
      for input <- ["Ctrl+S", "Cmd+S", "F5"], platform <- @platforms do
        hotkey = Hotkey.parse!(input)
        assert Hotkey.resolve(hotkey, platform) == {:ok, hotkey}
      end
    end

    test "Mod+Ctrl+S parses, is :duplicate_modifier on :linux and valid on :macos" do
      hotkey = Hotkey.parse!("Mod+Ctrl+S")

      assert {:error, %{reason: :duplicate_modifier, input: ^hotkey, message: message}} =
               Hotkey.resolve(hotkey, :linux)

      assert message =~ "Ctrl"
      assert Hotkey.resolve(hotkey, :macos) == {:ok, %Hotkey{modifiers: [:ctrl, :meta], key: "S"}}

      assert {:error, %{reason: :duplicate_modifier}} =
               Hotkey.resolve(Hotkey.parse!("Mod+Cmd+S"), :ios)

      assert_raise ArgumentError, fn -> Hotkey.resolve!(hotkey, :windows) end
      assert_raise ArgumentError, ~r/unknown platform/, fn -> Hotkey.resolve(hotkey, :tv) end
    end

    test "resolved?/1, modifiers/0 and stored_modifiers/0" do
      refute Hotkey.resolved?(Hotkey.parse!("Mod+S"))
      assert Hotkey.resolved?(Hotkey.parse!("Ctrl+S"))
      assert Hotkey.modifiers() == [:ctrl, :alt, :shift, :meta]
      assert Hotkey.stored_modifiers() == [:primary, :ctrl, :alt, :shift, :meta]
    end

    test "to_aria/1 raises for an unresolved hotkey; to_string/2 never prints Mod" do
      assert_raise ArgumentError, ~r/Hotkey.resolve\/2/, fn ->
        Hotkey.to_aria(Hotkey.parse!("Mod+S"))
      end

      for platform <- @platforms,
          key <- Hotkey.keys(),
          mods <- ["Mod+", "Mod+Shift+", "Mod+Alt+"] do
        text = Hotkey.to_string(Hotkey.parse!(mods <> key), platform)
        refute text =~ "Mod", "#{platform} #{mods}#{key}: #{text}"

        aria = Hotkey.to_aria(Hotkey.resolve!(Hotkey.parse!(mods <> key), platform))
        refute aria =~ "Mod"
        assert {:ok, _} = Hotkey.parse(aria)
      end

      assert Hotkey.to_string(Hotkey.parse!("Mod+S"), :macos) == "⌘S"
      assert Hotkey.to_string(Hotkey.parse!("Mod+S"), :linux) == "Ctrl+S"
      assert_raise ArgumentError, fn -> Hotkey.to_string(Hotkey.parse!("Mod+Ctrl+S"), :linux) end
    end

    test "cast/1 accepts a :primary struct and validates it without to_aria/1" do
      assert Hotkey.cast(%Hotkey{modifiers: [:shift, :primary], key: "s"}) ==
               {:ok, %Hotkey{modifiers: [:primary, :shift], key: "S"}}

      assert {:error, %{reason: :duplicate_modifier}} =
               Hotkey.cast(%Hotkey{modifiers: [:primary, :primary], key: "S"})

      assert {:error, %{reason: :reserved_key}} =
               Hotkey.cast(%Hotkey{modifiers: [:shift], key: "tab"})
    end

    test "Mod hotkeys are never single-character" do
      refute Hotkey.single_character?(Hotkey.parse!("Mod+K"))
    end
  end
end
