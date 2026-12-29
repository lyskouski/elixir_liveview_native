defmodule LiveViewNative.UI.HTMLRenderer do
  @moduledoc """
  A `LiveViewNative.UI.Renderer` that turns a widget tree of the core
  widgets into HTML.

  ADR 0001 fixes one pipeline: `~LVN` template, then a
  `LiveViewNative.UI.Widget` tree, then `LiveViewNative.UI.Diff` ops, then
  one renderer per platform. This is the renderer for the Web, and for the
  desktop, which shows the same HTML in a `:wx` WebView. It is pure: the
  state holds the tree and the HTML built from it, and every call returns a
  new state. `LiveViewNative.UI.App` delivers this HTML through a Phoenix
  LiveView, whose DOM patching updates the page in the browser. See
  `docs/adr/R-007.md` and `docs/adr/R-008.md`.

  It accepts only the widgets in `LiveViewNative.UI.Widgets.core/0`. Any
  other widget type is reported as `:unknown_widget_type`.

  ## Mapping

  The element names, class names and the `--lvn-spacing` custom property
  are a stable public contract. Renaming any of them is a breaking change.

  | Widget | Output | Prop → attribute |
  |---|---|---|
  | `Column` | `<div class="lvn-column">…children…</div>` | `spacing: n` → `style="--lvn-spacing:<n/16>rem"` |
  | `Row` | `<div class="lvn-row">…children…</div>` | `spacing: n` → `style="--lvn-spacing:<n/16>rem"` |
  | `Text` | `<span class="lvn-text">…children…</span>` | `font_size: n` → `style="font-size:<n/16>rem"` |
  | `Button` | `<button class="lvn-button lvn-button--<variant>" type="button">label</button>` | `disabled: true` → `disabled`; `width: n` → `style="width:<n/16>rem"` |

  Class names: `lvn-column`, `lvn-row`, `lvn-text`, `lvn-button`,
  `lvn-button--filled` and `lvn-button--outlined`.

    * **Attributes** come in a fixed order, `id`, `class`, `type`,
      `disabled`, `style`, `phx-click`, `phx-value-lvn_widget`,
      `phx-value-lvn_event`, each only when present. Values are
      double-quoted. `disabled` is written as the bare word.
    * **`id`:** a widget's non-nil `id` becomes the `id` attribute, without a
      prefix. Unkeyed widgets get no `id`.
    * **Text nodes** are emitted exactly as given, untrimmed. No whitespace
      is added between tags.
    * **Escaping:** every text node and attribute value goes through
      `Phoenix.HTML.Engine.html_escape/1`.
    * **Sizes:** integer props are CSS pixels at the default text size and
      are written as `n / 16` `rem`, with at most 4 decimals and no trailing
      zeros (`16` → `1rem`, `20` → `1.25rem`, `8` → `0.5rem`), so they follow
      the user's text size.
    * **Defaults** are applied before rendering, so a `Button` without
      `:variant` gets `lvn-button--filled`.
    * **Events.** An enabled `Button` with a bound `on_press` handler gets
      `phx-click="<handler>" phx-value-lvn_widget="<id>"
      phx-value-lvn_event="on_press"`, which is the wire format of
      `LiveViewNative.UI.Event`. A disabled `Button` gets no `phx-*`
      attribute. Only `phx-click` is emitted: it fires on pointer up and on
      Enter and Space of the native `<button>`. No key, mouse-down, pointer
      or touch binding and no `tabindex` is ever added. See
      `docs/adr/R-009.md`.
    * **A widget with events must have an `id`,** because events find their
      widget by id. A widget with a non-empty `events` map and `id: nil` is
      rejected with `:missing_id`.
    * **A `Button` must have no children.** Its visible text is its `label`,
      which is also its accessible name. A `Button` with any child is
      rejected with `:children_not_allowed`.
    * **A `Button` must have a non-blank `label`.** An empty or
      whitespace-only `label` would give a button with no accessible name
      (WCAG 4.1.2), so it is rejected with `:blank_label`.

  The styles for these classes are in
  `priv/static/live_view_native_ui.css`; `stylesheet_path/0` returns its
  path. `LiveViewNative.UI.App` documents how to serve it with `Plug.Static`,
  and `LiveViewNative.UI.App.stylesheet/1` links it.

  ## How it keeps the renderer contract

    * **(a) Round trip.** `apply_ops/2` applies the ops with
      `LiveViewNative.UI.Diff.patch/2` and renders the whole new tree, so
      `html/1` after `apply_ops(render(old), Diff.diff(old, new))` equals
      `html/1` after `render(new)`.
    * **(b) Identity.** A keyed widget keeps the same `id` attribute after an
      `:update` or `:move`, and its element sits at the node's new position.
      `LiveViewNative.UI.App` delivers the HTML through LiveView, whose DOM
      patching matches elements by `id`, so the same DOM element, and so
      keyboard focus, is kept when it is updated. Focus after a move or a
      removal is focus management (R-063).
    * **(c) Accessibility.** Each widget maps to the native HTML element for
      its declared role (`docs/adr/R-059.md`, "Web"), so the browser exposes
      role, name and state with no ARIA. See "Accessibility" below.
    * **(d) Errors.** The state is a plain struct. On `{:error, _}` the
      caller keeps its old state, whose `html/1` is unchanged.

  ## Examples

      iex> alias LiveViewNative.UI.{HTMLRenderer, Widget}
      iex> HTMLRenderer.render_to_string(Widget.new("Button", label: "Save"))
      {:ok, ~s(<button class="lvn-button lvn-button--filled" type="button">Save</button>)}

  ## Accessibility

  Covered by this module (WCAG 2.1 AA):

    * **Role, name and state (1.3.1, 4.1.2).** `Button` is a native
      `<button>`, named by its text content (the `label`), with the native
      `disabled` attribute. `Text` is a `<span>` whose text is read in
      place. `Column` and `Row` are `<div>` with no role of their own. No
      `role` and no `aria-label` attribute is emitted.
    * **Label in name (2.5.3).** A `Button`'s visible text is exactly its
      `label`, which is its accessible name. A blank `label` is rejected,
      so no button is rendered without a name (4.1.2).
    * **Keyboard (2.1.1, 2.1.2).** Every enabled `Button` is a native
      `<button type="button">`: it is in the tab order and activates with
      Enter and Space without script. No `tabindex` and no key handlers are
      emitted, so nothing can trap focus. A bound `on_press` uses only
      `phx-click`, which the browser fires for Enter and Space too, and which
      fires on pointer up, so a press can be cancelled (2.5.2). Binding adds
      no `role` or `aria-*` attribute and does not change the button's text.
      A disabled button emits no `phx-*` attribute, and its events are also
      rejected on the server (`LiveViewNative.UI.Event`).
    * **Meaningful order (1.3.2, 2.4.3).** Document order, and so tab order,
      is the widget tree's pre-order.
    * **Focus visible, contrast, not color alone, resize and reflow (2.4.7,
      1.4.3, 1.4.11, 1.4.1, 1.4.4, 1.4.10).** The stylesheet gives buttons a
      2px focus outline, colors with at least 4.5:1 for text and 3:1 for
      boundaries and the focus ring, a dashed border for disabled buttons,
      sizes in `rem`, no fixed button height and wrapping rows.

  Not applicable here, or left to later items:

    * **Hotkeys (2.1.4)** are not applicable: no `Button` is bound to a
      `LiveViewNative.UI.Action` yet. `aria-keyshortcuts` and Web hotkeys
      come in R-061. No `accesskey` is emitted.
    * **Status messages (4.1.3)** are not applicable: there are no live
      regions. Announcements come in R-063.
    * Keeping focus on a moved element in the live DOM, and moving focus
      after the focused element is removed: R-063. `LiveViewNative.UI.App`
      delivers the HTML through LiveView's DOM patching, which matches
      elements by `id`.
    * Decorative widgets (`aria-hidden`): R-020 to R-034. None of the four
      core widgets is decorative.
    * A reusable `assert_accessible/1`: R-062. Dark mode and themes: R-016
      and Phase 3.
  """

  @behaviour LiveViewNative.UI.Renderer

  alias LiveViewNative.UI.{Diff, Widget, WidgetDef, Widgets}

  defstruct tree: nil, html: ""

  @typedoc "The renderer state: the tree as given or patched and its HTML."
  @type t :: %__MODULE__{tree: Widget.t(), html: String.t()}

  @typedoc "Returned for a `Button` that has children."
  @type children_error :: %{
          path: Widget.path(),
          field: :children,
          reason: :children_not_allowed,
          message: String.t()
        }

  @typedoc "Returned for a `Button` whose `label` is empty or only whitespace."
  @type blank_label_error :: %{
          path: Widget.path(),
          field: :props,
          reason: :blank_label,
          prop: :label,
          message: String.t()
        }

  @typedoc "Returned for a widget that has events but no `id`."
  @type missing_id_error :: %{
          path: Widget.path(),
          field: :events,
          reason: :missing_id,
          message: String.t()
        }

  @typedoc "A `render/2` error."
  @type render_error ::
          Widget.error()
          | WidgetDef.error()
          | blank_label_error()
          | children_error()
          | missing_id_error()

  @typedoc "Returned by `apply_ops/2` when the ops apply but leave an invalid tree."
  @type invalid_tree_error :: %{
          op: nil,
          index: nil,
          reason: :invalid_tree,
          errors: [render_error(), ...],
          message: String.t()
        }

  @typedoc "An `apply_ops/2` error."
  @type error :: Diff.error() | invalid_tree_error()

  @stylesheet "priv/static/live_view_native_ui.css"

  # The Web binding for each declared event of a core widget.
  @dom_bindings %{{"Button", :on_press} => :"phx-click"}

  @doc """
  Renders `tree` from scratch and returns a new state.

  `opts` must be `[]`; this renderer takes no options. The tree is checked
  with `LiveViewNative.UI.WidgetDef.validate_tree/2` against
  `LiveViewNative.UI.Widgets.core/0`, then every `Button` is checked for
  a blank `label` and for children, and every widget with events for an
  `id`.

  Returns `{:ok, state}`, whose tree is `tree` as given, or
  `{:error, errors}`: the `validate_tree/2` errors unchanged, or these
  errors in pre-order, per node in this order: `%{path: path, field:
  :props, reason: :blank_label, prop: :label, message: message}` for a
  `Button` `label` that is empty or only whitespace, `%{path: path, field:
  :children, reason: :children_not_allowed, message: message}` for a
  `Button` with children, and `%{path: path, field: :events, reason:
  :missing_id, message: message}` for a widget with events and no `id`.
  Raises `ArgumentError` for any `opts` other than `[]`.
  """
  @impl LiveViewNative.UI.Renderer
  @spec render(Widget.t(), keyword()) :: {:ok, t()} | {:error, [render_error(), ...]}
  def render(tree, opts) do
    check_opts!(opts)

    case validate(tree) do
      {:ok, filled} -> {:ok, %__MODULE__{tree: tree, html: to_html(filled)}}
      {:error, _errors} = error -> error
    end
  end

  @doc """
  Applies `ops` in list order and returns the new state.

  Uses `LiveViewNative.UI.Diff.patch/2`, then checks the final tree the same
  way `render/2` does, and renders it.

  Returns the `patch/2` error unchanged when an op cannot be applied, and
  `{:error, %{op: nil, index: nil, reason: :invalid_tree, errors: errors,
  message: message}}` when the final tree is invalid. The given state is
  never changed. Never raises for any `ops` value.
  """
  @impl LiveViewNative.UI.Renderer
  @spec apply_ops(t(), [Diff.op()]) :: {:ok, t()} | {:error, error()}
  def apply_ops(%__MODULE__{tree: tree}, ops) do
    with {:ok, new_tree} <- Diff.patch(tree, ops) do
      case validate(new_tree) do
        {:ok, filled} -> {:ok, %__MODULE__{tree: new_tree, html: to_html(filled)}}
        {:error, errors} -> {:error, invalid_tree(errors)}
      end
    end
  end

  @doc """
  Returns the HTML of the state's tree as a binary, with prop defaults
  applied.
  """
  @spec html(t()) :: String.t()
  def html(%__MODULE__{html: html}), do: html

  @doc """
  Renders `tree` and returns its HTML.

  Returns `{:ok, html}` or the `render/2` error.
  """
  @spec render_to_string(Widget.t()) :: {:ok, String.t()} | {:error, [render_error(), ...]}
  def render_to_string(tree) do
    case render(tree, []) do
      {:ok, state} -> {:ok, html(state)}
      {:error, _errors} = error -> error
    end
  end

  @doc """
  Returns the absolute path of the stylesheet that styles the HTML this
  renderer emits, `priv/static/live_view_native_ui.css` in the
  `:live_view_native` application.
  """
  @spec stylesheet_path() :: String.t()
  def stylesheet_path, do: Application.app_dir(:live_view_native, @stylesheet)

  # Options and validation

  defp check_opts!([]), do: :ok

  defp check_opts!(opts) do
    raise ArgumentError,
          "#{inspect(__MODULE__)}.render/2 takes no options, expected [], got: #{inspect(opts)}"
  end

  defp validate(tree) do
    with {:ok, filled} <- WidgetDef.validate_tree(tree, Widgets.core()) do
      case filled |> node_errors([], []) |> Enum.reverse() do
        [] -> {:ok, filled}
        errors -> {:error, errors}
      end
    end
  end

  # Collects the errors of every node in pre-order, prepended to `acc`. Per
  # node: the `Button` checks, then `:missing_id`, then the children.
  defp node_errors(%Widget{} = widget, path, acc) do
    acc = button_errors(widget, path, acc)

    acc =
      if map_size(widget.events) > 0 and is_nil(widget.id) do
        error = %{
          path: path,
          field: :events,
          reason: :missing_id,
          message:
            "a widget with events must have an id, because events find their widget by " <>
              "id; set :id"
        }

        [error | acc]
      else
        acc
      end

    widget.children
    |> Enum.with_index()
    |> Enum.reduce(acc, fn {child, i}, acc -> node_errors(child, path ++ [i], acc) end)
  end

  defp node_errors(_text, _path, acc), do: acc

  # The errors of one `Button`, prepended to `acc`: a blank label (no
  # accessible name, WCAG 4.1.2) and then children (WCAG 2.5.3).
  defp button_errors(%Widget{type: "Button", props: props, children: children}, path, acc) do
    acc =
      if String.trim(props.label) == "" do
        error = %{
          path: path,
          field: :props,
          reason: :blank_label,
          prop: :label,
          message:
            "a Button's :label is its visible text and its accessible name, so it cannot be " <>
              "empty or only whitespace; set :label to text that says what the button does"
        }

        [error | acc]
      else
        acc
      end

    case children do
      [] ->
        acc

      [_ | _] ->
        error = %{
          path: path,
          field: :children,
          reason: :children_not_allowed,
          message:
            "a Button must have no children, its visible text comes from its :label prop; " <>
              "remove the children and set :label instead"
        }

        [error | acc]
    end
  end

  defp button_errors(_widget, _path, acc), do: acc

  defp invalid_tree([first | _] = errors) do
    %{
      op: nil,
      index: nil,
      reason: :invalid_tree,
      errors: errors,
      message: "the ops produce an invalid tree: #{first.message}"
    }
  end

  # HTML

  defp to_html(tree), do: tree |> render_node() |> IO.iodata_to_binary()

  defp render_node(text) when is_binary(text), do: escape(text)

  defp render_node(%Widget{type: "Column"} = widget) do
    container("div", widget, "lvn-column", style("--lvn-spacing", widget.props[:spacing]))
  end

  defp render_node(%Widget{type: "Row"} = widget) do
    container("div", widget, "lvn-row", style("--lvn-spacing", widget.props[:spacing]))
  end

  defp render_node(%Widget{type: "Text"} = widget) do
    container("span", widget, "lvn-text", style("font-size", widget.props[:font_size]))
  end

  defp render_node(%Widget{type: "Button", props: props} = widget) do
    attrs =
      [
        id: widget.id,
        class: "lvn-button lvn-button--#{props.variant}",
        type: "button",
        disabled: props.disabled,
        style: style("width", props[:width])
      ] ++ event_attrs(widget, :on_press, props.disabled)

    ["<button", attrs(attrs), ">", escape(props.label), "</button>"]
  end

  defp container(tag, %Widget{id: id, children: children}, class, style) do
    [
      "<",
      tag,
      attrs(id: id, class: class, style: style),
      ">",
      Enum.map(children, &render_node/1),
      "</",
      tag,
      ">"
    ]
  end

  # The `phx-*` attributes for one bound event, or none when the event is
  # unbound or the widget is disabled. Only `phx-click` is ever emitted: it
  # fires on pointer up and on Enter and Space of a native `<button>`, so
  # keyboard and pointer share one path (WCAG 2.1.1, 2.5.2). See
  # `@dom_bindings`.
  defp event_attrs(%Widget{type: type, id: id, events: events}, event, disabled) do
    case {events, disabled} do
      {%{^event => handler}, false} ->
        [
          {Map.fetch!(@dom_bindings, {type, event}), handler},
          "phx-value-lvn_widget": id,
          "phx-value-lvn_event": Atom.to_string(event)
        ]

      _unbound_or_disabled ->
        []
    end
  end

  defp style(_property, nil), do: nil
  defp style(property, n), do: "#{property}:#{__rem__(n)}rem"

  # Keeps the order of `attrs`, drops nil and false values.
  defp attrs(attrs) do
    for {name, value} <- attrs, value != nil and value != false do
      case value do
        true -> [" ", Atom.to_string(name)]
        value -> [" ", Atom.to_string(name), "=\"", escape(value), "\""]
      end
    end
  end

  defp escape(value), do: Phoenix.HTML.Engine.html_escape(value)

  @doc false
  # `n / 16` with at most 4 decimals and no trailing zeros. Not
  # `Float.to_string/1`, which uses exponent form for large values.
  @spec __rem__(number()) :: String.t()
  def __rem__(n) do
    string = :erlang.float_to_binary(n / 16, decimals: 4)

    string =
      if String.contains?(string, ".") do
        string |> String.trim_trailing("0") |> String.trim_trailing(".")
      else
        string
      end

    if string == "-0", do: "0", else: string
  end
end
