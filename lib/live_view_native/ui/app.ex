defmodule LiveViewNative.UI.App do
  @moduledoc """
  Renders a `LiveViewNative.UI.Widget` tree as HTML inside a Phoenix
  LiveView.

  This module connects the ADR 0001 pipeline to Phoenix LiveView. A LiveView
  that uses it implements `c:widget_tree/1` instead of
  `c:Phoenix.LiveView.render/1`. The tree is rendered with
  `LiveViewNative.UI.HTMLRenderer`, LiveView sends the HTML to the browser,
  and LiveView's DOM patching updates the page, matching elements by `id`.
  See `docs/adr/R-008.md`.

  ## Usage

  Add `use LiveViewNative.UI.App` after `use Phoenix.LiveView`:

      defmodule MyAppWeb.CounterLive do
        use MyAppWeb, :live_view
        use LiveViewNative.UI.App, title: "Counter"

        alias LiveViewNative.UI.Widget

        def mount(_params, _session, socket), do: {:ok, assign(socket, count: 0)}

        @impl LiveViewNative.UI.App
        def widget_tree(assigns) do
          Widget.new("Column", [], [
            Widget.new("Text", [id: "count"], [to_string(assigns.count)])
          ])
        end
      end

  `c:widget_tree/1` returns either a `%LiveViewNative.UI.Widget{}` or a
  `~LVN` template:

      import LiveViewNative.Component, only: [sigil_LVN: 2]

      def widget_tree(assigns) do
        ~LVN\"""
        <Column><Text id="count">{@count}</Text></Column>
        \"""
      end

  ## Options

  Options are checked at compile time. Anything wrong raises
  `ArgumentError` with a message that names the problem.

    * `:widgets` - a literal list of modules that
      `use LiveViewNative.UI.WidgetDef`. It is the only source of widget
      types a `~LVN` template may use and the definitions a `%Widget{}` tree
      is checked against. The default is `LiveViewNative.UI.Widgets.core/0`.
      Each module must declare a type from `LiveViewNative.UI.Widgets.core/0`,
      because `LiveViewNative.UI.HTMLRenderer` renders only those, and no two
      modules may declare the same type.
    * `:title` - optional non-blank text. When set, an `on_mount` hook
      assigns it to `:page_title` unless `:page_title` is already assigned.
      A `mount/3` that assigns its own `:page_title` overrides it.

  `use LiveViewNative.UI.App` before `use Phoenix.LiveView` also raises
  `ArgumentError`.

  ## How rendering works

  `use LiveViewNative.UI.App` defines `render/1` for you. On every LiveView
  render it:

    1. calls `c:widget_tree/1` with the assigns;
    2. converts a `%Phoenix.LiveView.Rendered{}` with
       `LiveViewNative.UI.Template.to_widget/2`, or checks a `%Widget{}` with
       `LiveViewNative.UI.WidgetDef.validate_tree/2`, using `:widgets`;
    3. renders the tree with `LiveViewNative.UI.HTMLRenderer.render/2`;
    4. raises `LiveViewNative.UI.App.RenderError` if step 2 or 3 failed;
    5. returns `<div class="lvn-app">…</div>`, whose content is exactly
       `LiveViewNative.UI.HTMLRenderer.html/1` of the tree.

  The whole tree is rendered on every update. The widget HTML is one dynamic
  value, so LiveView sends all of it on each change, and the browser patches
  only the elements that changed.

  ## Errors

    * An invalid tree raises `LiveViewNative.UI.App.RenderError` from
      `render/1`. Its `errors` are the ones returned by `Template`,
      `WidgetDef` or `HTMLRenderer`, unchanged. The LiveView process crashes
      and LiveView recovers in its usual way.
    * A `c:widget_tree/1` result that is neither a `%Widget{}` nor a
      `%Phoenix.LiveView.Rendered{}` raises `ArgumentError`.
    * A module that defines `render/1` itself, or has a colocated
      `.html.heex` template, fails to compile with `CompileError`.

  ## Serving the stylesheet

  The HTML is styled by `priv/static/live_view_native_ui.css` of the
  `:live_view_native` application
  (`LiveViewNative.UI.HTMLRenderer.stylesheet_path/0`). Serve it from your
  endpoint:

      plug Plug.Static,
        at: "/live_view_native_ui",
        from: {:live_view_native, "priv/static"},
        only: ~w(live_view_native_ui.css)

  and link it in your root layout with `stylesheet/1`:

      <!DOCTYPE html>
      <html lang="en">
        <head>
          <LiveViewNative.UI.App.stylesheet />
          <.live_title>{assigns[:page_title]}</.live_title>
        </head>
        <body>
          <main>{@inner_content}</main>
        </body>
      </html>

  `lang` and `<main>` are recommended practice. They belong to your root
  layout, not to this module.

  ## Accessibility

  This module adds no widget. It makes sure that the HTML of
  `LiveViewNative.UI.HTMLRenderer`, and so its WCAG 2.1 AA semantics, reach
  the browser unchanged. Covered:

    * **Role, name and state (1.3.1, 4.1.2).** The `lvn-app` wrapper is a
      plain `<div>` with only `class="lvn-app"`: no `role`, no `aria-*` and
      no `tabindex`. Widgets keep their native elements, so a `Button` is a
      `<button>` named by its label, with the native `disabled` attribute.
      A `Text` value is read from the DOM text.
    * **Keyboard and focus order (2.1.1, 2.1.2, 2.4.3).** Every enabled
      button is a native `<button>`, reachable with Tab and activated with
      Enter or Space without script. No `tabindex` and no key handler is
      added, so the keyboard cannot be trapped. Tab order is the tree's
      pre-order.
    * **Focus across updates (2.4.3).** Keyed widgets keep their `id` across
      renders, so LiveView's DOM patching updates the same element and focus
      stays on it.
    * **Page titled (2.4.2).** `:title` gives every page a `:page_title`,
      which the root layout shows in `<title>`.
    * **Focus visible, contrast, resize and reflow (2.4.7, 1.4.3, 1.4.11,
      1.4.4, 1.4.10).** `stylesheet/1` links the `HTMLRenderer` stylesheet
      unchanged. The wrapper has no `style` attribute and this module adds no
      CSS.

  Not applicable here, or left to later items:

    * **Hotkeys (2.1.4)** are not applicable: no widget is bound to a
      `LiveViewNative.UI.Action`, and no `accesskey` or `aria-keyshortcuts`
      is emitted. Web hotkeys come in R-061.
    * **Status messages (4.1.3)** are not applicable: there are no live
      regions. Announcements come in R-063.
    * Widget events: R-009. Keeping focus when the focused element moves,
      is disabled or is removed: R-063. `assert_accessible/1`: R-062.
      Landmarks and the page `lang` in `Scaffold` and app layouts: R-030.
    * Real screen reader output in browsers and desktop WebViews is not
      verified by `mix test`: R-043 and R-044.
  """

  use Phoenix.Component

  alias LiveViewNative.UI.{HTMLRenderer, Template, Widget, WidgetDef, Widgets}
  alias LiveViewNative.UI.App.RenderError

  @allowed_opts [:widgets, :title]

  @default_href "/live_view_native_ui/live_view_native_ui.css"

  @doc """
  Returns the widget tree to render for `assigns`.

  Return a `%LiveViewNative.UI.Widget{}` built with
  `LiveViewNative.UI.Widget.new/3`, or a `~LVN` template.
  """
  @callback widget_tree(assigns :: map()) ::
              Widget.t() | Phoenix.LiveView.Rendered.t()

  @doc """
  Turns a LiveView into a UI App. See the module documentation for `opts`.

  Raises `ArgumentError` at compile time for an unknown option, a `:widgets`
  item that is not a widget definition, two items with the same type, a type
  that `LiveViewNative.UI.HTMLRenderer` cannot render, a blank `:title`, or
  when `use Phoenix.LiveView` has not been called first.
  """
  @spec __using__(keyword()) :: Macro.t()
  defmacro __using__(opts) do
    module = __CALLER__.module

    # The module body is not evaluated yet, so `@phoenix_live_opts` cannot be
    # read here. `use Phoenix.LiveView` imports `Phoenix.LiveView` (with its
    # `on_mount/1` macro) into the lexical environment, which can be checked.
    unless module && Keyword.has_key?(__CALLER__.macros, Phoenix.LiveView) do
      raise ArgumentError,
            "use LiveViewNative.UI.App must come after use Phoenix.LiveView in " <>
              inspect(module)
    end

    {widgets, title} = validate_opts!(opts, __CALLER__)

    title_hook =
      if title do
        quote do
          require Phoenix.LiveView
          Phoenix.LiveView.on_mount({LiveViewNative.UI.App, {:title, unquote(title)}})
        end
      end

    quote do
      @behaviour LiveViewNative.UI.App
      @lvn_ui_app %{widgets: unquote(widgets), title: unquote(title)}
      unquote(title_hook)
      @before_compile LiveViewNative.UI.App
    end
  end

  @doc false
  @spec __before_compile__(Macro.Env.t()) :: Macro.t()
  defmacro __before_compile__(env) do
    if Module.defines?(env.module, {:render, 1}) do
      raise CompileError,
        file: env.file,
        line: env.line,
        description:
          "#{inspect(env.module)} uses LiveViewNative.UI.App, which defines render/1 for you; " <>
            "implement widget_tree/1 instead of render/1 and remove any colocated " <>
            ".html.heex template"
    end

    quote generated: true do
      @doc false
      Kernel.def(__lvn_ui_app__(), do: @lvn_ui_app)

      @doc false
      Kernel.def(render(assigns), do: LiveViewNative.UI.App.__render__(__MODULE__, assigns))
    end
  end

  @doc false
  @spec on_mount({:title, String.t()}, term(), term(), Phoenix.LiveView.Socket.t()) ::
          {:cont, Phoenix.LiveView.Socket.t()}
  def on_mount({:title, title}, _params, _session, socket) do
    {:cont, assign_new(socket, :page_title, fn -> title end)}
  end

  @doc false
  @spec __render__(module(), map()) :: Phoenix.LiveView.Rendered.t()
  def __render__(module, assigns) do
    %{widgets: widgets} = module.__lvn_ui_app__()
    tree = module.widget_tree(assigns)

    with {:ok, filled} <- build_tree(module, tree, widgets),
         {:ok, state} <- HTMLRenderer.render(filled, []) do
      wrap(HTMLRenderer.html(state))
    else
      {:error, errors} -> raise RenderError, module: module, errors: errors
    end
  end

  @doc """
  Renders a `<link>` to the stylesheet that styles the widget HTML.

  `href` defaults to `"/live_view_native_ui/live_view_native_ui.css"`, the
  path that the `Plug.Static` line in the module documentation serves.

  ## Examples

      <LiveViewNative.UI.App.stylesheet />
      <LiveViewNative.UI.App.stylesheet href={~p"/assets/lvn.css"} />

  """
  @spec stylesheet(map()) :: Phoenix.LiveView.Rendered.t()
  attr(:href, :string,
    default: @default_href,
    doc: "the URL of the stylesheet"
  )

  def stylesheet(assigns) do
    ~H|<link rel="stylesheet" href={@href}>|
  end

  # Rendering

  defp build_tree(_module, %Phoenix.LiveView.Rendered{} = rendered, widgets) do
    Template.to_widget(rendered, widgets: widgets)
  end

  defp build_tree(_module, %Widget{} = widget, widgets) do
    WidgetDef.validate_tree(widget, widgets)
  end

  defp build_tree(module, other, _widgets) do
    raise ArgumentError,
          "#{inspect(module)}.widget_tree/1 must return a %LiveViewNative.UI.Widget{} or " <>
            "a ~LVN template, got: #{inspect(other)}"
  end

  defp wrap(html) do
    assigns = %{__changed__: nil, html: Phoenix.HTML.raw(html)}

    ~H|<div class="lvn-app">{@html}</div>|
  end

  # Compile-time option checks

  defp validate_opts!(opts, caller) do
    unless is_list(opts) and Keyword.keyword?(opts) do
      raise ArgumentError,
            "use LiveViewNative.UI.App expects a keyword list of options, got: " <>
              Macro.to_string(opts)
    end

    case Keyword.keys(opts) -- @allowed_opts do
      [] ->
        :ok

      [key | _] ->
        raise ArgumentError,
              "use LiveViewNative.UI.App got the unknown option #{inspect(key)}, " <>
                "allowed options are: #{inspect(@allowed_opts)}"
    end

    widgets =
      case Keyword.fetch(opts, :widgets) do
        {:ok, list} -> expand_widgets!(list, caller)
        :error -> Widgets.core()
      end

    check_widgets!(widgets)

    {widgets, check_title!(Keyword.get(opts, :title))}
  end

  defp expand_widgets!(list, caller) when is_list(list) do
    Enum.map(list, &Macro.expand(&1, caller))
  end

  defp expand_widgets!(other, _caller) do
    raise ArgumentError,
          "use LiveViewNative.UI.App expects :widgets to be a literal list of widget " <>
            "definition modules, got: #{Macro.to_string(other)}"
  end

  defp check_widgets!(widgets) do
    core_types = core_types()

    Enum.reduce(widgets, %{}, fn module, seen ->
      check_widget!(module)
      type = module.__widget_def__().type

      unless type in core_types do
        raise ArgumentError,
              "use LiveViewNative.UI.App: #{inspect(module)} in :widgets declares type " <>
                "#{inspect(type)}, but LiveViewNative.UI.HTMLRenderer renders only the types " <>
                "#{inspect(core_types)}"
      end

      case Map.fetch(seen, type) do
        {:ok, other} ->
          raise ArgumentError,
                "use LiveViewNative.UI.App: #{inspect(other)} and #{inspect(module)} in " <>
                  ":widgets both define type #{inspect(type)}, pass only one of them"

        :error ->
          Map.put(seen, type, module)
      end
    end)

    :ok
  end

  defp check_widget!(module) do
    unless is_atom(module) and match?({:module, _}, Code.ensure_compiled(module)) and
             function_exported?(module, :__widget_def__, 0) do
      raise ArgumentError,
            "use LiveViewNative.UI.App: #{format_item(module)} in :widgets is not a widget " <>
              "definition, add `use LiveViewNative.UI.WidgetDef, type: ...` to it"
    end
  end

  defp format_item(module) when is_atom(module), do: inspect(module)
  defp format_item(ast), do: Macro.to_string(ast)

  defp core_types, do: Enum.map(Widgets.core(), & &1.__widget_def__().type)

  defp check_title!(nil), do: nil

  defp check_title!(title) when is_binary(title) do
    if String.trim(title) == "" do
      raise_title!(title)
    else
      title
    end
  end

  defp check_title!(title), do: raise_title!(title)

  defp raise_title!(title) do
    raise ArgumentError,
          "use LiveViewNative.UI.App expects :title to be non-blank text, because every page " <>
            "needs a title that describes it (WCAG 2.4.2), got: #{format_title(title)}"
  end

  defp format_title(title) when is_binary(title), do: inspect(title)
  defp format_title(ast), do: Macro.to_string(ast)
end
