defmodule LiveViewNative.UI.Test do
  @moduledoc """
  Widget-level test helpers for UI Apps (`use LiveViewNative.UI.App`).

  A test names widgets by `id` and checks them by type, text, props and
  accessibility semantics. It does not use CSS selectors or `phx-*`
  attributes. So the test stays valid for every renderer, not only for the
  HTML that `LiveViewNative.UI.HTMLRenderer` produces today. See
  `docs/adr/R-010.md`.

  ## Setup

  Add `use LiveViewNative.UI.Test` to the test module. Do not use
  `import LiveViewNative.UI.Test`: `Kernel.tap/2` is imported by default,
  so a plain import makes every `tap/2` call an ambiguous-call compile
  error. `use` imports this module and excludes `Kernel.tap/2`. Call
  `Kernel.tap/2` qualified if you still need it.

  ## Example

      defmodule MyAppWeb.CounterTest do
        use ExUnit.Case
        use LiveViewNative.UI.Test

        import Phoenix.ConnTest
        import Phoenix.LiveViewTest

        @endpoint MyAppWeb.Endpoint

        test "tapping + increments the count" do
          {:ok, view, _html} = live(build_conn(), "/ui/counter")

          assert_widget(view, id: "count", role: :text, name: "0")
          assert_widget(view, id: "inc", role: :button, name: "+", state: [disabled: false])

          view
          |> tap("inc")
          |> assert_widget(id: "count", text: "1")
        end
      end

  ## Targets

  Every helper takes a target as its first argument:

    * a `%Phoenix.LiveViewTest.View{}` of a LiveView that uses
      `LiveViewNative.UI.App`. The helpers see the same tree the app renders
      and decodes events against: validated, with prop defaults filled in
      and with disabled actions applied. All four helpers work on it.
    * a `%LiveViewNative.UI.TestRenderer{}` state. Only `find/2` and
      `assert_widget/2` work on it, and they see the tree exactly as given
      to `LiveViewNative.UI.TestRenderer.render/2`, without defaults. A
      renderer state has no app to receive events, so `tap/2` and
      `enter_text/3` raise `ArgumentError`.

  Any other value raises `ArgumentError`.

  ## Accessibility

    * `tap/2` clicks the rendered element through its `phx-click`. On the
      native `<button>` that `HTMLRenderer` renders, a pointer click, Enter
      and Space fire the same event, so one helper stands for all three
      (WCAG 2.1.1).
    * `tap/2` and `enter_text/3` refuse a widget whose declared `disabled`
      state is `true` and fail with a message that says "disabled". A
      screen reader announces such a control as unavailable, and the server
      ignores events from it (WCAG 4.1.2).
    * `assert_widget/2` checks the `:role`, `:name`, `:value` and `:state`
      that assistive technology is given, from the widget's
      `LiveViewNative.UI.WidgetDef` accessibility declaration through
      `LiveViewNative.UI.TestRenderer.accessibility/1` (WCAG 1.3.1, 4.1.2).
  """

  alias LiveViewNative.UI.{App, TestRenderer, Widget}

  @typedoc "What a helper acts on. See \"Targets\" in the module documentation."
  @type target :: %Phoenix.LiveViewTest.View{} | TestRenderer.t()

  @typedoc "Returned unchanged from `tap/2` and `enter_text/3` when the handler redirects."
  @type redirect :: {:error, {:redirect | :live_redirect, map()}}

  @expectation_keys [:id, :type, :text, :props, :role, :name, :value, :state]
  @accessibility_keys [:role, :name, :value, :state]

  @doc """
  Imports this module without `Kernel.tap/2`.

  Expands to `import Kernel, except: [tap: 2]` and
  `import LiveViewNative.UI.Test`.
  """
  defmacro __using__(_opts) do
    quote do
      import Kernel, except: [tap: 2]
      import LiveViewNative.UI.Test
    end
  end

  @doc """
  Returns the widget whose `id` is `id`, or `nil`.

  Searches the tree in pre-order. A non-binary `id` returns `nil`. Raises
  `ArgumentError` when `target` is not a target (see the module
  documentation).

      assert %LiveViewNative.UI.Widget{children: ["0"]} = find(view, "count")
      refute find(view, "missing")
  """
  @spec find(target(), term()) :: Widget.t() | nil
  def find(target, id) do
    case resolve!(target, "find/2") do
      {:view, _view, _module, tree} ->
        find_in(tree, id)

      {:renderer, state} ->
        case TestRenderer.find(state, id) do
          {:ok, widget} -> widget
          :error -> nil
        end
    end
  end

  @doc """
  Presses the widget with `id`, the way a pointer, Enter or Space would.

  Raises `ExUnit.AssertionError`, without sending anything, when no widget
  has `id`, when the widget's definition does not declare `:on_press` or
  the tree does not bind it, or when the widget's declared `disabled` state
  is `true`.

  Otherwise it clicks the rendered element `[id="<id>"]` with
  `Phoenix.LiveViewTest.render_click/1`, so the rendered wiring is
  exercised and `handle_event/3` receives the same
  `%LiveViewNative.UI.Event{}` as a real click. Returns `view`, or the
  `{:error, {kind, opts}}` tuple of `render_click/1` when the handler
  redirects.

  Raises `ArgumentError` for a `LiveViewNative.UI.TestRenderer` state or
  any other value that is not a UI App view.
  """
  @spec tap(%Phoenix.LiveViewTest.View{}, String.t()) ::
          %Phoenix.LiveViewTest.View{} | redirect()
  def tap(view, id) do
    {view, module, tree} = view_target!(view, "tap/2")
    widget = fetch_widget!(tree, id, "tap/2")
    definition = definition(module, widget.type)

    unless bound?(widget, definition, :on_press) do
      fail!("tap/2: widget #{inspect(id)} (#{widget.type}) has no bound on_press")
    end

    if disabled?(widget, definition) do
      fail!("tap/2: widget #{inspect(id)} is disabled")
    end

    view
    |> Phoenix.LiveViewTest.element(~s([id="#{escape(id)}"]))
    |> Phoenix.LiveViewTest.render_click()
    |> result(view)
  end

  @doc """
  Replaces the text of the widget with `id` with `text`.

  Raises `ArgumentError` when `text` is not a binary, or when `view` is not
  a UI App view. Raises `ExUnit.AssertionError`, without sending anything,
  when no widget has `id`, when the widget does not declare and bind
  `:on_change` with `value: :string`, or when it is disabled.

  Otherwise it sends the widget event wire format (`"lvn_widget"`,
  `"lvn_event" => "on_change"`, `"value" => text`) to the bound handler
  with `Phoenix.LiveViewTest.render_hook/3`, so `handle_event/3` receives
  `%LiveViewNative.UI.Event{event: :on_change, value: text}`. Returns
  `view`, or the redirect tuple as `tap/2` does.
  """
  @spec enter_text(%Phoenix.LiveViewTest.View{}, String.t(), String.t()) ::
          %Phoenix.LiveViewTest.View{} | redirect()
  def enter_text(view, id, text) do
    {view, module, tree} = view_target!(view, "enter_text/3")

    unless is_binary(text) do
      raise ArgumentError, "enter_text/3 expects text to be a string, got: #{inspect(text)}"
    end

    widget = fetch_widget!(tree, id, "enter_text/3")
    definition = definition(module, widget.type)

    unless bound?(widget, definition, :on_change) and
             definition.events.on_change.value == :string do
      fail!(
        "enter_text/3: widget #{inspect(id)} (#{widget.type}) has no bound on_change " <>
          "with a string value"
      )
    end

    if disabled?(widget, definition) do
      fail!("enter_text/3: widget #{inspect(id)} is disabled")
    end

    view
    |> Phoenix.LiveViewTest.render_hook(widget.events.on_change, __change_params__(id, text))
    |> result(view)
  end

  @doc false
  # The params `enter_text/3` sends. Public so the tests decode exactly
  # these params (docs/adr/R-010.md, section 5).
  @spec __change_params__(String.t(), String.t()) :: %{String.t() => String.t()}
  def __change_params__(id, text) do
    %{"lvn_widget" => id, "lvn_event" => "on_change", "value" => text}
  end

  @doc """
  Asserts that the widget with the given `:id` matches `expectations`.

  `expectations` is a keyword list. `:id` is required. The optional keys
  are:

    * `:type` - the widget type, for example `"Button"`;
    * `:text` - every text node under the widget in pre-order, joined with
      `" "`;
    * `:props` - a keyword list; every listed prop must be equal, unlisted
      props are ignored;
    * `:role`, `:name`, `:value` - what assistive technology is told, from
      `LiveViewNative.UI.TestRenderer.accessibility/1`;
    * `:state` - a keyword list of accessibility states, compared like
      `:props`.

  All values are compared with `==`. Returns the widget on success. On
  failure it raises one `ExUnit.AssertionError` that lists every
  mismatched key with its expected and actual value, or says that no
  widget has the id.

  Raises `ArgumentError` for a missing `:id`, an unknown key, a `:props` or
  `:state` that is not a keyword list, or a target that is not a target.
  Asking for an accessibility key on a `LiveViewNative.UI.TestRenderer`
  state rendered without `:defs` raises `ArgumentError`, as
  `accessibility/1` does.

      assert_widget(view, id: "inc", role: :button, name: "+", state: [disabled: false])
      assert_widget(view, id: "count", text: "1")
  """
  @spec assert_widget(target(), keyword()) :: Widget.t()
  def assert_widget(target, expectations) do
    resolved = resolve!(target, "assert_widget/2")
    id = validate_expectations!(expectations)

    widget =
      case resolved do
        {:view, _view, _module, tree} -> find_in(tree, id)
        {:renderer, state} -> find(state, id)
      end

    unless widget do
      fail!("assert_widget/2: no widget has id #{inspect(id)}")
    end

    info =
      if Enum.any?(expectations, fn {key, _} -> key in @accessibility_keys end) do
        node_info!(resolved, id)
      end

    mismatches =
      expectations
      |> Enum.reject(fn {key, _} -> key == :id end)
      |> Enum.flat_map(&mismatches(&1, widget, info))

    if mismatches != [] do
      fail!(
        "assert_widget/2: widget #{inspect(id)} does not match:\n" <>
          Enum.join(mismatches, "\n")
      )
    end

    widget
  end

  # Targets

  defp resolve!(%Phoenix.LiveViewTest.View{module: module, pid: pid} = view, fun) do
    if is_atom(module) and Code.ensure_loaded?(module) and
         function_exported?(module, :__lvn_ui_app__, 0) do
      {:view, view, module, App.__tree__(module, live_assigns!(pid))}
    else
      raise ArgumentError,
            "#{fun} expects a view of a LiveView that uses LiveViewNative.UI.App, " <>
              "got a view of #{inspect(module)}"
    end
  end

  defp resolve!(%TestRenderer{} = state, _fun), do: {:renderer, state}

  defp resolve!(other, fun) do
    raise ArgumentError,
          "#{fun} expects a %Phoenix.LiveViewTest.View{} of a LiveViewNative.UI.App " <>
            "or a %LiveViewNative.UI.TestRenderer{} state, got: #{inspect(other)}"
  end

  defp view_target!(target, fun) do
    case resolve!(target, fun) do
      {:view, view, module, tree} ->
        {view, module, tree}

      {:renderer, _state} ->
        raise ArgumentError,
              "#{fun}: a TestRenderer state has no app to receive events; " <>
                "pass a LiveView of a LiveViewNative.UI.App"
    end
  end

  # Depends on Phoenix LiveView's internal channel state: the channel
  # process's state is a map whose :socket holds the LiveView socket. This
  # is the only place that reads it. `:sys.get_state/1` is a call to the
  # LiveView process, so every message sent to it before is handled first.
  defp live_assigns!(pid), do: :sys.get_state(pid).socket.assigns

  # Tree access

  defp find_in(tree, id) when is_binary(id), do: do_find(tree, id)
  defp find_in(_tree, _id), do: nil

  defp do_find(%Widget{id: id} = widget, id), do: widget

  defp do_find(%Widget{children: children}, id) do
    Enum.find_value(children, &do_find(&1, id))
  end

  defp do_find(_text, _id), do: nil

  defp fetch_widget!(tree, id, fun) do
    find_in(tree, id) || fail!("#{fun}: no widget has id #{inspect(id)}")
  end

  defp definition(module, type) do
    %{widgets: widgets} = module.__lvn_ui_app__()

    Enum.find_value(widgets, fn widget_module ->
      definition = widget_module.__widget_def__()
      if definition.type == type, do: definition
    end)
  end

  defp bound?(%Widget{events: events}, %{events: declared}, event) do
    is_map_key(declared, event) and is_map_key(events, event)
  end

  defp bound?(_widget, _definition, _event), do: false

  # The same rule as `LiveViewNative.UI.Event.decode/3`: the prop named by
  # the declared `disabled` accessibility state, or its default, is `true`.
  defp disabled?(
         %Widget{props: props},
         %{accessibility: %{state: %{disabled: {:prop, prop}}}} = d
       ) do
    case Map.get(props, prop) do
      nil ->
        match?(%{has_default: true, default: true}, Enum.find(d.props, &(&1.name == prop)))

      value ->
        value === true
    end
  end

  defp disabled?(_widget, _definition), do: false

  # `"` and `\` are escaped so the id stays inside the quoted attribute value.
  defp escape(id) do
    id
    |> String.replace("\\", "\\\\")
    |> String.replace("\"", "\\\"")
  end

  defp result(html, view) when is_binary(html), do: view

  defp result({:error, {kind, _opts}} = redirect, _view) when kind in [:redirect, :live_redirect],
    do: redirect

  # assert_widget/2

  defp validate_expectations!(expectations) do
    unless is_list(expectations) and Keyword.keyword?(expectations) do
      raise ArgumentError,
            "assert_widget/2 expects a keyword list of expectations, got: " <>
              inspect(expectations)
    end

    case Keyword.keys(expectations) -- @expectation_keys do
      [] ->
        :ok

      [key | _] ->
        raise ArgumentError,
              "unknown key #{inspect(key)} for assert_widget/2, allowed keys: " <>
                inspect(@expectation_keys)
    end

    for key <- [:props, :state], Keyword.has_key?(expectations, key) do
      value = Keyword.fetch!(expectations, key)

      unless is_list(value) and Keyword.keyword?(value) do
        raise ArgumentError,
              "assert_widget/2 expects #{inspect(key)} to be a keyword list, got: " <>
                inspect(value)
      end
    end

    case Keyword.fetch(expectations, :id) do
      {:ok, id} -> id
      :error -> raise ArgumentError, "assert_widget/2 requires an :id expectation"
    end
  end

  defp node_info!({:view, _view, module, tree}, id) do
    %{widgets: widgets} = module.__lvn_ui_app__()

    case TestRenderer.render(tree, defs: widgets) do
      {:ok, state} -> node_info!({:renderer, state}, id)
      {:error, errors} -> raise App.RenderError, module: module, errors: errors
    end
  end

  defp node_info!({:renderer, state}, id) do
    state
    |> TestRenderer.accessibility()
    |> Enum.find(&(&1.id == id))
  end

  defp mismatches({:type, expected}, widget, _info), do: compare(:type, expected, widget.type)
  defp mismatches({:text, expected}, widget, _info), do: compare(:text, expected, text_of(widget))
  defp mismatches({:role, expected}, _widget, info), do: compare(:role, expected, info.role)
  defp mismatches({:name, expected}, _widget, info), do: compare(:name, expected, info.name)
  defp mismatches({:value, expected}, _widget, info), do: compare(:value, expected, info.value)

  defp mismatches({:props, expected}, widget, _info) do
    Enum.flat_map(expected, fn {key, value} ->
      compare("props #{inspect(key)}", value, Map.get(widget.props, key))
    end)
  end

  defp mismatches({:state, expected}, _widget, info) do
    Enum.flat_map(expected, fn {key, value} ->
      compare("state #{inspect(key)}", value, Map.get(info.state, key))
    end)
  end

  defp compare(_label, expected, actual) when expected == actual, do: []

  defp compare(label, expected, actual) when is_atom(label),
    do: compare(inspect(label), expected, actual)

  defp compare(label, expected, actual) do
    ["  #{label} expected #{inspect(expected)}, got #{inspect(actual)}"]
  end

  # The same rule as `LiveViewNative.UI.TestRenderer.text/1`, for one widget.
  defp text_of(widget) do
    widget
    |> collect_text([])
    |> Enum.reverse()
    |> Enum.join(" ")
  end

  defp collect_text(text, acc) when is_binary(text), do: [text | acc]

  defp collect_text(%Widget{children: children}, acc) do
    Enum.reduce(children, acc, &collect_text/2)
  end

  defp fail!(message), do: raise(ExUnit.AssertionError, message: message)
end
