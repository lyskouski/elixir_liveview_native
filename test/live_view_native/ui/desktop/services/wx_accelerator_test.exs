defmodule LiveViewNative.UI.Desktop.Services.WxAcceleratorTest do
  # R-064 (docs/adr/R-064.md, D6): `WxBackend.accelerator/2` is pure, so it
  # runs without :wx or a display. The wx side of the same text is checked
  # by the :wx tests in wx_backend_test.exs.
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.Action.Hotkey
  alias LiveViewNative.UI.Desktop.Services.WxBackend

  defp hk(string), do: Hotkey.parse!(string)

  test "the ticket's cases" do
    assert WxBackend.accelerator(hk("Ctrl+S"), :linux) == "Ctrl+S"
    assert WxBackend.accelerator(hk("Ctrl+S"), :windows) == "Ctrl+S"
    assert WxBackend.accelerator(hk("Cmd+Shift+Z"), :macos) == "Ctrl+Shift+Z"
    assert WxBackend.accelerator(hk("Ctrl+S"), :macos) == "RawCtrl+S"
    assert WxBackend.accelerator(hk("Alt+ArrowLeft"), :linux) == "Alt+Left"
    assert WxBackend.accelerator(hk("Ctrl+PageDown"), :linux) == "Ctrl+PgDn"
    assert WxBackend.accelerator(hk("Ctrl+F5"), :windows) == "Ctrl+F5"
    assert WxBackend.accelerator(hk("Ctrl+Delete"), :linux) == "Ctrl+Del"
  end

  test "wx key names" do
    for {key, name} <- [
          {"ArrowRight", "Right"},
          {"ArrowUp", "Up"},
          {"ArrowDown", "Down"},
          {"PageUp", "PgUp"},
          {"Backspace", "Back"},
          {"Escape", "Esc"},
          {"Insert", "Ins"},
          {"Home", "Home"},
          {"End", "End"},
          {"F12", "F12"},
          {"Enter", "Enter"},
          {"/", "/"}
        ] do
      assert WxBackend.accelerator(hk("Ctrl+" <> key), :linux) == "Ctrl+" <> name
    end
  end

  test "macOS order is Ctrl (Command), RawCtrl (Control), Alt, Shift" do
    assert WxBackend.accelerator(hk("Ctrl+Alt+Shift+Cmd+K"), :macos) == "Ctrl+RawCtrl+Alt+Shift+K"
    assert WxBackend.accelerator(Hotkey.resolve!(hk("Mod+O"), :macos), :macos) == "Ctrl+O"
    assert WxBackend.accelerator(Hotkey.resolve!(hk("Mod+O"), :linux), :linux) == "Ctrl+O"
  end

  test "every key with Ctrl gives a non-empty text without a tab, on every desktop platform" do
    for platform <- [:linux, :windows, :macos], key <- Hotkey.keys() do
      text = WxBackend.accelerator(hk("Ctrl+" <> key), platform)
      assert is_binary(text) and text != ""
      refute text =~ "\t"
    end
  end

  test "an unresolved hotkey, or Win/Super on :windows and :linux, is a programming error" do
    assert_raise ArgumentError, fn -> WxBackend.accelerator(hk("Mod+O"), :linux) end
    assert_raise ArgumentError, fn -> WxBackend.accelerator(hk("Win+E"), :windows) end
    assert_raise ArgumentError, fn -> WxBackend.accelerator(hk("Super+E"), :linux) end
  end
end
