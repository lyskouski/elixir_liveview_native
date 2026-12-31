defmodule LiveViewNative.UI.AccessibilityAuditTest do
  # The WCAG 2.1 AA audit of every core widget in every state
  # (docs/adr/R-035.md, D2 and D4). Each entry of
  # `LiveViewNative.UI.AccessibilityCatalog` is checked on the
  # platform-neutral TestRenderer (role, name, value, state, problems), on
  # the HTML renderer (hotkeys, live regions, non-color cues), and, when it
  # has steps, in a running App through the keyboard-equivalent helpers.
  # See docs/accessibility.md.
  use ExUnit.Case, async: true
  use LiveViewNative.UI.Test

  import Phoenix.ConnTest
  # Phoenix.LiveViewTest has its own submit_form/2 (for phx-trigger-action).
  import Phoenix.LiveViewTest, except: [submit_form: 2, form: 2, form: 3]

  alias LiveViewNative.UI.{
    AccessibilityCatalog,
    HTMLRenderer,
    TestRenderer,
    Widget,
    WidgetDef,
    Widgets
  }

  alias LiveViewNative.UI.Action.Keymap
  alias LiveViewNativeTest.UI.AuditAppLive

  @endpoint LiveViewNativeTest.Endpoint

  # The states the ticket's Scope item 1 asks for, per module. Every module
  # that declares a `checked`, `selected`, `open`, `value` or `current`
  # prop must be listed here (checked below), so a new such prop fails.
  @required %{
    Widgets.TextField => [:enabled, :disabled, :invalid, :masked, :filled],
    Widgets.Checkbox => [:enabled, :checked, :disabled, :invalid],
    Widgets.Switch => [:enabled, :on, :disabled, :invalid],
    Widgets.Radio => [:enabled, :checked, :disabled, :invalid],
    Widgets.Slider => [:value_min, :value_mid, :value_max, :disabled, :invalid],
    Widgets.Dropdown => [:enabled, :value, :disabled, :invalid],
    Widgets.DropdownItem => [:enabled, :disabled],
    Widgets.DatePicker => [:enabled, :filled, :disabled, :invalid],
    Widgets.Form => [:valid, :invalid],
    Widgets.Theme => [:light, :dark, :inherit],
    Widgets.TabBar => [:selected, :none_selected],
    Widgets.Tab => [:selected, :not_selected, :disabled],
    Widgets.BottomNavigationBar => [:selected, :none_selected],
    Widgets.Drawer => [:open, :closed],
    Widgets.NavigationItem => [
      :current_bottom,
      :not_current_bottom,
      :current_drawer,
      :not_current_drawer
    ],
    Widgets.Dialog => [:open, :closed],
    Widgets.DialogAction => [:enabled, :disabled],
    Widgets.BottomSheet => [:open, :closed],
    Widgets.Snackbar => [:open, :closed],
    Widgets.Tooltip => [:auto, :server_open, :server_closed],
    Widgets.Image => [:decorative, :labelled],
    Widgets.Icon => [:decorative, :labelled],
    Widgets.Avatar => [:decorative, :picture, :initials],
    Widgets.Divider => [:decorative, :horizontal],
    Widgets.Badge => [:count, :over_max, :dot, :zero],
    Widgets.Chip => [:static, :pressable, :toggle_off, :toggle_on, :deletable],
    Widgets.ListTile => [:static, :pressable, :selected, :hotkey],
    Widgets.Card => [:plain, :labelled],
    Widgets.FloatingActionButton => [:enabled, :extended],
    Widgets.LinearProgress => [:value_min, :value_mid, :value_max, :indeterminate],
    Widgets.CircularProgress => [:value_min, :value_mid, :value_max, :indeterminate],
    Widgets.AnimatedOpacity => [:transparent, :visible],
    Widgets.AnimatedSwitcher => [:before, :after],
    Widgets.GestureDetector => [:tap_only, :all_gestures, :disabled, :part_disabled],
    Widgets.ListView => [:static, :stream],
    Widgets.GridView => [:fixed_columns, :auto_columns]
  }

  @state_props [:checked, :selected, :open, :value, :current]

  # Entries whose HTML must hold a status or alert role, or a live region
  # (4.1.3).
  @live_region %{
    Widgets.Snackbar => [:open, :open_action],
    Widgets.LinearProgress => [:value_min, :value_mid, :value_max, :indeterminate],
    Widgets.CircularProgress => [:value_min, :value_mid, :value_max, :indeterminate],
    Widgets.Form => [:invalid]
  }

  # Attributes that carry a state without color (1.4.1).
  @state_attrs ~w(aria-selected aria-current aria-checked aria-invalid aria-pressed checked)

  @named_media [Widgets.Image, Widgets.Icon, Widgets.Avatar]

  defp entries, do: AccessibilityCatalog.entries()

  defp find_widget(%Widget{id: id} = widget, id), do: widget

  defp find_widget(%Widget{children: children}, id),
    do: Enum.find_value(children, &find_widget(&1, id))

  defp find_widget(_text, _id), do: nil

  defp render_test(entry) do
    {:ok, state} = TestRenderer.render(entry.tree, defs: Widgets.core())
    state
  end

  defp html(tree, keymap) do
    case HTMLRenderer.render(tree, keymap: keymap) do
      {:ok, state} -> HTMLRenderer.html(state)
      {:error, errors} -> flunk("HTMLRenderer failed: #{inspect(errors)}")
    end
  end

  defp node(state, id),
    do:
      Enum.find(TestRenderer.accessibility(state), &(&1.id == id and not Map.has_key?(&1, :part)))

  # The non-color features of the target's element (or the whole fragment
  # when the target renders no `id`): state attributes, text, icons.
  defp cues(html, target) do
    doc =
      case Floki.find(Floki.parse_fragment!(html), "##{target}") do
        [] -> Floki.parse_fragment!(html)
        found -> found
      end

    attrs =
      for {_tag, attrs, _children} <- doc ++ Floki.find(doc, "*"),
          {key, value} <- attrs,
          key in @state_attrs,
          do: {key, value}

    {Enum.sort(attrs), Floki.text(doc, sep: "|"), length(Floki.find(doc, "svg"))}
  end

  describe "coverage" do
    test "the catalog covers exactly Widgets.core/0" do
      errors = AccessibilityCatalog.coverage_errors(entries(), Widgets.core())
      assert errors == [], Enum.join(errors, "\n")
      assert AccessibilityCatalog.modules(entries()) == MapSet.new(Widgets.core())
    end

    test "removing one module's entries fails with a message that names it" do
      for module <- Widgets.core() do
        reduced = Enum.reject(entries(), &(&1.module == module))
        errors = AccessibilityCatalog.coverage_errors(reduced, Widgets.core())
        assert errors == ["#{inspect(module)} has no catalog entry"]
      end
    end

    test "an entry for a module outside Widgets.core/0 is reported" do
      [first | _] = entries()
      stray = %{first | module: LiveViewNative.UI.Widget, state: :stray}
      [error] = AccessibilityCatalog.coverage_errors([stray | entries()], Widgets.core())
      assert error =~ "LiveViewNative.UI.Widget"
      assert error =~ "not in Widgets.core/0"
    end

    test "state names are unique per module" do
      for module <- Widgets.core() do
        states = Enum.map(AccessibilityCatalog.entries(module), & &1.state)
        assert states == Enum.uniq(states), "#{inspect(module)} repeats a state"
      end
    end

    test "every target exists in its tree and has the module's type" do
      for entry <- entries() do
        widget = find_widget(entry.tree, entry.target)
        assert widget, "#{inspect(entry.module)} #{entry.state}: no widget #{entry.target}"

        assert widget.type == entry.module.__widget_def__().type,
               "#{inspect(entry.module)} #{entry.state}: target is a #{widget.type}"
      end
    end

    test "every widget with a disabled prop has a disabled and an enabled entry" do
      for module <- Widgets.core(),
          Enum.any?(module.__widget_def__().props, &(&1.name == :disabled)) do
        disabled =
          Enum.map(AccessibilityCatalog.entries(module), fn entry ->
            find_widget(entry.tree, entry.target).props[:disabled] == true
          end)

        assert true in disabled, "#{inspect(module)} has no disabled: true entry"
        assert false in disabled, "#{inspect(module)} has no enabled entry"
      end
    end

    test "every interactive widget has an entry that binds its events" do
      for module <- Widgets.core(),
          definition = module.__widget_def__(),
          definition.events != %{} or
            definition.accessibility.role in WidgetDef.interactive_roles() do
        bound =
          Enum.any?(AccessibilityCatalog.entries(module), fn entry ->
            widget = find_widget(entry.tree, entry.target)
            widget.events != %{} or definition.events == %{}
          end)

        assert bound, "#{inspect(module)} has no entry that binds an event"
      end
    end

    test "every widget with a state prop has each state of Scope item 1" do
      for module <- Widgets.core(),
          Enum.any?(module.__widget_def__().props, &(&1.name in @state_props)) do
        assert Map.has_key?(@required, module),
               "#{inspect(module)} has a state prop but no row in @required"
      end

      for {module, required} <- @required do
        states = Enum.map(AccessibilityCatalog.entries(module), & &1.state)
        missing = required -- states
        assert missing == [], "#{inspect(module)} lacks #{inspect(missing)}"
      end
    end
  end

  describe "every entry on the TestRenderer and the HTML renderer" do
    for entry <- AccessibilityCatalog.entries() do
      @tag entry: {entry.module, entry.state}
      test "#{inspect(entry.module)} #{entry.state}", %{entry: {module, state}} do
        entry = AccessibilityCatalog.entry!(module, state)
        keymap = AccessibilityCatalog.keymap(entry)
        renderer = render_test(entry)

        # 1.3.1, 2.1.1, 2.1.4, 2.4.3, 2.5.1, 2.5.3, 4.1.2
        assert accessibility_problems(renderer, keymap: keymap) == []
        assert_widget(renderer, [id: entry.target] ++ entry.expect)

        # 1.1.1
        info = node(renderer, entry.target)

        if entry.exposed do
          assert info, "an exposed entry must have a node in TestRenderer.accessibility/1"
        else
          assert info == nil, "a closed overlay must not be exposed"
          assert entry.expect == []
        end

        if entry.decorative do
          assert info.hidden == true, "a decorative entry must be hidden"
        end

        if entry.module in @named_media and not entry.decorative do
          assert is_binary(info.name) and String.trim(info.name) != ""
        end

        html = html(entry.tree, keymap)

        # 2.1.4: every action has aria-keyshortcuts and a visible hint, and
        # turning its hotkey off removes both.
        for {action, i} <- Enum.with_index(AccessibilityCatalog.actions(entry.tree), 1) do
          aria = AccessibilityCatalog.aria(i)
          assert html =~ ~s(aria-keyshortcuts="#{aria}"), "no aria-keyshortcuts for #{action}"
          assert html =~ ~s(<kbd class="lvn-hotkey" aria-hidden="true">#{aria}</kbd>)

          {:ok, off} = Keymap.disable(keymap, String.to_existing_atom(action), :all)
          off_html = html(entry.tree, off)
          refute off_html =~ ~s(aria-keyshortcuts="#{aria}")
          refute off_html =~ ~s(>#{aria}</kbd>)
        end

        # 4.1.3: a status message without a focus move.
        if entry.state in Map.get(@live_region, entry.module, []) do
          doc = Floki.parse_fragment!(html)

          assert Floki.find(doc, ~s([role="status"], [role="alert"], [aria-live])) != [],
                 "no status, alert or live region"

          assert Floki.find(doc, "[autofocus]") == []
        end

        # 1.4.1: a state that differs in color also differs without it.
        if other = entry.color_only do
          other_entry = AccessibilityCatalog.entry!(module, other)

          other_html = html(other_entry.tree, AccessibilityCatalog.keymap(other_entry))

          refute cues(html, entry.target) == cues(other_html, entry.target),
                 "#{state} and #{other} differ only in color"
        end
      end
    end
  end

  describe "hotkey fixtures (2.1.4)" do
    test "the hotkey snapshots carry aria-keyshortcuts and a hidden hint; the off one neither" do
      for name <- [
            "button_hotkey",
            "display/list_tile_hotkey",
            "overlays/dialog_action_hotkey",
            "gestures/gesture_detector_hotkeys"
          ] do
        doc = name |> LiveViewNative.UI.Snapshot.path() |> File.read!() |> Floki.parse_fragment!()
        shortcuts = Floki.find(doc, "[aria-keyshortcuts]")
        hints = Floki.find(doc, ~s(kbd.lvn-hotkey[aria-hidden="true"]))

        assert shortcuts != [], name
        assert length(shortcuts) == length(hints), name
      end

      off =
        "button_hotkey_off" |> LiveViewNative.UI.Snapshot.path() |> File.read!()

      refute off =~ "aria-keyshortcuts"
      refute off =~ "lvn-hotkey"
    end
  end

  describe "every interactive entry in a running App (2.1.1)" do
    setup do
      conn =
        build_conn()
        |> Plug.Test.init_test_session(%{})
        |> Plug.Conn.put_req_header("accept", "text/html")

      {:ok, conn: conn}
    end

    for entry <- AccessibilityCatalog.entries(), entry.live do
      @tag entry: {entry.module, entry.state}
      test "#{inspect(entry.module)} #{entry.state}", %{conn: conn, entry: {module, state}} do
        entry = AccessibilityCatalog.entry!(module, state)

        {:ok, view, _html} =
          live_isolated(conn, AuditAppLive, session: %{"entry" => {module, state}})

        assert_accessible(view)
        assert_widget(view, [id: entry.target] ++ entry.expect)

        for {helper, args, expect} <- entry.live do
          assert %Phoenix.LiveViewTest.View{} =
                   apply(LiveViewNative.UI.Test, helper, [view | args])

          assert_accessible(view)
          assert_widget(view, [id: entry.target] ++ expect)
        end
      end
    end
  end
end
