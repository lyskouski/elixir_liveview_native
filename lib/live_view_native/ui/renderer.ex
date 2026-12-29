defmodule LiveViewNative.UI.Renderer do
  @moduledoc """
  The contract every platform renderer of the widget pipeline implements.

  ADR 0001 fixes one pipeline: `~LVN` template, then a
  `LiveViewNative.UI.Widget` tree, then `LiveViewNative.UI.Diff` ops, then
  one renderer per platform (HTML, SwiftUI, Jetpack). This behaviour is the
  last step. A renderer gets its first whole tree through `c:render/2` and
  every later change as a list of ops through `c:apply_ops/2`. The caller
  owns the renderer's state; the state is opaque to it. See
  `docs/adr/R-006.md` for the reasons behind every rule below.

  This module is unrelated to `LiveViewNative.Renderer`
  (`lib/live_view_native/renderer.ex`), which compiles templates and
  dispatches `render/2` by interface. That module stays unchanged.

  ## Flow

      {:ok, state} = MyRenderer.render(old_tree, opts)
      ops = LiveViewNative.UI.Diff.diff(old_tree, new_tree)

      case MyRenderer.apply_ops(state, ops) do
        {:ok, state} -> state
        # keep the previous state; its output is unchanged
        {:error, _reason} -> state
      end

  ## Contract

  Every implementation must keep these rules.

    * **(a) Round trip.** For valid trees `old` and `new`, `render(old, opts)`
      followed by `apply_ops(state, Diff.diff(old, new))` gives the same
      output as `render(new, opts)`. "Output" means what the platform shows
      (DOM, markup sent to a client, or
      `LiveViewNative.UI.TestRenderer.tree/1`), not bookkeeping such as logs
      or caches.
    * **(b) Identity.** An `:update` or `:move` on a keyed node (non-nil
      `id`) keeps that node's platform identity. It must not recreate the
      node, so keyboard focus and screen reader position stay on it
      (WCAG 2.4.3). A `:remove` destroys identity, even if a node with the
      same id is inserted elsewhere in the same op list.
    * **(c) Accessibility.** A renderer exposes each widget's role, name,
      value and state as declared by its `LiveViewNative.UI.WidgetDef`
      accessibility declaration, with prop defaults applied, and hides
      decorative widgets with all their descendants from assistive
      technology (WCAG 1.1.1, 1.3.1, 4.1.2). `role: :generic` exposes no role
      of its own but keeps its children exposed.
    * **(d) Errors.** On `{:error, _}` from `c:apply_ops/2` the caller keeps
      its previous state, and that state's output must be unchanged.
      Renderers with side effects must stage changes and commit them only on
      success.
    * **Order.** Ops are applied in list order, with the meaning given in the
      `LiveViewNative.UI.Diff` moduledoc. A renderer must not assume ids are
      unique between two ops of one list; it may only rely on the uniqueness
      of ids in the final tree.
  """

  @typedoc "The renderer's own state. Opaque to callers."
  @type state :: term()

  @typedoc "A module that implements this behaviour."
  @type t :: module()

  @doc """
  Renders a whole tree from scratch and returns a new renderer state.

  The renderer defines the state and the options it accepts. There is no
  way to re-render into an existing state: callers diff and use
  `c:apply_ops/2`.
  """
  @callback render(tree :: LiveViewNative.UI.Widget.t(), opts :: keyword()) ::
              {:ok, state()} | {:error, term()}

  @doc """
  Applies `ops` to the rendered tree, in list order, with the meaning given
  in the `LiveViewNative.UI.Diff` moduledoc.

  On `{:error, _}` the previous state stays valid and its output is
  unchanged (contract point (d)).
  """
  @callback apply_ops(state(), ops :: [LiveViewNative.UI.Diff.op()]) ::
              {:ok, state()} | {:error, term()}
end
