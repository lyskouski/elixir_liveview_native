defmodule LiveViewNative.UI.TestRenderer do
  @moduledoc """
  A pure, in-memory `LiveViewNative.UI.Renderer` for tests.

  It keeps the rendered widget tree and a log of every call in a struct, so
  unit tests, the UI test helpers and the accessibility checks can see
  exactly what a renderer receives, with `mix test` on Linux and no browser,
  simulator or display. It has no processes and does no I/O. It is not a
  production renderer: it validates the whole tree on every call and keeps
  every tree and op list in its log. See `docs/adr/R-006.md`.

  ## How it keeps the renderer contract

    * **(a) Round trip.** `apply_ops/2` applies ops with
      `LiveViewNative.UI.Diff.patch/2`, so rendering `old` and applying
      `Diff.diff(old, new)` gives `tree/1 == new`, the same as rendering
      `new`.
    * **(b) Identity.** The focus aid (`focus/2`, `focused/1`) models
      keyboard focus. `:move` and `:update` keep focus on a keyed node. A
      `:remove` of the focused node or one of its ancestors loses it, even
      when a node with the same id is inserted elsewhere in the same op list
      (a keyed node that changes parent is a remove plus an insert, and every
      real platform recreates it). When focus is lost, `{:focus_lost, id}` is
      appended to the log right after `{:apply_ops, ops}`.
    * **(c) Accessibility.** `accessibility/1` returns, for every widget, the
      role, name, value and state from its `LiveViewNative.UI.WidgetDef`
      accessibility declaration, with prop defaults applied. Decorative
      widgets, widgets whose `hidden:` prop is `true` (for example a
      decorative `Image`, see `LiveViewNative.UI.WidgetDef.hidden?/2`), and
      everything under them are `hidden: true` and expose nothing. Such
      widgets, and widgets inside them, cannot take focus.

  ## Validation and defaults

  `render/2` takes two options. `:defs` is a list of
  `LiveViewNative.UI.WidgetDef` modules. With no definitions the tree is
  checked with `LiveViewNative.UI.Widget.validate/1`, otherwise with
  `LiveViewNative.UI.WidgetDef.validate_tree/2`. `apply_ops/2` checks only the
  final tree, because an op list may briefly hold the same id twice.

  Validation only checks. The state keeps the source tree exactly as given
  or patched, not the default-filled tree `validate_tree/2` returns, so the
  ops a caller computes from its own trees patch the tree it expects. Prop
  defaults are applied by `accessibility/1` and `safe_area_insets/2` alone.

  The one exception is a tree that holds a composite widget
  (`docs/adr/R-036.md`), when `:defs` lists its module. The state still
  keeps the source tree, and ops still patch it, but the read functions
  (`tree/1`, `find/2`, `text/1`, `focus/2`, `accessibility/1`) read the
  default-filled tree with every composite expanded by
  `LiveViewNative.UI.Composite.expand/2`. Queries therefore address the
  inner widgets by their ids, for example `"wifi-switch"`, while ops
  address the source tree. Expansion errors are returned like validation
  errors.

  ## Screen sizes (`docs/adr/R-093.md`)

  `:environment` is a `LiveViewNative.UI.Environment` (default
  `LiveViewNative.UI.Environment.default/0`, a 360 px touch screen). After
  validation the tree is passed to `LiveViewNative.UI.Adaptive.resolve/2`,
  which keeps only the chosen layout of every `Adaptive`. `tree/1`,
  `find/2`, `text/1`, `focus/2` and `accessibility/1` all read that
  resolved tree, so a test sees what a platform with this environment
  shows, and nodes of layouts that are not chosen are absent. For a tree
  without an `Adaptive`, the resolved tree is the tree as given.
  `apply_ops/2` patches the source tree, so callers keep diffing their own
  trees, and resolves the result again with the same environment.
  `environment/1` returns the environment and `safe_area_insets/2` the
  padding of a `SafeArea`.

  ## Themes (`docs/adr/R-029.md`)

  `:theme` is a `LiveViewNative.UI.Theme` (default
  `LiveViewNative.UI.Theme.default/0`), the theme at the root. After
  validation `render/2` and `apply_ops/2` run the `"Theme"` widget checks
  of `LiveViewNative.UI.HTMLRenderer` (`:too_many_children`,
  `:invalid_theme_override`, `:insufficient_contrast`) with
  `LiveViewNative.UI.Theme.tree_errors/2`, with the same fields and paths.
  `theme_at/2` returns the theme in effect at a node.

  `render/2` raises `ArgumentError` for bad options, because they are a
  programming error. `apply_ops/2` never raises for any `ops` value, because
  ops come from data.

  ## Not applicable here

  Hotkeys (WCAG 2.1.4) belong to roadmap items R-060 and R-061, because this
  module adds no action. Contrast, text resize, reflow and focus visibility
  (1.4.1, 1.4.3, 1.4.4, 1.4.10, 1.4.11, 2.4.7) do not apply, because the test
  renderer produces no visual output; each platform renderer must meet them.
  Status announcements (4.1.3) are not encoded in ops and belong to the
  platform renderers; on the Web, `LiveViewNative.UI.ScreenHost`
  announces screen switches.

  ## Examples

      iex> alias LiveViewNative.UI.{Diff, TestRenderer, Widget}
      iex> old = Widget.new("Column", [], [Widget.new("Text", [], ["Hi"])])
      iex> new = Widget.new("Column", [], [Widget.new("Text", [], ["Hello"])])
      iex> {:ok, state} = TestRenderer.render(old, [])
      iex> {:ok, state} = TestRenderer.apply_ops(state, Diff.diff(old, new))
      iex> TestRenderer.text(state)
      "Hello"
      iex> TestRenderer.tree(state) == new
      true

  """

  @behaviour LiveViewNative.UI.Renderer

  alias LiveViewNative.UI.{
    Adaptive,
    Composite,
    Diff,
    Display,
    Environment,
    FormErrors,
    Navigation,
    Overlay,
    Theme,
    Widget,
    WidgetDef
  }

  defstruct tree: nil,
            source: nil,
            log: [],
            defs: [],
            focus: nil,
            environment: %Environment{},
            theme: nil

  @edges [:top, :right, :bottom, :left]

  @typedoc "One entry of the log, oldest first."
  @type log_entry ::
          {:render, Widget.t()} | {:apply_ops, [Diff.op()]} | {:focus_lost, String.t()}

  @typedoc """
  The renderer state: the resolved tree (what a platform shows), the
  source tree as given or patched, the log of successful calls, the widget
  definitions given to `render/2`, the focused widget id, the environment
  and the theme.
  """
  @type t :: %__MODULE__{
          tree: Widget.t(),
          source: Widget.t() | nil,
          log: [log_entry()],
          defs: [module()],
          focus: String.t() | nil,
          environment: Environment.t(),
          theme: Theme.t() | nil
        }

  @typedoc "Returned by `apply_ops/2` when the ops apply but leave an invalid tree."
  @type invalid_tree_error :: %{
          op: nil,
          index: nil,
          reason: :invalid_tree,
          errors: [Widget.error() | WidgetDef.error(), ...],
          message: String.t()
        }

  @typedoc "An `apply_ops/2` error."
  @type error :: Diff.error() | invalid_tree_error()

  @typedoc """
  What assistive technology is told about one widget node, or about one
  part button of a widget (with the `:part` key). `:orientation` is there
  only for a definition that declares it.
  """
  @type node_info :: %{
          required(:path) => Widget.path(),
          required(:id) => String.t() | nil,
          required(:type) => String.t(),
          required(:role) => WidgetDef.accessibility_role() | nil,
          required(:name) => String.t() | nil,
          required(:value) => term(),
          required(:state) => %{optional(WidgetDef.state_key()) => term()},
          required(:description) => String.t() | nil,
          required(:hidden) => boolean(),
          optional(:part) => atom(),
          optional(:orientation) => :horizontal | :vertical
        }

  @doc """
  Renders `tree` from scratch and returns a new state.

  The options are `:defs`, a list of `LiveViewNative.UI.WidgetDef`
  modules (default `[]`), `:environment`, a
  `%LiveViewNative.UI.Environment{}` (default
  `LiveViewNative.UI.Environment.default/0`), and `:theme`, a
  `%LiveViewNative.UI.Theme{}` (default `LiveViewNative.UI.Theme.default/0`).
  With `defs: []` the tree is
  validated with `LiveViewNative.UI.Widget.validate/1`, otherwise with
  `LiveViewNative.UI.WidgetDef.validate_tree/2`. Then it is resolved with
  `LiveViewNative.UI.Adaptive.resolve/2` and
  `LiveViewNative.UI.FormErrors.resolve/1`, so the inputs of a `Form`
  carry its shown changeset errors in `:error`, as in the HTML output.
  Before resolving, the `"Theme"` widgets are checked; see "Themes" above.

  Returns `{:ok, state}` whose tree is the resolved tree (`tree` as given
  when it holds no `Adaptive`) and whose log is `[{:render, tree}]`, or
  `{:error, errors}`: the validator's errors unchanged, or, when the tree
  is valid, the `"Theme"` widget errors and then the `resolve/2` errors.
  Raises `ArgumentError` when `opts` is not a keyword list, has a key other
  than `:defs`, `:environment` and `:theme`, when `:environment` is not a
  valid `%LiveViewNative.UI.Environment{}`, when `:theme` is not a valid
  `%LiveViewNative.UI.Theme{}`, or when `validate_tree/2` rejects the
  definitions.
  """
  @impl LiveViewNative.UI.Renderer
  @spec render(Widget.t(), keyword()) ::
          {:ok, t()}
          | {:error, [Widget.error() | WidgetDef.error() | Adaptive.error(), ...]}
  def render(tree, opts) do
    {defs, environment, theme} = parse_opts!(opts)

    with {:ok, readable} <- validate(tree, defs),
         :ok <- check_themes(readable, theme),
         {:ok, resolved} <- Adaptive.resolve(readable, environment) do
      {:ok,
       %__MODULE__{
         tree: resolve_items(resolved),
         source: tree,
         log: [{:render, tree}],
         defs: defs,
         focus: nil,
         environment: environment,
         theme: theme
       }}
    end
  end

  @doc """
  Applies `ops` in list order and returns the new state.

  Uses `LiveViewNative.UI.Diff.patch/2` on the source tree (the tree as
  given or patched), then validates the final tree the same way `render/2`
  does and resolves it again with the state's environment. On success both
  trees are stored and `{:apply_ops, ops}` is appended to the log. If the
  focused node, or one of its ancestors, was removed by any op, or the
  focused id is no longer in the resolved tree, focus becomes `nil` and
  `{:focus_lost, id}` is appended after it.

  Returns the `patch/2` error unchanged when an op cannot be applied, and
  `{:error, %{op: nil, index: nil, reason: :invalid_tree, errors: errors,
  message: message}}` when the final tree is invalid. The given state is
  never changed. Never raises for any `ops` value.
  """
  @impl LiveViewNative.UI.Renderer
  @spec apply_ops(t(), [Diff.op()]) :: {:ok, t()} | {:error, error()}
  def apply_ops(%__MODULE__{defs: defs, log: log, focus: focus} = state, ops) do
    source = state.source || state.tree

    with {:ok, new_source} <- Diff.patch(source, ops),
         {:ok, resolved} <-
           validate_final(new_source, defs, state.environment, state.theme || Theme.default()) do
      log = log ++ [{:apply_ops, ops}]
      state = %{state | tree: resolved, source: new_source}

      if focus != nil and
           (track_focus(source, ops, focus) == :lost or not contains_id?(resolved, focus)) do
        {:ok, %{state | log: log ++ [{:focus_lost, focus}], focus: nil}}
      else
        {:ok, %{state | log: log}}
      end
    end
  end

  @doc """
  Returns the current tree: the tree as given or patched, resolved with
  `LiveViewNative.UI.Adaptive.resolve/2` for the state's environment and
  then `LiveViewNative.UI.FormErrors.resolve/1`. It is the tree as given
  when it holds no `Adaptive` and no `Form` whose errors are shown.
  """
  @spec tree(t()) :: Widget.t()
  def tree(%__MODULE__{tree: tree}), do: tree

  @doc """
  Returns the environment the state was rendered with.

  ## Examples

      iex> alias LiveViewNative.UI.{Environment, TestRenderer, Widget}
      iex> {:ok, state} = TestRenderer.render(Widget.new("Column"), [])
      iex> TestRenderer.environment(state) == Environment.default()
      true

  """
  @spec environment(t()) :: Environment.t()
  def environment(%__MODULE__{environment: environment}), do: environment

  @doc """
  Returns the theme in effect at the node at `path` of the resolved tree
  (child indexes from the root): the `:theme` option merged with the
  `overrides` of every `"Theme"` widget from the root down to the node,
  the node itself included. Its `brightness` is the effective one
  (`:system`, `:light` or `:dark`), so a test can assert theming without
  reading HTML. Returns `:error` when `path` names no node.

  ## Examples

      iex> alias LiveViewNative.UI.{TestRenderer, Widget}
      iex> inner = Widget.new("Theme", [brightness: :dark], [Widget.new("Text", [], ["Hi"])])
      iex> tree = Widget.new("Theme", [overrides: %{spacing: %{m: 20}}], [inner])
      iex> {:ok, state} = TestRenderer.render(tree, [])
      iex> {:ok, theme} = TestRenderer.theme_at(state, [0, 0])
      iex> {theme.brightness, theme.spacing.m}
      {:dark, 20}

  """
  @spec theme_at(t(), [non_neg_integer()]) :: {:ok, Theme.t()} | :error
  def theme_at(%__MODULE__{tree: tree, theme: theme}, path) do
    Theme.at(tree, theme || Theme.default(), path)
  end

  @doc """
  Returns the padding, in logical pixels, that the `SafeArea` with `id`
  gets on each physical edge: `%{top: n, right: n, bottom: n, left: n}`.

  For each edge it is `0` when the edge prop is `false`, otherwise the
  larger of the environment's inset on that edge and `minimum`. When an
  enclosing `SafeArea` already pads that edge, the inset counts as `0`
  there, so a nested `SafeArea` pads only by its own `minimum`
  (`docs/adr/R-093.md`, D7). Prop defaults (`true` and `0`) are applied,
  so this works without `:defs`.

  Raises `ArgumentError` when no widget in the resolved tree has `id`, or
  when that widget is not a `SafeArea`, because that is a mistake in the
  test.

  ## Examples

      iex> alias LiveViewNative.UI.{Environment, TestRenderer, Widget}
      iex> {:ok, env} = Environment.new(width: 360, insets: %{top: 47, bottom: 34})
      iex> tree = Widget.new("SafeArea", [id: "safe"], [Widget.new("Text", [], ["Hi"])])
      iex> {:ok, state} = TestRenderer.render(tree, environment: env)
      iex> TestRenderer.safe_area_insets(state, "safe")
      %{top: 47, right: 0, bottom: 34, left: 0}

  """
  @spec safe_area_insets(t(), String.t()) :: Environment.insets()
  def safe_area_insets(%__MODULE__{tree: tree, environment: env}, id) do
    case find_with_safe_areas(tree, id, []) do
      {:ok, %Widget{type: "SafeArea"} = widget, outer} ->
        consumed =
          Enum.reduce(outer, MapSet.new(), fn area, acc ->
            Enum.reduce(@edges, acc, &if(edge_on?(area, &1), do: MapSet.put(&2, &1), else: &2))
          end)

        Map.new(@edges, fn edge ->
          inset = if MapSet.member?(consumed, edge), do: 0, else: Map.fetch!(env.insets, edge)
          {edge, if(edge_on?(widget, edge), do: max(inset, minimum(widget)), else: 0)}
        end)

      {:ok, %Widget{type: type}, _outer} ->
        raise ArgumentError,
              "safe_area_insets/2 expects the id of a SafeArea, but #{inspect(id)} is a " <>
                inspect(type)

      :error ->
        raise ArgumentError, "safe_area_insets/2: no widget has id #{inspect(id)}"
    end
  end

  @doc """
  Returns every successful call, oldest first.
  """
  @spec log(t()) :: [log_entry()]
  def log(%__MODULE__{log: log}), do: log

  @doc """
  Finds the widget whose `id` is `id`, searching in pre-order.

  Returns `{:ok, widget}` or `:error`. `find(state, nil)` is `:error`.
  """
  @spec find(t(), String.t() | nil) :: {:ok, Widget.t()} | :error
  def find(%__MODULE__{tree: tree}, id) do
    case find_with_ancestors(tree, id, []) do
      {:ok, widget, _ancestors} -> {:ok, widget}
      :error -> :error
    end
  end

  @doc """
  Returns every text node of the tree in pre-order, joined with `" "`.

  Text under decorative widgets is included: this is the raw content, not
  what a screen reader reads. Use `accessibility/1` for that.
  """
  @spec text(t()) :: String.t()
  def text(%__MODULE__{tree: tree}) do
    tree
    |> collect_text([])
    |> Enum.reverse()
    |> Enum.join(" ")
  end

  @doc """
  Moves the test focus to the widget with `id`.

  Returns `{:ok, state}`, `{:error, :not_found}` when no widget has that id,
  or `{:error, :not_focusable}` when the widget is hidden, or sits inside a
  hidden widget. A widget is hidden when its kind is decorative or its
  `hidden:` prop is `true` (`LiveViewNative.UI.WidgetDef.hidden?/2`), such
  as an `Image` with `decorative: true`. Without `:defs` there is no
  declaration to hide a widget, so every existing id is focusable. Focus is
  not logged.

  ## Examples

      iex> alias LiveViewNative.UI.{TestRenderer, Widget}
      iex> {:ok, state} = TestRenderer.render(Widget.new("Column", id: "a"), [])
      iex> TestRenderer.focus(state, "missing")
      {:error, :not_found}
      iex> {:ok, state} = TestRenderer.focus(state, "a")
      iex> TestRenderer.focused(state)
      "a"

  """
  @spec focus(t(), String.t()) :: {:ok, t()} | {:error, :not_found | :not_focusable}
  def focus(%__MODULE__{tree: tree, defs: defs} = state, id) do
    case find_with_ancestors(tree, id, []) do
      :error ->
        {:error, :not_found}

      {:ok, widget, ancestors} ->
        index = index_defs(defs)

        if Enum.any?([widget | ancestors], &hidden?(index, &1)) do
          {:error, :not_focusable}
        else
          {:ok, %{state | focus: id}}
        end
    end
  end

  @doc """
  Returns the focused widget id, or `nil`.
  """
  @spec focused(t()) :: String.t() | nil
  def focused(%__MODULE__{focus: focus}), do: focus

  @doc """
  Returns what assistive technology is told about every widget node.

  One map per widget node (text nodes are skipped), in pre-order, with the
  keys `:path`, `:id`, `:type`, `:role`, `:name`, `:value`, `:state`,
  `:description` and `:hidden`. Role, name, value, state and description
  come from the node's `LiveViewNative.UI.WidgetDef` accessibility
  declaration:

    * a `{:prop, key}` source reads `props[key]`; when the prop is absent or
      `nil`, the declared default is used, or `nil` when there is none;
    * a `{:present, key}` state is `true` when `props[key]` is a string
      that is not blank, and `false` otherwise;
    * `description` is the declared description prop when it is a string
      that is not blank, and `nil` otherwise or when none is declared;
    * the `:children` name joins the node's direct text children with
      `" "`, or is `nil` when it has none;
    * the `:text_content` name joins every text node in the node's subtree,
      in pre-order, with no separator, as HTML reads a paragraph, or is
      `nil` when there is none;
    * `state` has every declared state key;
    * the widget a `TabBar` names in `:panel` has `role: :tabpanel` and the
      selected tab's label as its name (the bar's label when no tab is
      selected), and the widget a `Drawer` names in `:opener` has an
      `expanded` state that is the drawer's `:open`, as in the HTML
      (`docs/adr/R-030.md`). The `selected` state of a `Tab` and the
      `current` state of a `NavigationItem` come from their bar's
      `:selected`, through `LiveViewNative.UI.Navigation.resolve/1`;
    * overlays (`docs/adr/R-031.md`): a closed `Dialog` or `BottomSheet`
      and its subtree have no node at all, and neither has a server-mode
      `Tooltip` with `open: false` (its child is still reported); a closed
      `Snackbar` is a `:status` node with `name: nil`, an empty live
      region; while a `Dialog` or `BottomSheet` is open, every node that
      is neither inside it nor one of its ancestors is `hidden: true`, the
      page behind being inert, but keeps its role, name, states and
      description, as the HTML keeps its attributes; the
      widget an overlay names in `:opener` has an `expanded` state, as for
      a `Drawer`; and the child of a `Tooltip` has the tooltip's message
      as its description (after its own description, joined with a
      space), while its name is unchanged;
    * display widgets (`docs/adr/R-032.md`, D7): the role comes from
      `LiveViewNative.UI.WidgetDef.role/2`, so a `ListTile` or `Chip`
      without `on_press` is `:text` and a `Card` without `label` is
      `:generic`, and such an instance has `state: %{}`; a node whose
      definition declares `orientation:` (a `Divider`) has an
      `:orientation` key; a `{:absent, key}` state is `true` when the prop
      is `nil` and has no default, so an indeterminate progress bar has
      `busy: true`; a `ListTile` is described by its `subtitle` and
      `trailing_text`, joined with a space; the child of a shown `Badge`
      (or, when that child is a `Tooltip`, the tooltip's child) has the
      badge's `label` in its description, after its own description and
      before a tooltip message;
    * **part nodes**: right after a widget's subtree, each bound event
      that declares a `part:` button (the remove button of a `Chip`) adds
      a node with the widget's `path`, `id` and `type`, a `:part` key with
      the event name, `role: :button`, the part's name, `value: nil`,
      `state: %{disabled: boolean}` and `description: nil`. Only part nodes
      have the `:part` key, so code that maps nodes back to widgets by path
      must skip them.

  Apart from those inert nodes, a hidden node and all of its descendants
  are `hidden: true` with
  `role: nil`, `name: nil`, `value: nil`, `state: %{}` and
  `description: nil`. A node is hidden
  when its kind is decorative, or its declaration names a `hidden:` prop
  that is `true` on it (`LiveViewNative.UI.WidgetDef.hidden?/2`).

  Raises `ArgumentError` when the state was rendered without `:defs`.
  """
  @spec accessibility(t()) :: [node_info()]
  def accessibility(%__MODULE__{defs: []}) do
    raise ArgumentError,
          "accessibility/1 needs widget definitions: pass defs: [MyWidget, ...] to render/2"
  end

  def accessibility(%__MODULE__{tree: tree, defs: defs}) do
    index = index_defs(defs)
    refs = Navigation.references(tree)
    overlay_refs = Overlay.references(tree)

    # The openers of a `Drawer` win over those of a `Dialog` or
    # `BottomSheet` (docs/adr/R-031.md, D5).
    openers =
      Map.merge(
        Map.new(overlay_refs.openers, fn {id, info} -> {id, %{open: info.open}} end),
        Map.new(refs.openers, fn {id, info} -> {id, %{open: info.open}} end)
      )

    refs = %{panels: refs.panels, openers: openers, tooltips: overlay_refs.tooltips}
    modal = modal_path(tree)
    badges = badge_descriptions(tree, [], %{})

    tree
    |> snapshot([], index, false, [])
    |> Enum.reverse()
    |> Enum.map(&(&1 |> badge_info(badges) |> reference_info(refs) |> mark_inert(modal)))
  end

  # The path of the widget each shown `Badge` describes, to the badge's
  # label (docs/adr/R-032.md, D7). When the badge's child is a `Tooltip`,
  # the description goes to the tooltip's child, the control, as in the
  # HTML.
  defp badge_descriptions(%Widget{type: "Badge", children: children} = badge, path, acc) do
    acc =
      case {Display.badge_text(badge), children} do
        {nil, _children} ->
          acc

        {_text, [%Widget{type: "Tooltip", children: [%Widget{} | _]}]} ->
          Map.put(acc, path ++ [0, 0], badge.props[:label])

        {_text, [%Widget{}]} ->
          Map.put(acc, path ++ [0], badge.props[:label])

        _other ->
          acc
      end

    badge_children(children, path, acc)
  end

  defp badge_descriptions(%Widget{children: children}, path, acc),
    do: badge_children(children, path, acc)

  defp badge_descriptions(_text, _path, acc), do: acc

  defp badge_children(children, path, acc) do
    children
    |> Enum.with_index()
    |> Enum.reduce(acc, fn {child, i}, acc -> badge_descriptions(child, path ++ [i], acc) end)
  end

  # Part nodes keep their own description (docs/adr/R-032.md, D7).
  defp badge_info(%{part: _} = info, _badges), do: info

  defp badge_info(%{hidden: false, path: path} = info, badges) do
    case badges do
      %{^path => label} when is_binary(label) ->
        %{info | description: join_description(info.description, label)}

      _ ->
        info
    end
  end

  defp badge_info(info, _badges), do: info

  # While a `Dialog` or `BottomSheet` is open, the page behind it is inert:
  # hidden from assistive technology, but it keeps its role, name and
  # states, as the HTML keeps its attributes (docs/adr/R-031.md, D5).
  defp mark_inert(info, modal) do
    if inert?(info.path, modal), do: %{info | hidden: true}, else: info
  end

  # The widget a `TabBar` names as its panel is a `:tabpanel` named by the
  # selected tab (or by the bar's label when none is selected), and the
  # widget a `Drawer`, `Dialog` or `BottomSheet` names as its opener has an
  # `expanded` state, as in the HTML (docs/adr/R-030.md, D5). The child of
  # a `Tooltip` is described by its message, after its own description
  # (docs/adr/R-031.md, D5). Hidden nodes and part nodes
  # (docs/adr/R-032.md, D7) are left as they are.
  defp reference_info(%{part: _} = info, _refs), do: info

  defp reference_info(%{hidden: false, id: id} = info, refs) when is_binary(id) do
    info =
      case refs.panels do
        %{^id => panel} -> %{info | role: :tabpanel, name: panel.tab_label || panel.label}
        _ -> info
      end

    info =
      case refs.tooltips do
        %{^id => %{message: message}} when is_binary(message) ->
          %{info | description: join_description(info.description, message)}

        _ ->
          info
      end

    case refs.openers do
      %{^id => opener} -> %{info | state: Map.put(info.state, :expanded, opener.open)}
      _ -> info
    end
  end

  defp reference_info(info, _refs), do: info

  defp join_description(nil, message), do: message
  defp join_description(own, message), do: own <> " " <> message

  # The path of the open `Dialog` or `BottomSheet`, or `nil`.
  defp modal_path(tree) do
    case Overlay.open_modal(tree) do
      nil -> nil
      modal -> path_of(tree, modal, [])
    end
  end

  defp path_of(node, target, path) when node === target, do: path

  defp path_of(%Widget{children: children}, target, path) do
    children
    |> Enum.with_index()
    |> Enum.find_value(fn {child, i} -> path_of(child, target, path ++ [i]) end)
  end

  defp path_of(_text, _target, _path), do: nil

  # While a modal is open, every node that is neither inside it nor one of
  # its ancestors is inert, so it is hidden from assistive technology
  # (docs/adr/R-031.md, D5).
  defp inert?(_path, nil), do: false

  defp inert?(path, modal_path),
    do: not (List.starts_with?(path, modal_path) or List.starts_with?(modal_path, path))

  # Options and validation

  defp parse_opts!(opts) do
    unless is_list(opts) and Keyword.keyword?(opts) do
      raise ArgumentError,
            "expected opts to be a keyword list with the allowed options :theme, " <>
              ":defs and :environment, got: #{inspect(opts)}"
    end

    case Keyword.keys(opts) -- [:defs, :environment, :theme] do
      [] ->
        {Keyword.get(opts, :defs, []),
         check_environment!(Keyword.get(opts, :environment, Environment.default())),
         check_theme!(Keyword.get(opts, :theme, Theme.default()))}

      [key | _] ->
        raise ArgumentError,
              "unknown option #{inspect(key)} for #{inspect(__MODULE__)}.render/2, " <>
                "the allowed options are :theme, :defs and :environment"
    end
  end

  # Validated like the `theme:` option of `LiveViewNative.UI.HTMLRenderer`
  # (docs/adr/R-029.md, D7).
  defp check_theme!(theme) do
    case Theme.validate(theme) do
      :ok ->
        theme

      {:error, errors} ->
        raise ArgumentError,
              "expected :theme to be a valid %LiveViewNative.UI.Theme{}, invalid fields: " <>
                inspect(Enum.map(errors, & &1.field))
    end
  end

  # A struct whose fields `Environment.new/1` would reject (for example a
  # negative width, or a width class that does not match the width) is as
  # wrong as any other value.
  defp check_environment!(%Environment{width: width, input: input, insets: insets} = environment) do
    case Environment.new(width: width, input: input, insets: insets) do
      {:ok, ^environment} -> environment
      _invalid -> raise_environment!(environment)
    end
  end

  defp check_environment!(other), do: raise_environment!(other)

  defp raise_environment!(value) do
    raise ArgumentError,
          "expected :environment for #{inspect(__MODULE__)}.render/2 to be a valid " <>
            "%LiveViewNative.UI.Environment{} built with Environment.new/1, got: " <>
            inspect(value)
  end

  # As in `LiveViewNative.UI.HTMLRenderer`: shown form errors, then the
  # selected tab and current item of every bar (docs/adr/R-030.md, D4).
  defp resolve_items(tree), do: tree |> FormErrors.resolve() |> Navigation.resolve()

  # Returns `{:ok, tree}` with the tree the read functions see: the source
  # tree as given, or, when it holds a composite widget, the default-filled
  # tree with every composite expanded (docs/adr/R-036.md, D6).
  defp validate(tree, []) do
    case Widget.validate(tree) do
      {:ok, _tree} -> {:ok, tree}
      {:error, _errors} = error -> error
    end
  end

  defp validate(tree, defs) do
    case WidgetDef.validate_tree(tree, defs) do
      {:ok, filled} ->
        if Composite.composites?(filled, defs),
          do: Composite.expand(filled, defs),
          else: {:ok, tree}

      {:error, _errors} = error ->
        error
    end
  end

  # The `"Theme"` widget checks of `LiveViewNative.UI.HTMLRenderer`, with
  # the same fields and paths (docs/adr/R-029.md, D7).
  defp check_themes(tree, theme) do
    case Theme.tree_errors(tree, theme) do
      [] -> :ok
      errors -> {:error, errors}
    end
  end

  defp validate_final(tree, defs, environment, theme) do
    with {:ok, readable} <- validate(tree, defs),
         :ok <- check_themes(readable, theme),
         {:ok, resolved} <- Adaptive.resolve(readable, environment) do
      {:ok, resolve_items(resolved)}
    else
      {:error, [first | _] = errors} ->
        {:error,
         %{
           op: nil,
           index: nil,
           reason: :invalid_tree,
           errors: errors,
           message: "the ops produce an invalid tree: #{first.message}"
         }}
    end
  end

  # Focus

  # Replays the ops one at a time. Focus is lost when any `:remove` takes
  # out a subtree that holds the focused id. `patch/2` already applied the
  # whole list, so the replay cannot fail.
  defp track_focus(_tree, [], _id), do: :kept
  defp track_focus(_tree, [{:remove, []} | _rest], _id), do: :lost

  defp track_focus(tree, [op | rest], id) do
    if removes_id?(tree, op, id) do
      :lost
    else
      {:ok, tree} = Diff.patch(tree, [op])
      track_focus(tree, rest, id)
    end
  end

  defp removes_id?(tree, {:remove, path}, id) do
    case node_at(tree, path) do
      {:ok, node} -> contains_id?(node, id)
      :error -> false
    end
  end

  defp removes_id?(_tree, _op, _id), do: false

  defp node_at(node, []), do: {:ok, node}

  defp node_at(%Widget{children: children}, [index | rest]) do
    case Enum.fetch(children, index) do
      {:ok, child} -> node_at(child, rest)
      :error -> :error
    end
  end

  defp node_at(_node, _path), do: :error

  defp contains_id?(%Widget{id: id}, id), do: true

  defp contains_id?(%Widget{children: children}, id),
    do: Enum.any?(children, &contains_id?(&1, id))

  defp contains_id?(_text, _id), do: false

  # Returns the widget with `id` and its ancestor nodes, nearest first.
  defp find_with_ancestors(tree, id, ancestors) when is_binary(id) do
    do_find(tree, id, ancestors)
  end

  defp find_with_ancestors(_tree, _id, _ancestors), do: :error

  defp do_find(%Widget{id: id} = widget, id, ancestors), do: {:ok, widget, ancestors}

  defp do_find(%Widget{children: children} = widget, id, ancestors) do
    Enum.find_value(children, :error, fn child ->
      case do_find(child, id, [widget | ancestors]) do
        {:ok, _widget, _ancestors} = found -> found
        :error -> nil
      end
    end)
  end

  defp do_find(_text, _id, _ancestors), do: :error

  # Safe areas

  # The widget with `id` and the `SafeArea`s that enclose it, nearest first.
  defp find_with_safe_areas(tree, id, outer) when is_binary(id), do: do_find_safe(tree, id, outer)
  defp find_with_safe_areas(_tree, _id, _outer), do: :error

  defp do_find_safe(%Widget{id: id} = widget, id, outer), do: {:ok, widget, outer}

  defp do_find_safe(%Widget{children: children} = widget, id, outer) do
    outer = if widget.type == "SafeArea", do: [widget | outer], else: outer

    Enum.find_value(children, :error, fn child ->
      case do_find_safe(child, id, outer) do
        {:ok, _widget, _outer} = found -> found
        :error -> nil
      end
    end)
  end

  defp do_find_safe(_text, _id, _outer), do: :error

  defp edge_on?(%Widget{props: props}, edge), do: Map.get(props, edge) != false

  defp minimum(%Widget{props: props}) do
    case Map.get(props, :minimum) do
      n when is_number(n) -> n
      _unset -> 0
    end
  end

  # Text

  defp collect_text(text, acc) when is_binary(text), do: [text | acc]

  defp collect_text(%Widget{children: children}, acc) do
    Enum.reduce(children, acc, &collect_text/2)
  end

  # Accessibility

  defp index_defs(defs) do
    Map.new(defs, fn module ->
      definition = module.__widget_def__()
      {definition.type, definition}
    end)
  end

  # A node whose type has no definition is not hidden.
  defp hidden?(index, %Widget{type: type} = node) do
    case Map.fetch(index, type) do
      {:ok, definition} -> WidgetDef.hidden?(definition, node)
      :error -> false
    end
  end

  defp snapshot(text, _path, _index, _hidden?, acc) when is_binary(text), do: acc

  # A closed `Dialog` or `BottomSheet` renders nothing, so neither it nor
  # its subtree is reported. A server-mode `Tooltip` that is closed has no
  # bubble, but its child is still there (docs/adr/R-031.md, D5).
  defp snapshot(%Widget{type: type} = node, path, index, hidden?, acc)
       when type in ["Dialog", "BottomSheet", "Tooltip"] do
    cond do
      type != "Tooltip" and not Overlay.open?(node) ->
        acc

      type == "Tooltip" and Map.get(node.props, :open) == false ->
        snapshot_children(node, path, index, hidden?, acc)

      true ->
        snapshot_node(node, path, index, hidden?, acc)
    end
  end

  defp snapshot(%Widget{} = node, path, index, hidden?, acc),
    do: snapshot_node(node, path, index, hidden?, acc)

  defp snapshot_node(node, path, index, hidden?, acc) do
    definition = Map.get(index, node.type)
    hidden? = hidden? or hidden?(index, node)
    acc = [node_info(node, path, definition, hidden?) | acc]
    acc = snapshot_children(node, path, index, hidden?, acc)
    Enum.reverse(part_nodes(node, path, definition, hidden?), acc)
  end

  # One node per bound event that declares a `part:` button, right after
  # the widget's subtree (docs/adr/R-032.md, D7). Only part nodes have the
  # `:part` key.
  defp part_nodes(%Widget{events: events} = node, path, %{events: declared}, hidden?)
       when is_map(events) do
    for {event, %{part: part} = spec} <- Enum.sort(declared), is_map_key(events, event) do
      {:prop, name_prop} = part.name

      %{
        path: path,
        id: node.id,
        type: node.type,
        part: event,
        role: if(hidden?, do: nil, else: :button),
        name: if(hidden?, do: nil, else: Map.get(node.props, name_prop)),
        value: nil,
        state: if(hidden?, do: %{}, else: %{disabled: Display.part_disabled?(node, spec)}),
        description: nil,
        hidden: hidden?
      }
    end
  end

  defp part_nodes(_node, _path, _definition, _hidden?), do: []

  defp snapshot_children(node, path, index, hidden?, acc) do
    node.children
    |> Enum.with_index()
    |> Enum.reduce(acc, fn {child, i}, acc ->
      snapshot(child, path ++ [i], index, hidden?, acc)
    end)
  end

  defp node_info(node, path, _definition, true = _hidden?) do
    %{
      path: path,
      id: node.id,
      type: node.type,
      role: nil,
      name: nil,
      value: nil,
      state: %{},
      description: nil,
      hidden: true
    }
  end

  # A composite definition has no accessibility of its own. A composite is
  # expanded before it is read, so this only guards against a crash
  # (docs/adr/R-036.md, D1).
  defp node_info(node, path, %{accessibility: nil}, false = _hidden?) do
    %{
      path: path,
      id: node.id,
      type: node.type,
      role: nil,
      name: nil,
      value: nil,
      state: %{},
      description: nil,
      hidden: false
    }
  end

  defp node_info(node, path, definition, false = _hidden?) do
    a11y = definition.accessibility

    # A closed `Snackbar` is an empty live region: it is there, but has no
    # text yet (docs/adr/R-031.md, D5).
    name =
      if node.type == "Snackbar" and not Overlay.open?(node),
        do: nil,
        else: resolve(a11y.name, node, definition)

    # An instance whose conditional role does not hold has the else role
    # and no state: states belong to the control (docs/adr/R-032.md, D2.2).
    role = WidgetDef.role(definition, node)

    state =
      if role == a11y.role,
        do: Map.new(a11y.state, fn {key, source} -> {key, resolve(source, node, definition)} end),
        else: %{}

    info = %{
      path: path,
      id: node.id,
      type: node.type,
      role: role,
      name: name,
      value: resolve(a11y.value, node, definition),
      state: state,
      description: description(node, definition),
      hidden: false
    }

    case a11y do
      %{orientation: source} -> Map.put(info, :orientation, resolve(source, node, definition))
      _none -> info
    end
  end

  # A `ListTile` is described by its subtitle and its trailing text, as its
  # `aria-describedby` lists both (docs/adr/R-032.md, D7).
  defp description(%Widget{type: "ListTile", props: props}, _definition) do
    case Enum.filter([props[:subtitle], props[:trailing_text]], &present_text?/1) do
      [] -> nil
      parts -> Enum.join(parts, " ")
    end
  end

  defp description(node, definition),
    do: description(Map.get(definition.accessibility, :description), node, definition)

  defp present_text?(text) when is_binary(text), do: String.trim(text) != ""
  defp present_text?(_text), do: false

  defp description(nil, _node, _definition), do: nil

  defp description(source, node, definition) do
    case resolve(source, node, definition) do
      text when is_binary(text) -> if String.trim(text) == "", do: nil, else: text
      _other -> nil
    end
  end

  defp resolve(nil, _node, _definition), do: nil

  # True when the prop is `nil` and has no default (docs/adr/R-032.md, D2.4).
  defp resolve({:absent, key}, %Widget{props: props}, definition),
    do: is_nil(Map.get(props, key)) and is_nil(prop_default(definition, key))

  defp resolve({:present, key}, %Widget{props: props}, _definition) do
    case Map.get(props, key) do
      text when is_binary(text) -> String.trim(text) != ""
      _other -> false
    end
  end

  defp resolve(:children, %Widget{children: children}, _definition) do
    case Enum.filter(children, &is_binary/1) do
      [] -> nil
      texts -> Enum.join(texts, " ")
    end
  end

  defp resolve(:text_content, %Widget{} = node, _definition) do
    case node |> collect_text([]) |> Enum.reverse() do
      [] -> nil
      texts -> Enum.join(texts)
    end
  end

  defp resolve({:prop, key}, %Widget{props: props}, definition) do
    case Map.get(props, key) do
      nil -> prop_default(definition, key)
      value -> value
    end
  end

  defp prop_default(definition, key) do
    case Enum.find(definition.props, &(&1.name == key)) do
      %{has_default: true, default: default} -> default
      _other -> nil
    end
  end
end
