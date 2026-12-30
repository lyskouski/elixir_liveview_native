defmodule LiveViewNative.UI.Widgets.FormTest do
  # Form (docs/adr/R-028.md): definition, changeset reading and error
  # linking, render errors, submit blocking end to end, accessibility,
  # keyboard and hotkeys. Not async: the event tests run a LiveView under
  # the shared test endpoint.
  use ExUnit.Case, async: false
  use LiveViewNative.UI.Test

  import ExUnit.CaptureLog
  import Phoenix.ConnTest
  # Phoenix.LiveViewTest has its own submit_form/2 (for phx-trigger-action).
  import Phoenix.LiveViewTest, except: [submit_form: 2, form: 2, form: 3]

  alias LiveViewNative.UI.{
    Action,
    Event,
    FormErrors,
    HTMLRenderer,
    TestRenderer,
    Widget,
    Widgets
  }

  alias LiveViewNative.UI.Action.Keymap
  alias LiveViewNative.UI.Widgets.Form
  alias LiveViewNativeTest.UI.FormAppLive

  doctest LiveViewNative.UI.FormErrors

  @endpoint LiveViewNativeTest.Endpoint

  @inputs ~w(TextField Checkbox Switch Radio Slider Dropdown DatePicker)

  # A changeset-shaped struct, to show a struct reads like a map.
  defmodule FakeChangeset do
    @moduledoc false
    defstruct valid?: true, errors: [], action: nil, data: nil
  end

  defp form(extra \\ [], children \\ []) do
    Widget.new(
      "Form",
      Keyword.merge(
        [id: "f", label: "Sign up", submit_label: "Send", events: [on_submit: "save"]],
        extra
      ),
      children
    )
  end

  defp email(extra \\ []),
    do:
      Widget.new(
        "TextField",
        Keyword.merge([id: "email", label: "Email", events: [on_change: "email"]], extra)
      )

  defp radio(id, value, extra \\ []),
    do:
      Widget.new(
        "Radio",
        Keyword.merge(
          [id: id, label: String.upcase(value), group: "size", value: value],
          extra
        ) ++ [events: [on_change: "size"]]
      )

  # One unbound instance of each input type, with required props and the
  # given id.
  defp input("TextField", id), do: Widget.new("TextField", id: id, label: "L")
  defp input("Checkbox", id), do: Widget.new("Checkbox", id: id, label: "L")
  defp input("Switch", id), do: Widget.new("Switch", id: id, label: "L")

  defp input("Radio", id),
    do: Widget.new("Radio", id: id, label: "L", group: "g-#{id}", value: "v")

  defp input("Slider", id), do: Widget.new("Slider", id: id, label: "L")

  defp input("Dropdown", id),
    do:
      Widget.new("Dropdown", [id: id, label: "L"], [
        Widget.new("DropdownItem", label: "A", value: "a")
      ])

  defp input("DatePicker", id), do: Widget.new("DatePicker", id: id, label: "L")

  defp cs(errors, extra \\ []),
    do: Map.merge(%{valid?: errors == [], errors: errors, action: :validate}, Map.new(extra))

  defp html!(tree, opts \\ []) do
    assert {:ok, state} = HTMLRenderer.render(tree, opts)
    HTMLRenderer.html(state)
  end

  defp errors!(tree, opts \\ []) do
    assert {:error, errors} = HTMLRenderer.render(tree, opts)
    errors
  end

  defp state(tree, opts \\ []) do
    {:ok, state} = TestRenderer.render(tree, Keyword.put(opts, :defs, Widgets.core()))
    state
  end

  defp keymap!(actions) do
    {:ok, keymap} = Keymap.new(Enum.map(actions, &Action.new!/1))
    keymap
  end

  defp send_keymap,
    do: keymap!([[id: :send, label: "Send", hotkeys: %{web: "Ctrl+Enter"}]])

  defp doc(html) when is_binary(html), do: Floki.parse_fragment!(html)

  defp attr(html, selector, name), do: Floki.attribute(doc(html), selector, name)

  # `{id, error}` of every input of a resolved tree, in tree order.
  defp error_map(%Widget{} = widget) do
    own = if widget.type in @inputs, do: [{widget.id, widget.props[:error]}], else: []
    own ++ Enum.flat_map(widget.children, &error_map/1)
  end

  defp error_map(_text), do: []

  describe "definition" do
    test "props, event and accessibility" do
      d = Form.__widget_def__()

      assert d.type == "Form"

      assert Enum.map(d.props, &{&1.name, &1.type, &1.required, &1.default}) == [
               {:label, :string, true, nil},
               {:submit_label, :string, true, nil},
               {:changeset, :map, false, %{}},
               {:action, :string, false, nil}
             ]

      assert d.events == %{on_submit: %{name: :on_submit, value: nil}}

      assert d.accessibility == %{
               decorative: false,
               role: :form,
               name: {:prop, :label},
               value: nil,
               state: %{}
             }

      assert {:ok, %{changeset: %{}}} = Form.validate_props(%{label: "L", submit_label: "S"})
    end

    test "the seven inputs accept field and error, and validate_props/1 adds neither" do
      for type <- @inputs do
        module = Enum.find(Widgets.core(), &(&1.__widget_def__().type == type))
        d = module.__widget_def__()

        assert Enum.take(Enum.map(d.props, &{&1.name, &1.type, &1.required, &1.default}), -2) == [
                 {:field, :string, false, nil},
                 {:error, :string, false, nil}
               ],
               type

        assert d.accessibility.description == {:prop, :error}, type
        assert d.accessibility.state.invalid == {:present, :error}, type

        widget = input(type, "x")
        assert {:ok, validated} = module.validate_props(widget.props), type
        refute Map.has_key?(validated, :field), type
        refute Map.has_key?(validated, :error), type

        assert {:ok, %{field: "f", error: "e"}} =
                 module.validate_props(Map.merge(widget.props, %{field: "f", error: "e"})),
               type
      end
    end

    test "Widgets.core/0 has 47 modules, with DatePicker, Form before Theme" do
      core = Widgets.core()
      assert length(core) == 63
      assert Enum.slice(core, 37, 3) == [Widgets.DatePicker, Form, Widgets.Theme]
    end

    test "no platform term in form.ex or form_errors.ex" do
      for path <-
            ~w(lib/live_view_native/ui/widgets/form.ex lib/live_view_native/ui/form_errors.ex) do
        source = File.read!(path)
        refute source =~ ~r/:web|:ios|:android|:desktop|:macos|:windows|:linux/, path
      end
    end

    test "role :form needs a name, and a wrong description or invalid state raises" do
      broken = [
        {"FormNoName", ~s|prop(:label, :string)\n accessibility(role: :form)|},
        {"DescNotString",
         ~s|prop(:label, :string)\n prop(:n, :number)\n | <>
           ~s|accessibility(role: :textbox, name: {:prop, :label}, description: {:prop, :n})|},
        {"DescUndeclared",
         ~s|prop(:label, :string)\n | <>
           ~s|accessibility(role: :textbox, name: {:prop, :label}, description: {:prop, :nope})|},
        {"PresentBoolean",
         ~s|prop(:label, :string)\n prop(:b, :boolean)\n | <>
           ~s|accessibility(role: :textbox, name: {:prop, :label}, state: [invalid: {:present, :b}])|}
      ]

      for {name, body} <- broken do
        module = Module.concat(__MODULE__, "Broken" <> name)

        source = """
        defmodule #{inspect(module)} do
          use LiveViewNative.UI.WidgetDef, type: "X#{name}"
          #{body}
        end
        """

        assert_raise ArgumentError, fn -> Code.compile_string(source) end
      end
    end
  end

  describe "reading the changeset" do
    test "%{key} interpolation, matched by field and by id" do
      changeset = %{
        valid?: false,
        action: :validate,
        errors: [email: {"should be at least %{count} character(s)", [count: 3]}]
      }

      by_field = email(id: "e1", field: "email")
      by_id = email()

      for input <- [by_field, by_id] do
        tree = FormErrors.resolve(form([changeset: changeset], [input]))
        assert [{_id, "should be at least 3 character(s)"}] = error_map(tree)

        html = html!(form([changeset: changeset], [input]))
        assert html =~ "should be at least 3 character(s)</p>"
      end
    end

    test "two errors for one field are kept in order; a struct reads like the map" do
      errors = [email: {"can't be blank", []}, password: "too short", email: "is taken"]
      map = cs(errors)
      struct = struct(FakeChangeset, Map.to_list(map))

      tree = form([changeset: map], [email(), email(id: "password", label: "Password")])

      assert [{"email", "can't be blank; is taken"}, {"password", "too short"}] =
               error_map(FormErrors.resolve(tree))

      assert html!(tree) ==
               html!(
                 form([changeset: struct], [email(), email(id: "password", label: "Password")])
               )

      html = html!(tree)
      assert html =~ "can&#39;t be blank; is taken</p>"

      assert Floki.find(doc(html), ".lvn-form__summary li") |> Enum.map(&Floki.text/1) == [
               "Email: can't be blank",
               "Password: too short",
               "Email: is taken"
             ]
    end

    test "a changeset error replaces the app's error; without one the app's error is kept" do
      changeset = cs(email: "from changeset")

      tree =
        form([changeset: changeset], [
          email(error: "from app"),
          email(id: "other", label: "Other", error: "kept")
        ])

      assert [{"email", "from changeset"}, {"other", "kept"}] =
               error_map(FormErrors.resolve(tree))

      html = html!(tree)
      refute html =~ "from app"
      assert html =~ ~s(<p class="lvn-form__error" id="other-error">kept</p>)
    end

    test "an app error works without a Form" do
      html = html!(email(error: "Bad"))
      assert attr(html, "input", "aria-invalid") == ["true"]
      assert attr(html, "input", "aria-describedby") == ["email-error"]
      assert html =~ ~s(<p class="lvn-form__error" id="email-error">Bad</p>)
    end

    test "action nil and no blocked submit: no error text, aria-invalid or summary" do
      tree = form([changeset: cs([email: "can't be blank"], action: nil)], [email()])
      html = html!(tree)

      refute html =~ "lvn-form__error"
      refute html =~ "aria-invalid"
      refute html =~ "role=\"alert\""
      refute html =~ "can&#39;t be blank"
      assert error_map(FormErrors.resolve(tree)) == [{"email", nil}]
      # Still blocked: invalid is not the same as shown.
      assert attr(html, "button", "aria-disabled") == ["true"]
    end

    test "an error whose field matches no input is in the summary only" do
      html = html!(form([changeset: cs(base: "Something went wrong")], [email()]))

      assert [{"li", [], ["Something went wrong"]}] =
               Floki.find(doc(html), ".lvn-form__summary li")

      refute html =~ "lvn-form__error\""
      refute html =~ "aria-invalid"
    end

    test "valid? absent: errors [] is valid, errors present is invalid" do
      assert {:ok, %{valid?: true}} = FormErrors.status(%{errors: []})
      assert {:ok, %{valid?: true}} = FormErrors.status(%{})
      assert {:ok, %{valid?: false}} = FormErrors.status(%{errors: [email: "x"]})

      refute html!(form(changeset: %{errors: []})) =~ "aria-disabled"
      assert html!(form(changeset: %{errors: [email: "x"]})) =~ ~s(aria-disabled="true")
    end

    test "the wrong shapes are :error" do
      for bad <- [
            "x",
            %{valid?: "no"},
            %{errors: "x"},
            %{errors: [{"email"}]},
            %{errors: [email: {:bad, []}]},
            %{errors: [{nil, "m"}]}
          ] do
        assert FormErrors.status(bad) == :error, inspect(bad)
      end
    end

    test "resolve/1 is idempotent and does not reach into a nested Form" do
      tree = form([changeset: cs(email: "bad")], [email()])
      once = FormErrors.resolve(tree)
      assert FormErrors.resolve(once) == once
    end

    test "first_invalid/1 skips disabled inputs and inputs without an id" do
      tree =
        form([changeset: cs(a: "x", b: "y", c: "z")], [
          Widget.new("TextField", label: "A", field: "a"),
          Widget.new("TextField", id: "b", label: "B", disabled: true),
          Widget.new("TextField", id: "c", label: "C")
        ])

      assert FormErrors.first_invalid(tree) == "c"
      assert FormErrors.first_invalid(form(changeset: cs([]))) == nil
    end
  end

  describe "render errors" do
    test ":blank_label for label and for submit_label" do
      for prop <- [:label, :submit_label] do
        assert [%{reason: :blank_label, prop: ^prop, path: []}] =
                 errors!(form([{prop, "  "}]))
      end
    end

    test ":missing_id" do
      tree = Widget.new("Form", label: "L", submit_label: "S", events: [on_submit: "s"])
      assert [%{reason: :missing_id, field: :id, path: []} = e] = errors!(tree)
      assert e.message =~ "Form"
    end

    test ":form_without_on_submit, also with an action" do
      assert [%{reason: :form_without_on_submit, field: :events}] = errors!(form(events: []))

      assert [%{reason: :form_without_on_submit, message: message}] =
               errors!(form(events: [], action: "send"), keymap: send_keymap())

      assert message =~ ":action hotkey"
    end

    test ":nested_form" do
      tree = form([], [form(id: "inner")])
      assert [%{reason: :nested_form, path: [0], field: :type}] = errors!(tree)
    end

    test ":field_submit_in_form" do
      tree = form([], [email(events: [on_change: "c", on_submit: "s"])])
      assert [%{reason: :field_submit_in_form, path: [0], field: :events}] = errors!(tree)
      # Outside a Form it is fine.
      assert {:ok, _} = HTMLRenderer.render(email(events: [on_change: "c", on_submit: "s"]), [])
    end

    test ":invalid_changeset for valid?: \"no\" and errors: \"x\"" do
      for changeset <- [%{valid?: "no"}, %{errors: "x"}] do
        assert [%{reason: :invalid_changeset, prop: :changeset}] =
                 errors!(form(changeset: changeset))
      end
    end

    test ":nested_interactive inside a selectable ListView item" do
      list =
        Widget.new(
          "ListView",
          [id: "l", label: "L", events: [on_select: "pick"]],
          [Widget.new("Row", [id: "i1"], [form()])]
        )

      assert Enum.any?(errors!(list), &match?(%{reason: :nested_interactive, path: [0, 0]}, &1))
    end

    test ":unknown_action and :duplicate_action with a Button" do
      assert [%{reason: :unknown_action, prop: :action}] =
               errors!(form(action: "nope"), keymap: send_keymap())

      tree =
        Widget.new("Column", [], [
          Widget.new("Button", id: "b", label: "B", action: "send", events: [on_press: "go"]),
          form(action: "send")
        ])

      assert [%{reason: :duplicate_action, path: [1], first_path: [0]}] =
               errors!(tree, keymap: send_keymap())
    end
  end

  describe "web output" do
    test "a valid form: one <form>, children, no summary, a filled submit button" do
      html = html!(form([changeset: cs([])], [email()]))

      assert length(String.split(html, "<form")) == 2
      assert [{"form", form_attrs, _}] = Floki.find(doc(html), "form")
      assert {"id", "f"} in form_attrs
      assert {"class", "lvn-form"} in form_attrs
      assert {"aria-label", "Sign up"} in form_attrs

      {"phx-submit", submit} = List.keyfind(form_attrs, "phx-submit", 0)

      assert Jason.decode!(submit) == [
               [
                 "push",
                 %{
                   "event" => "save",
                   "value" => %{"lvn_event" => "on_submit", "lvn_widget" => "f"}
                 }
               ]
             ]

      assert html =~
               ~s(<button class="lvn-button lvn-button--filled lvn-form__submit" type="submit">Send</button></form>)

      refute html =~ "lvn-text-field__form"
      refute html =~ "role=\"alert\""
      assert attr(html, "#email", "name") == ["email"]
    end

    test "inside a Form, no input renders its own lvn-*__form wrapper" do
      children = Enum.map(Enum.with_index(@inputs), fn {type, i} -> input(type, "i#{i}") end)

      bound =
        Enum.map(children, fn widget -> %{widget | events: %{on_change: "c"}} end)

      html = html!(form([], bound))
      assert length(String.split(html, "<form")) == 2
      refute html =~ ~r/lvn-[a-z-]+__form/
    end

    test "every input type with an error gets aria-invalid, aria-describedby and a message after it" do
      for {type, i} <- Enum.with_index(@inputs) do
        id = "i#{i}"
        widget = input(type, id)
        # A Radio is matched by its group, the others by id.
        html = html!(form([changeset: cs([{FormErrors.key(widget), "Wrong"}])], [widget]))

        assert attr(html, "##{id}", "aria-invalid") == ["true"], type
        assert attr(html, "##{id}", "aria-describedby") == ["#{id}-error"], type
        assert html =~ ~s(<p class="lvn-form__error" id="#{id}-error">Wrong</p>), type
        refute attr(html, "##{id}", "aria-label") |> Enum.any?(&(&1 =~ "Wrong")), type
      end
    end

    test "a Radio group gets one message after the last radio, and every radio points to it" do
      tree =
        form([changeset: cs(size: "Pick a size")], [
          radio("s", "s"),
          email(),
          radio("m", "m"),
          radio("l", "l")
        ])

      html = html!(tree)
      assert attr(html, "input[type=radio]", "aria-invalid") == ~w(true true true)
      assert attr(html, "input[type=radio]", "aria-describedby") == ~w(l-error l-error l-error)
      assert length(Floki.find(doc(html), "p.lvn-form__error")) == 1
      [_, after_last] = String.split(html, ~s(id="l"), parts: 2)
      assert after_last =~ ~s(<p class="lvn-form__error" id="l-error">Pick a size</p>)
    end

    test "the summary: role=alert, label-prefixed messages, links to the fields" do
      tree =
        form([changeset: cs(email: "can't be blank", size: "Pick one")], [
          email(),
          radio("s", "s")
        ])

      html = html!(tree)

      assert [{"div", attrs, _}] = Floki.find(doc(html), ".lvn-form__summary")
      assert {"role", "alert"} in attrs

      links = Floki.find(doc(html), ".lvn-form__summary-link")
      assert Enum.map(links, &Floki.text/1) == ["Email: can't be blank", "Pick one"]
      assert Floki.attribute(links, "href") == ["#email", "#s"]
      assert html =~ "Email: can&#39;t be blank</a>"
    end

    test "the submit button: aria-disabled while invalid, never disabled" do
      invalid = html!(form([changeset: cs(email: "x")], [email()]))
      valid = html!(form([changeset: cs([])], [email()]))

      assert attr(invalid, "button", "aria-disabled") == ["true"]
      assert attr(invalid, "button", "disabled") == []
      assert attr(valid, "button", "aria-disabled") == []
      assert attr(valid, "button", "disabled") == []
      assert Floki.text(Floki.find(doc(invalid), "button")) == "Send"
    end

    test "the submit command of an invalid form focuses the first invalid input in tree order" do
      tree =
        form([changeset: cs(password: "short", email: "blank")], [
          email(),
          email(id: "password", label: "Password")
        ])

      [submit] = attr(html!(tree), "form", "phx-submit")

      assert [["push", _], ["focus", %{"to" => "#email"}]] = Jason.decode!(submit)

      # The focus is there while errors are still hidden too.
      [hidden] =
        attr(
          html!(form([changeset: cs([email: "x"], action: nil)], [email()])),
          "form",
          "phx-submit"
        )

      assert [["push", _], ["focus", %{"to" => "#email"}]] = Jason.decode!(hidden)
    end

    test "a focus target id is escaped as a CSS selector" do
      tree =
        form([changeset: cs(a: "x")], [
          Widget.new("TextField", id: "1a.b", label: "A", field: "a")
        ])

      [submit] = attr(html!(tree), "form", "phx-submit")
      assert [_, ["focus", %{"to" => "#\\31 a\\.b"}]] = Jason.decode!(submit)
    end

    test "a focus target id is escaped like CSS.escape(): control characters, -digit, lone -" do
      for {id, selector} <- [
            {"-1x", "#-\\31 x"},
            {"-", "#\\-"},
            {"a\nb", "#a\\a b"},
            {"a\u007Fb", "#a\\7f b"},
            {"é x", "#é\\ x"},
            {"a-1_", "#a-1_"}
          ] do
        tree =
          form([changeset: cs(a: "x")], [Widget.new("TextField", id: id, label: "A", field: "a")])

        [submit] = attr(html!(tree), "form", "phx-submit")
        assert [_, ["focus", %{"to" => ^selector}]] = Jason.decode!(submit), inspect(id)
      end
    end

    test "focus order: fields, then summary links, then the submit button; no key or pointer bindings" do
      html = html!(form([changeset: cs(email: "x", size: "y")], [email(), radio("s", "s")]))

      focusable =
        doc(html)
        |> Floki.find("input, a, button, select")
        |> Enum.map(fn {tag, _, _} -> tag end)

      assert focusable == ~w(input input a a button)

      for banned <-
            ~w(tabindex phx-keydown phx-keyup phx-key= phx-click-away onpointer ontouch onmouse) do
        refute html =~ banned, banned
      end
    end

    test "the error set never changes which controls exist" do
      children = [
        email(),
        email(id: "password", label: "Password"),
        radio("s", "s"),
        radio("m", "m")
      ]

      ids = fn html ->
        doc(html) |> Floki.find("input, select, button") |> Enum.map(&Floki.attribute(&1, "id"))
      end

      before = ids.(html!(form([changeset: cs([email: "x"], action: nil)], children)))
      shown = ids.(html!(form([changeset: cs(email: "x", size: "y")], children)))
      assert before == shown
    end
  end

  describe "TestRenderer" do
    test "the field to error mapping equals the HTML output" do
      tree =
        form([changeset: cs(email: "blank", size: "pick", base: "oops")], [
          email(),
          email(id: "password", label: "Password", error: "app"),
          radio("s", "s"),
          radio("m", "m")
        ])

      state = state(tree)
      html = html!(tree)

      for {id, error} <- error_map(TestRenderer.tree(state)) do
        info = TestRenderer.accessibility(state) |> Enum.find(&(&1.id == id))
        assert info.description == error, id
        assert info.state.invalid == (error != nil), id

        described = attr(html, "##{id}", "aria-describedby")

        if error do
          [error_id] = described
          [p] = Floki.find(doc(html), "p##{error_id}")
          assert Floki.text(p) == error, id
        else
          assert described == [], id
        end
      end
    end

    test "accessibility_problems/2 reports :missing_name for label \" \"" do
      state = state(form(label: " "))

      assert Enum.any?(
               accessibility_problems(state),
               &match?(%{reason: :missing_name, id: "f"}, &1)
             )
    end

    test "Ctrl+A on a Form action with a TextField inside is a :hotkey_conflict" do
      keymap = keymap!([[id: :send, label: "Send", hotkeys: %{web: "Ctrl+A"}]])
      tree = form([action: "send"], [email()])

      assert [%{reason: :hotkey_conflict, message: message}] =
               accessibility_problems(state(tree), keymap: keymap)

      assert message =~ "Control+A"
    end
  end

  describe "hotkeys (2.1.4)" do
    test "aria-keyshortcuts and the hint on the submit button" do
      html = html!(form(action: "send"), keymap: send_keymap())
      %{aria_keyshortcuts: aria, hotkey_text: text} = Keymap.describe(send_keymap(), :send, :web)

      assert attr(html, "button", "aria-keyshortcuts") == [aria]
      assert html =~ ~s(Send<kbd class="lvn-hotkey" aria-hidden="true">#{text}</kbd></button>)
    end

    test "turned off or disabled: neither; remapped: both change" do
      {:ok, off} = Keymap.disable(send_keymap(), :send, :web)
      {:ok, disabled} = Keymap.set_enabled(send_keymap(), :send, false)
      {:ok, remapped} = Keymap.remap(send_keymap(), :send, :web, "Ctrl+Shift+S")

      for keymap <- [off, disabled] do
        html = html!(form(action: "send"), keymap: keymap)
        refute html =~ "aria-keyshortcuts"
        refute html =~ "<kbd"
      end

      html = html!(form(action: "send"), keymap: remapped)
      assert attr(html, "button", "aria-keyshortcuts") == ["Control+Shift+S"]
      assert html =~ ~s(aria-hidden="true">Ctrl+Shift+S</kbd>)
    end

    test "a single-character hotkey on a Form action follows the R-061 rule" do
      keymap = keymap!([[id: :send, label: "Send", hotkeys: %{web: "/"}]])
      tree = form(action: "send")

      assert html!(tree, keymap: keymap) =~ ~s(aria-keyshortcuts="/")

      off = Keymap.disable_single_character(keymap)
      html = html!(tree, keymap: off)
      refute html =~ "aria-keyshortcuts"
      refute html =~ "<kbd"

      {:ok, remapped} = Keymap.remap(off, :send, :web, "Ctrl+K")
      assert html!(tree, keymap: remapped) =~ ~s(aria-keyshortcuts="Control+K")
    end
  end

  describe "end to end with a UI App" do
    setup do
      conn =
        build_conn()
        |> Plug.Test.init_test_session(%{})
        |> Plug.Conn.put_req_header("accept", "text/html")

      {:ok, view, _html} = live_isolated(conn, FormAppLive)
      send(view.pid, {:observe, self()})
      _ = render(view)
      {:ok, view: view}
    end

    defp page(view), do: Floki.parse_fragment!(render(view))

    defp fill(view) do
      enter_text(view, "email", "ann@example.com")
      enter_text(view, "password", "secret-password")
      toggle(view, "terms")
      toggle(view, "size-m")
      for _ <- 1..4, do: assert_receive({:lvn_event, _, _})
      view
    end

    defp warnings(fun), do: capture_log([level: :warning], fun)

    defp control_ids(view) do
      page(view)
      |> Floki.find("input, select, button")
      |> Enum.map(fn {tag, attrs, _} -> {tag, List.keyfind(attrs, "id", 0)} end)
    end

    @submit %Event{event: :on_submit, widget_id: "signup", widget_type: "Form", value: nil}

    test "valid: submit_form/2 delivers exactly one on_submit", %{view: view} do
      fill(view)
      submit_form(view, "signup")

      assert_receive {:lvn_event, "signup", @submit}
      refute_receive {:lvn_event, _, _}
    end

    test "valid: Enter in the email field (render_submit of the <form>) delivers the same", %{
      view: view
    } do
      fill(view)
      view |> element("form#signup") |> render_submit(%{"email" => "ann@example.com"})

      assert_receive {:lvn_event, "signup", @submit}
      refute_receive {:lvn_event, _, _}
    end

    test "invalid: submit_form/2, Enter and a forged push deliver nothing and log nothing", %{
      view: view
    } do
      log =
        warnings(fn ->
          submit_form(view, "signup")
          view |> element("form#signup") |> render_submit(%{"email" => ""})

          render_hook(view, "signup", %{"lvn_widget" => "signup", "lvn_event" => "on_submit"})
        end)

      refute_receive {:lvn_event, _, _}
      refute log =~ "[warning]"
      assert log == ""
    end

    test "after a blocked submit with action nil, every error, the summary and aria-invalid show",
         %{view: view} do
      assert FormAppLive.changeset(%{email: "", password: "", terms: false, size: nil}, false).action ==
               nil

      before = render(view)
      refute before =~ "aria-invalid"
      refute before =~ "role=\"alert\""
      assert_widget(view, id: "email", state: [invalid: false], description: nil)

      submit_form(view, "signup")
      refute_receive {:lvn_event, _, _}

      html = render(view)

      for id <- ~w(email password terms size-s size-m size-l) do
        assert Floki.attribute(page(view), "##{id}", "aria-invalid") == ["true"], id
      end

      assert html =~ ~s(<p class="lvn-form__error" id="email-error">can&#39;t be blank</p>)
      assert html =~ ~s(<p class="lvn-form__error" id="password-error">can&#39;t be blank</p>)
      assert html =~ ~s(<p class="lvn-form__error" id="terms-error">must be accepted</p>)
      assert html =~ ~s(<p class="lvn-form__error" id="size-l-error">can&#39;t be blank</p>)

      assert Floki.attribute(page(view), "input[type=radio]", "aria-describedby") ==
               ~w(size-l-error size-l-error size-l-error)

      assert [{"div", attrs, _}] = Floki.find(page(view), ".lvn-form__summary")
      assert {"role", "alert"} in attrs

      assert html =~
               ~s(<a class="lvn-form__summary-link" href="#email">Email: can&#39;t be blank</a>)
    end

    test "after the data is fixed, the same submit_form/2 delivers", %{view: view} do
      submit_form(view, "signup")
      refute_receive {:lvn_event, _, _}

      send(view.pid, {:set_data, %{email: "a@b.c", password: "12345678", terms: true, size: "s"}})
      assert Floki.attribute(page(view), "button", "aria-disabled") == []
      refute render(view) =~ "role=\"alert\""

      submit_form(view, "signup")
      assert_receive {:lvn_event, "signup", @submit}
    end

    test "the set of controls is the same before and after errors appear", %{view: view} do
      before = control_ids(view)
      assert Enum.map(before, &elem(&1, 0)) == ~w(input input input input input input button)

      submit_form(view, "signup")
      assert control_ids(view) == before

      enter_text(view, "email", "x")
      assert_receive {:lvn_event, "email", _}
      assert control_ids(view) == before
    end

    test "on_change inside the Form: enter_text/3 and the lvn_value_name wire", %{view: view} do
      enter_text(view, "email", "ann")

      assert_receive {:lvn_event, "email",
                      %Event{
                        event: :on_change,
                        widget_id: "email",
                        widget_type: "TextField",
                        value: "ann"
                      }}

      # The browser sends the form fields by name plus the push value,
      # which names the field holding the value.
      render_hook(view, "email", %{
        "lvn_widget" => "email",
        "lvn_event" => "on_change",
        "lvn_value_name" => "email",
        "email" => "bea@example.com",
        "password" => ""
      })

      assert_receive {:lvn_event, "email", %Event{value: "bea@example.com"}}
      assert_widget(view, id: "email", value: "bea@example.com")

      [{"input", attrs, _}] = Floki.find(page(view), "#email")
      {"phx-change", change} = List.keyfind(attrs, "phx-change", 0)

      assert [["push", %{"event" => "email", "value" => value}]] = Jason.decode!(change)

      assert value == %{
               "lvn_event" => "on_change",
               "lvn_value_name" => "email",
               "lvn_widget" => "email"
             }
    end

    test "accessibility: role, name, invalid state and description (4.1.2, 3.3.1)", %{view: view} do
      assert_widget(view, id: "signup", role: :form, name: "Sign up")
      assert Floki.attribute(page(view), "form", "aria-label") == ["Sign up"]

      assert_widget(view,
        id: "email",
        role: :textbox,
        name: "Email",
        state: [invalid: false],
        description: nil
      )

      enter_text(view, "email", "")
      assert_receive {:lvn_event, "email", _}

      assert_widget(view,
        id: "email",
        role: :textbox,
        name: "Email",
        state: [invalid: true],
        description: "can't be blank"
      )

      assert Floki.attribute(page(view), "#email", "aria-describedby") == ["email-error"]
      assert Floki.attribute(page(view), "#email", "aria-label") == []

      error =
        assert_raise ExUnit.AssertionError, fn ->
          assert_widget(view, id: "email", description: "nope")
        end

      assert error.message =~ "description"
    end

    test "assert_accessible/1 passes valid, invalid hidden and invalid shown", %{view: view} do
      # Invalid, errors hidden.
      assert_accessible(view)
      assert Floki.attribute(page(view), "button", "aria-disabled") == ["true"]

      # Invalid, errors shown.
      submit_form(view, "signup")
      assert render(view) =~ "role=\"alert\""
      assert_accessible(view)

      # Valid.
      send(view.pid, {:set_data, %{email: "a@b.c", password: "12345678", terms: true, size: "s"}})
      assert Floki.attribute(page(view), "button", "aria-disabled") == []
      assert_accessible(view)
    end

    test "hotkey: valid delivers like a click, invalid is blocked, stale is :stale_hotkey", %{
      view: view
    } do
      %{aria_keyshortcuts: aria, hotkey_text: text} =
        Keymap.describe(FormAppLive.default_keymap(), :submit_signup, :web)

      assert Floki.attribute(page(view), "button", "aria-keyshortcuts") == [aria]
      assert render(view) =~ ~s(<kbd class="lvn-hotkey" aria-hidden="true">#{text}</kbd></button>)

      [submit] = Floki.attribute(page(view), "form", "phx-submit")
      [["push", %{"event" => event, "value" => value}] | _] = Jason.decode!(submit)
      hotkey = Map.put(value, "lvn_hotkey", aria)

      log = warnings(fn -> render_hook(view, event, hotkey) end)
      refute_receive {:lvn_event, _, _}
      assert log == ""

      fill(view)
      render_hook(view, event, hotkey)
      assert_receive {:lvn_event, "signup", @submit}

      send(view.pid, {:remap, "Ctrl+Shift+Enter"})
      assert Floki.attribute(page(view), "button", "aria-keyshortcuts") == ["Control+Shift+Enter"]

      log = warnings(fn -> render_hook(view, event, hotkey) end)
      refute_receive {:lvn_event, _, _}
      assert log =~ ":stale_hotkey"

      send(view.pid, {:set_enabled, :submit_signup, false})
      html = render(view)
      refute html =~ "aria-keyshortcuts"
      refute html =~ "<kbd"

      log =
        warnings(fn ->
          render_hook(view, event, Map.put(value, "lvn_hotkey", "Control+Shift+Enter"))
        end)

      refute_receive {:lvn_event, _, _}
      assert log =~ ":stale_hotkey"

      # A click still works with the action off.
      submit_form(view, "signup")
      assert_receive {:lvn_event, "signup", @submit}
    end
  end
end
