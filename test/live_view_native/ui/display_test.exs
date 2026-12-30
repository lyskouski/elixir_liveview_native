defmodule LiveViewNative.UI.DisplayTest do
  # Every public function of LiveViewNative.UI.Display (docs/adr/R-032.md,
  # D4), plus its doctests.
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.{Display, Widget, Widgets}

  doctest Display

  describe "image_source_problem/1" do
    test "accepts one relative asset or one http(s) URL" do
      assert Display.image_source_problem(%{asset: "images/ada.png"}) == nil
      assert Display.image_source_problem(%{url: "https://example.com/a.png"}) == nil
      assert Display.image_source_problem(%{url: "HTTP://example.com/a.png"}) == nil
    end

    test "rejects other schemes, unsafe assets, both and neither, without repeating them" do
      for props <- [
            %{url: "javascript:alert(1)"},
            %{url: "data:image/png;base64,AAAA"},
            %{url: "file:///etc/passwd"},
            %{url: "//example.com/a.png"},
            %{asset: "/abs.png"},
            %{asset: "\\abs.png"},
            %{asset: "a\\b.png"},
            %{asset: "../up.png"},
            %{asset: "file:///etc/passwd"},
            %{asset: "\n/host/x.png"},
            %{asset: " "},
            %{asset: "a.png", url: "https://example.com/a.png"},
            %{}
          ] do
        problem = Display.image_source_problem(props)
        assert is_binary(problem), inspect(props)

        for source <- Map.values(props), String.trim(source) != "" do
          refute problem =~ source
        end
      end
    end
  end

  test "pressable?/1 is true only when on_press is bound" do
    assert Display.pressable?(
             Widget.new("ListTile", id: "t", title: "A", events: [on_press: "x"])
           )

    refute Display.pressable?(Widget.new("ListTile", title: "A"))
    refute Display.pressable?(Widget.new("Chip", id: "c", label: "A", events: [on_delete: "x"]))
  end

  describe "badge_text/1" do
    defp badge(props), do: Widget.new("Badge", Keyword.merge([label: "L"], props))

    test "count, max+, dot, hidden zero and shown zero" do
      assert Display.badge_text(badge(count: 1)) == "1"
      assert Display.badge_text(badge(count: 99)) == "99"
      assert Display.badge_text(badge(count: 100)) == "99+"
      assert Display.badge_text(badge(count: 10, max: 9)) == "9+"
      assert Display.badge_text(badge([])) == ""
      assert Display.badge_text(badge(count: 0)) == nil
      assert Display.badge_text(badge(count: 0, show_zero: true)) == "0"
    end
  end

  describe "progress_fraction/1" do
    defp progress(props), do: Widget.new("CircularProgress", Keyword.merge([label: "L"], props))

    test "a clamped fraction of min..max, or nil when indeterminate" do
      assert Display.progress_fraction(progress(value: 0)) == 0.0
      assert Display.progress_fraction(progress(value: 100)) == 1.0
      assert Display.progress_fraction(progress(value: 25)) == 0.25
      assert Display.progress_fraction(progress(value: -5, min: -10, max: 10)) == 0.25
      assert Display.progress_fraction(progress(value: 150)) == 1.0
      assert Display.progress_fraction(progress(value: -1)) == 0.0
      assert Display.progress_fraction(progress(value: 3, min: 5, max: 5)) == 0.0
      assert Display.progress_fraction(progress([])) == nil
    end
  end

  describe "part_disabled?/2 and action_prop/2" do
    test "the chip's remove button is disabled by disabled or delete_disabled" do
      events = Widgets.Chip.__widget_def__().events
      chip = &Widget.new("Chip", Keyword.merge([label: "Py"], &1))

      refute Display.part_disabled?(chip.([]), events.on_delete)
      assert Display.part_disabled?(chip.(disabled: true), events.on_delete)
      assert Display.part_disabled?(chip.(delete_disabled: true), events.on_delete)

      # The main button ignores delete_disabled: its event has no part.
      refute Display.part_disabled?(chip.(delete_disabled: true), events.on_press)
      assert Display.part_disabled?(chip.(disabled: true), events.on_press)
    end

    test "the action prop of a part event, else :action" do
      assert Display.action_prop(Widgets.Chip.__widget_def__().events, :on_delete) ==
               :delete_action

      assert Display.action_prop(Widgets.Chip.__widget_def__().events, :on_press) == :action
      assert Display.action_prop(Widgets.ListTile.__widget_def__().events, :on_press) == :action
      assert Display.action_prop(%{}, :on_press) == :action
    end
  end
end
