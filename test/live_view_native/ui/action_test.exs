defmodule LiveViewNative.UI.ActionTest do
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.Action
  alias LiveViewNative.UI.Action.Hotkey

  doctest Action

  defp reasons({:error, errors}) do
    for error <- errors do
      assert is_binary(error.message) and error.message != ""
      assert Map.has_key?(error, :action)
      assert Map.has_key?(error, :field)
      assert Map.has_key?(error, :platform)
    end

    Enum.map(errors, & &1.reason)
  end

  describe "new/1" do
    test "builds an action with per-platform hotkeys" do
      assert {:ok, action} =
               Action.new(id: :save, label: "Save", hotkeys: %{default: "Ctrl+S", macos: "Cmd+S"})

      assert action.enabled == true
      assert action.id == :save
      assert action.label == "Save"
      assert action.description == nil
      assert Action.hotkey(action, :linux) == Hotkey.parse!("Ctrl+S")
      assert Action.hotkey(action, :macos) == Hotkey.parse!("Cmd+S")
      assert Action.hotkey(action, :default) == Hotkey.parse!("Ctrl+S")
    end

    test "accepts a map and hotkey structs" do
      hotkey = Hotkey.parse!("Ctrl+O")

      assert {:ok, %Action{hotkeys: %{web: ^hotkey}, enabled: false, description: "Opens"}} =
               Action.new(%{
                 id: :open,
                 label: " Open ",
                 enabled: false,
                 description: "Opens",
                 hotkeys: %{web: hotkey}
               })

      assert Action.new!(%{id: :open, label: " Open "}).label == "Open"
    end

    test "a nil platform entry overrides :default, an absent one falls back" do
      action = Action.new!(id: :save, label: "Save", hotkeys: %{default: "Ctrl+S", ios: nil})
      assert Action.hotkey(action, :ios) == nil
      assert Action.hotkey(action, :android) == Hotkey.parse!("Ctrl+S")
    end

    test "no hotkeys means nil everywhere" do
      action = Action.new!(id: :help, label: "Help")

      for platform <- Action.platforms() do
        assert Action.hotkey(action, platform) == nil
      end

      assert Action.hotkey(action, :unknown) == nil
    end

    test "a missing, empty or whitespace-only label is :missing_label" do
      assert reasons(Action.new(id: :save)) == [:missing_label]
      assert reasons(Action.new(id: :save, label: nil)) == [:missing_label]
      assert reasons(Action.new(id: :save, label: "")) == [:missing_label]
      assert reasons(Action.new(id: :save, label: " \n\t ")) == [:missing_label]
      assert {:error, [%{action: :save, field: :label}]} = Action.new(id: :save, label: "")
    end

    test "a label that is not text is :invalid_label" do
      assert reasons(Action.new(id: :save, label: :save)) == [:invalid_label]
      assert reasons(Action.new(id: :save, label: <<255>>)) == [:invalid_label]
    end

    test "each kind of problem has a distinct reason" do
      cases = [
        {[id: "save", label: "Save"], :invalid_id},
        {[label: "Save"], :invalid_id},
        {[id: nil, label: "Save"], :invalid_id},
        {[id: true, label: "Save"], :invalid_id},
        {[id: :save, label: "Save", enabled: "yes"], :invalid_enabled},
        {[id: :save, label: "Save", description: 1], :invalid_description},
        {[id: :save, label: "Save", hotkeys: %{mac: "Cmd+S"}], :unknown_platform},
        {[id: :save, label: "Save", hotkeys: %{default: "Hyper+S"}], :invalid_hotkey},
        {[id: :save, label: "Save", hotkeys: "Ctrl+S"], :invalid_hotkeys},
        {[id: :save, label: "Save", hotkey: "Ctrl+S"], :unknown_field},
        {[id: :save, label: "Save", id: :other], :duplicate_field}
      ]

      for {attrs, reason} <- cases do
        assert reasons(Action.new(attrs)) == [reason], inspect(attrs)
      end

      assert reasons(Action.new("save")) == [:invalid_attrs]
      assert reasons(Action.new([1, 2])) == [:invalid_attrs]
    end

    test "collects every error at once, in a fixed order" do
      result =
        Action.new(
          id: "save",
          label: "",
          enabled: 1,
          description: :x,
          hotkeys: %{default: "Tab", web: "Ctrl+Foo", mac: "Cmd+S"},
          colour: :red
        )

      assert reasons(result) == [
               :unknown_field,
               :invalid_id,
               :missing_label,
               :invalid_enabled,
               :invalid_description,
               :invalid_hotkey,
               :invalid_hotkey,
               :unknown_platform
             ]

      {:error, errors} = result
      assert Enum.all?(errors, &(&1.action == nil))

      assert [
               %{platform: :default, hotkey_reason: :reserved_key},
               %{platform: :web, hotkey_reason: :unknown_key}
             ] =
               Enum.filter(errors, &(&1.reason == :invalid_hotkey))
    end

    test "errors name the action when its id is valid" do
      assert {:error, [%{action: :save, field: :hotkeys, platform: :windows}]} =
               Action.new(id: :save, label: "Save", hotkeys: [windows: "Ctrl+"])
    end

    test "unknown fields get a suggestion" do
      {:error, [error]} = Action.new(id: :save, label: "Save", lable: "x")
      assert error.reason == :unknown_field
      assert error.message =~ "did you mean :label?"
    end

    test "a blank description is stored as nil" do
      assert Action.new!(id: :save, label: "Save", description: "  ").description == nil
    end

    test "never raises" do
      inputs = [nil, 1, "x", [], %{}, [{1, 2}], [id: :a, label: "A", hotkeys: [1]], %Hotkey{}]

      for input <- inputs do
        assert match?({:ok, _}, Action.new(input)) or match?({:error, [_ | _]}, Action.new(input))
      end
    end
  end

  describe "new!/1" do
    test "raises ArgumentError containing every message" do
      {:error, errors} = Action.new(id: "x", label: "")

      error =
        assert_raise ArgumentError, fn -> Action.new!(id: "x", label: "") end

      for %{message: message} <- errors do
        assert error.message =~ message
      end
    end
  end

  test "platforms/0" do
    assert Action.platforms() == [:web, :windows, :linux, :macos, :ios, :android]
  end

  # R-064 (docs/adr/R-064.md, D3).
  describe "Mod hotkeys (R-064)" do
    test "default: \"Mod+Ctrl+S\" is refused, macos: \"Mod+Ctrl+S\" is accepted" do
      assert {:error, [error]} =
               Action.new(id: :save, label: "Save", hotkeys: %{default: "Mod+Ctrl+S"})

      assert %{reason: :invalid_hotkey, hotkey_reason: :duplicate_modifier, platform: :web} =
               error

      assert {:error, [%{platform: :linux, hotkey_reason: :duplicate_modifier}]} =
               Action.new(id: :save, label: "Save", hotkeys: %{linux: "Mod+Ctrl+S"})

      assert {:ok, action} = Action.new(id: :save, label: "Save", hotkeys: %{macos: "Mod+Ctrl+S"})
      assert Action.hotkey(action, :macos) == %Hotkey{modifiers: [:ctrl, :meta], key: "S"}

      # A :default that every platform overrides is never resolved there.
      assert {:ok, _} =
               Action.new(
                 id: :save,
                 label: "Save",
                 hotkeys: %{default: "Mod+Cmd+S", macos: nil, ios: nil}
               )
    end

    test "hotkey/2 resolves for a platform and returns :default as stored" do
      action = Action.new!(id: :save, label: "Save", hotkeys: %{default: "Mod+S"})

      assert Action.hotkey(action, :macos) == %Hotkey{modifiers: [:meta], key: "S"}
      assert Action.hotkey(action, :ios) == %Hotkey{modifiers: [:meta], key: "S"}

      for platform <- [:web, :windows, :linux, :android] do
        assert Action.hotkey(action, platform) == %Hotkey{modifiers: [:ctrl], key: "S"}
      end

      assert Action.hotkey(action, :default) == %Hotkey{modifiers: [:primary], key: "S"}
    end

    # Read only: this module is async, so it must not write :target. The
    # targets are set in desktop/services_test.exs and app_test.exs.
    test "current_platform/0 is the build target, and every target is a hotkey platform" do
      assert Action.current_platform() == LiveViewNative.UI.Target.current()
      assert Enum.sort(LiveViewNative.UI.Target.all()) == Enum.sort(Action.platforms())
    end
  end
end
