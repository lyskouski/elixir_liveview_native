defmodule LiveViewNative.UI.HotReloadOverlayTest do
  # R-095 (docs/adr/R-095.md, D4, D5, D8): the compile error panel, its
  # "Hide" action and the notices, on the shared test LiveViews. HotReload
  # runs with a stub compiler (an Agent holds the next result) in an empty
  # Mix project, so no real code is compiled here; the real compile is
  # tested in hot_reload_test.exs.
  use ExUnit.Case, async: false
  use LiveViewNative.UI.Test

  import ExUnit.CaptureLog
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias LiveViewNative.UI.{
    Action,
    App,
    HotReload,
    HTMLRenderer,
    ScreenHost,
    ScreenManager,
    Theme
  }

  alias LiveViewNative.UI.Action.Keymap
  alias LiveViewNative.UI.HotReload.Watcher
  alias LiveViewNative.UI.Contrast

  @endpoint LiveViewNativeTest.Endpoint
  @message "undefined variable \"x\" <script>alert(1)</script>"

  setup_all do
    tmp =
      Path.join(System.tmp_dir!(), "lvn_hot_reload_empty_#{System.unique_integer([:positive])}")

    File.mkdir_p!(tmp)

    File.write!(Path.join(tmp, "mix.exs"), """
    defmodule HotReloadEmpty.MixProject do
      use Mix.Project
      def project, do: [app: :hot_reload_empty, version: "0.1.0", elixirc_paths: ["lib"], deps: []]
    end
    """)

    on_exit(fn -> File.rm_rf(tmp) end)
    {:ok, tmp: tmp}
  end

  setup %{tmp: tmp} do
    result = start_supervised!({Agent, fn -> {:ok, []} end})
    test = self()

    start_supervised!(
      {HotReload,
       app: :hot_reload_empty,
       root: tmp,
       in_project: LiveViewNativeTest.HotReloadHelpers.in_project(:hot_reload_empty, tmp),
       compile: fn -> Agent.get(result, & &1) end,
       watcher: Watcher.Manual,
       env: :dev,
       start_path: "/ui/counter",
       print: fn line -> send(test, {:hot_reload_line, line}) end}
    )

    conn =
      build_conn()
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_req_header("accept", "text/html")

    {:ok, conn: conn, result: result, tmp: tmp}
  end

  # Helpers

  defp fail_compile(%{result: result, tmp: tmp}, line \\ 12) do
    diagnostic = %Mix.Task.Compiler.Diagnostic{
      file: Path.join(tmp, "lib/app/details.ex"),
      position: {line, 5},
      message: @message,
      severity: :error,
      compiler_name: "Elixir"
    }

    Agent.update(result, fn _ -> {:error, [diagnostic]} end)
    assert {:error, _message} = HotReload.reload()
  end

  defp fix_compile(%{result: result}) do
    Agent.update(result, fn _ -> {:ok, []} end)
    assert HotReload.reload() == :ok
  end

  defp sync(view) do
    _ = :sys.get_state(view.pid)
    view
  end

  defp html(view), do: view |> sync() |> render()
  defp doc(html), do: Floki.parse_document!(html)
  defp nodes(html, selector), do: html |> doc() |> Floki.find(selector)
  defp attr(html, selector, name), do: html |> nodes(selector) |> Floki.attribute(name)
  defp text(html, selector), do: html |> nodes(selector) |> Floki.text()
  defp panel(html), do: nodes(html, "#lvn-hot-reload")

  # The elements Tab reaches, in DOM order: enabled buttons, inputs and
  # anything with tabindex >= 0.
  defp tab_order(html) do
    html
    |> nodes("button:not([disabled]), input:not([disabled]), [tabindex]")
    |> Enum.reject(fn node -> Floki.attribute(node, "tabindex") == ["-1"] end)
    |> Enum.map(fn node -> node |> Floki.attribute("id") |> List.first() end)
  end

  defp mount(conn, path) do
    {:ok, view, _html} = live(conn, path)
    view
  end

  defp hide_keymap(fun) do
    {:ok, keymap} =
      Keymap.new([
        Action.new!(id: :save, label: "Save", hotkeys: %{web: "Ctrl+S"}),
        HotReload.hide_action()
      ])

    {:ok, keymap} = fun.(keymap)
    keymap
  end

  describe "the panel" do
    test "is an alert named by its 'Compile error' heading (4.1.2, 4.1.3)", ctx do
      view = mount(ctx.conn, "/ui/counter")
      assert panel(html(view)) == []

      fail_compile(ctx)
      html = html(view)

      assert [{"section", _, _}] = panel(html)
      assert attr(html, "#lvn-hot-reload", "role") == ["alert"]
      assert attr(html, "#lvn-hot-reload", "aria-labelledby") == ["lvn-hot-reload-title"]
      assert [{"h2", _, _}] = nodes(html, "#lvn-hot-reload-title")
      assert text(html, "#lvn-hot-reload-title") == "Compile error"
      # Announced by the alert role, not by moving focus: nothing in the
      # panel asks for focus.
      assert attr(html, "#lvn-hot-reload [autofocus]", "autofocus") == []
    end

    test "shows the file relative to the project root, the line and the escaped message", ctx do
      view = mount(ctx.conn, "/ui/counter")
      fail_compile(ctx, 12)
      html = html(view)

      assert text(html, ".lvn-hot-reload__where") == "lib/app/details.ex, line 12"
      assert text(html, ".lvn-hot-reload__message pre") == @message
      refute html =~ "<script>alert(1)</script>"
      assert_receive {:hot_reload_line, "Compile error in lib/app/details.ex, line 12: " <> rest}
      assert rest == @message
    end

    test "is not modal: no aria-modal, inert or aria-hidden, and Tab still reaches the screen (2.1.2, 2.4.3)",
         ctx do
      view = mount(ctx.conn, "/ui/counter")
      fail_compile(ctx)
      html = html(view)

      assert nodes(html, "[aria-modal]") == []
      assert nodes(html, "[inert]") == []
      # The only aria-hidden elements are the visual hotkey hints.
      for node <- nodes(html, "[aria-hidden]") do
        assert {"kbd", _, _} = node
      end

      assert tab_order(html) == ["lvn-hot-reload-hide", nil, "dec", "inc"]
      assert attr(html, ".lvn-hot-reload__message", "tabindex") == ["0"]
    end

    test "Hide is a native button named 'Hide compile error', first in the panel, with Escape (2.1.1, 2.4.3, 4.1.2, 2.1.4)",
         ctx do
      view = mount(ctx.conn, "/ui/counter")
      fail_compile(ctx)
      html = html(view)

      assert [{"button", _, _} = button] = nodes(html, "#lvn-hot-reload button")
      assert Floki.attribute(button, "id") == ["lvn-hot-reload-hide"]
      assert Floki.attribute(button, "type") == ["button"]
      assert Floki.attribute(button, "aria-label") == ["Hide compile error"]
      assert Floki.attribute(button, "aria-keyshortcuts") == ["Escape"]
      # The visible label starts the accessible name (2.5.3).
      assert button |> Floki.children() |> hd() == "Hide"

      %{hotkey_text: hint} =
        Keymap.describe(App.__hot_reload_keymap__(nil), :lvn_hide_compile_error, :web)

      assert text(html, "#lvn-hot-reload-hide kbd.lvn-hotkey") == hint
      assert attr(html, "#lvn-hot-reload-hide kbd", "aria-hidden") == ["true"]

      # First focusable element inside the panel.
      assert html |> nodes("#lvn-hot-reload") |> Floki.raw_html() |> tab_order() |> hd() ==
               "lvn-hot-reload-hide"

      # An app without a keymap gets the hotkey hook while the panel shows.
      assert attr(html, "div.lvn-app", "phx-hook") == ["LvnHotkeys"]
    end

    test "the message is a named, focusable region holding a <pre> (1.4.10, 2.1.1)", ctx do
      view = mount(ctx.conn, "/ui/counter")
      fail_compile(ctx)
      html = html(view)

      assert [{"div", _, [{"pre", _, _}]}] = nodes(html, ".lvn-hot-reload__message")
      assert attr(html, ".lvn-hot-reload__message", "role") == ["region"]
      assert attr(html, ".lvn-hot-reload__message", "aria-label") == ["Compiler message"]
      assert attr(html, ".lvn-hot-reload__message", "tabindex") == ["0"]
    end

    test "widget events still reach the app while it is shown", ctx do
      view = mount(ctx.conn, "/ui/counter")
      fail_compile(ctx)
      tap(view, "inc")
      assert text(html(view), "#count") == "1"
      assert panel(html(view)) != []
    end

    test "passes assert_accessible/1 while it is shown", ctx do
      view = mount(ctx.conn, "/ui/screens")
      fail_compile(ctx)
      assert panel(html(view)) != []
      assert_accessible(view)
    end
  end

  describe "Hide" do
    test "a click hides the panel until the next error", ctx do
      view = mount(ctx.conn, "/ui/counter")
      fail_compile(ctx)

      view |> element("#lvn-hot-reload-hide") |> render_click()
      assert panel(html(view)) == []

      fail_compile(ctx)
      assert panel(html(view)) != []
    end

    test "the Escape hotkey message hides it; another hotkey is rejected", ctx do
      view = mount(ctx.conn, "/ui/counter")
      fail_compile(ctx)

      log =
        capture_log(fn ->
          render_hook(view, "lvn:hot_reload_hide", %{
            "lvn_widget" => "lvn-hot-reload-hide",
            "lvn_hotkey" => "Alt+H"
          })
        end)

      # LiveView's own debug line lists the params; our warning does not.
      [warning] = log |> String.split("\n") |> Enum.filter(&(&1 =~ "[warning]"))
      assert warning =~ ":stale_hotkey"
      refute warning =~ "Alt+H"
      assert panel(html(view)) != []

      render_hook(view, "lvn:hot_reload_hide", %{
        "lvn_widget" => "lvn-hot-reload-hide",
        "lvn_hotkey" => "Escape"
      })

      assert panel(html(view)) == []
    end

    test "can be remapped through the app keymap (2.1.4)", ctx do
      view = mount(ctx.conn, "/ui/hotkeys")

      send(
        view.pid,
        {:keymap, hide_keymap(&Keymap.remap(&1, :lvn_hide_compile_error, :web, "Alt+H"))}
      )

      fail_compile(ctx)
      html = html(view)

      assert attr(html, "#lvn-hot-reload-hide", "aria-keyshortcuts") == ["Alt+H"]
      # The app's own hotkey is unchanged.
      assert attr(html, "#save", "aria-keyshortcuts") == ["Control+S"]

      capture_log(fn ->
        render_hook(view, "lvn:hot_reload_hide", %{
          "lvn_widget" => "lvn-hot-reload-hide",
          "lvn_hotkey" => "Escape"
        })
      end)

      assert panel(html(view)) != []

      render_hook(view, "lvn:hot_reload_hide", %{
        "lvn_widget" => "lvn-hot-reload-hide",
        "lvn_hotkey" => "Alt+H"
      })

      assert panel(html(view)) == []
    end

    test "can be turned off through the app keymap (2.1.4)", ctx do
      view = mount(ctx.conn, "/ui/hotkeys")
      send(view.pid, {:keymap, hide_keymap(&Keymap.disable(&1, :lvn_hide_compile_error, :web))})
      fail_compile(ctx)
      html = html(view)

      assert attr(html, "#lvn-hot-reload-hide", "aria-keyshortcuts") == []
      assert nodes(html, "#lvn-hot-reload-hide kbd") == []

      # The button still works.
      view |> element("#lvn-hot-reload-hide") |> render_click()
      assert panel(html(view)) == []
    end

    test "gets no hotkey when the app already uses Escape" do
      {:ok, keymap} =
        Keymap.new([Action.new!(id: :close, label: "Close", hotkeys: %{web: "Escape"})])

      merged = App.__hot_reload_keymap__(keymap)

      assert {:ok, _} = Keymap.action(merged, :lvn_hide_compile_error)
      assert Keymap.hotkey(merged, :lvn_hide_compile_error, :web) == nil
      assert Keymap.describe(merged, :close, :web).aria_keyshortcuts == "Escape"
    end
  end

  describe "notices" do
    test "a fix removes the panel and announces 'Compile error fixed' politely in a plain app (4.1.3)",
         ctx do
      view = mount(ctx.conn, "/ui/counter")
      before = html(view)
      assert attr(before, "#lvn-announcer", "role") == ["status"]
      assert attr(before, "#lvn-announcer", "aria-live") == ["polite"]
      assert text(before, "#lvn-announcer") == ""

      fail_compile(ctx)
      fix_compile(ctx)
      html = html(view)

      assert panel(html) == []
      assert text(html, "#lvn-announcer") == "Compile error fixed"
    end

    test "a fix is announced in a screen host without moving focus, until the next navigation",
         ctx do
      view = mount(ctx.conn, "/ui/screens")
      nav = attr(html(view), "#lvn-screen", "data-lvn-nav")

      fail_compile(ctx)
      fix_compile(ctx)
      html = html(view)

      assert text(html, "#lvn-announcer") == "Compile error fixed"
      assert attr(html, "#lvn-screen", "data-lvn-nav") == nav

      # A reload without an error before it changes nothing.
      fix_compile(ctx)
      assert text(html(view), "#lvn-announcer") == "Compile error fixed"

      # The next navigation announces the screen as before.
      tap(view, "open")
      manager = :sys.get_state(view.pid).socket.assigns |> ScreenHost.manager()
      title = List.last(ScreenManager.active_chain(manager)).title
      assert text(html(view), "#lvn-announcer") == title
    end
  end

  describe "the stylesheet" do
    setup do
      {:ok, css: File.read!(HTMLRenderer.stylesheet_path())}
    end

    defp rule(css, selector) do
      [_, body] = Regex.run(~r/(?:^|\n)#{Regex.escape(selector)}(?:,\n[^{]*)?\s*\{([^}]*)\}/, css)
      body
    end

    # Every rule of the panel, without comments.
    defp panel_block(css) do
      [_, rest] = String.split(css, "Hot reload compile error panel (R-095", parts: 2)
      [_comment, rest] = String.split(rest, "*/", parts: 2)
      [block | _] = String.split(rest, "/*", parts: 2)
      block
    end

    test "colors come only from theme tokens, so the panel follows the app theme", %{css: css} do
      block = panel_block(css)
      refute block =~ ~r/#[0-9a-fA-F]{3,6}\b/
      refute block =~ ~r/rgba?\(/

      used =
        ~r/var\((--lvn-color-[a-z-]+)\)/
        |> Regex.scan(block)
        |> Enum.map(&List.last/1)
        |> Enum.uniq()
        |> Enum.sort()

      assert used ==
               ~w(--lvn-color-background --lvn-color-error --lvn-color-focus --lvn-color-surface --lvn-color-text)
    end

    test "text has at least 4.5:1 and border, outline and button edge at least 3:1, light and dark (1.4.3, 1.4.11)" do
      for variant <- [:light, :dark] do
        c = Theme.effective_colors(%Theme{}, variant)

        # The panel is the surface, the message block the background.
        for bg <- [c.surface, c.background] do
          assert Contrast.ratio(c.text, bg) >= 4.5, "#{variant} text on #{bg}"
          assert Contrast.ratio(c.error, bg) >= 3.0, "#{variant} border on #{bg}"
          assert Contrast.ratio(c.focus, bg) >= 3.0, "#{variant} focus on #{bg}"
        end
      end
    end

    test "the panel uses the theme colors, and the Hide button has a border and a 2px focus outline (1.4.11, 2.4.7)",
         %{css: css} do
      panel = rule(css, ".lvn-hot-reload")
      assert panel =~ "color: var(--lvn-color-text)"
      assert panel =~ "background-color: var(--lvn-color-surface)"
      assert panel =~ "position: fixed"
      assert panel =~ "max-width: 100%"

      assert rule(css, ".lvn-hot-reload .lvn-hot-reload__hide") =~
               "border: 1px solid var(--lvn-color-error)"

      assert rule(css, ".lvn-hot-reload .lvn-hot-reload__hide:focus-visible") =~
               "outline: 2px solid var(--lvn-color-focus)"

      message = rule(css, ".lvn-hot-reload__message")
      assert message =~ "color: var(--lvn-color-text)"
      assert message =~ "background-color: var(--lvn-color-background)"
    end

    test "the message wraps and scrolls inside its own region (1.4.4, 1.4.10)", %{css: css} do
      pre = rule(css, ".lvn-hot-reload__message pre")
      assert pre =~ "white-space: pre-wrap"
      assert pre =~ "overflow-wrap: anywhere"

      region = rule(css, ".lvn-hot-reload__message")
      assert region =~ "overflow: auto"
      assert region =~ "max-width: 100%"
      # Nothing has a fixed width or height, and font sizes are in rem.
      block = panel_block(css)
      refute block =~ ~r/(^|[\s;{])(width|min-width|height|min-height)\s*:/
      refute block =~ ~r/font-size:\s*[\d.]+px/
    end
  end
end
