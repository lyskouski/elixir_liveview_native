defmodule LiveViewNative.UI.Navigation do
  @moduledoc """
  Pure rules shared by the app structure widgets (`docs/adr/R-030.md`):
  `LiveViewNative.UI.Widgets.Scaffold`, `AppBar`, `TabBar`, `Tab`,
  `BottomNavigationBar`, `Drawer` and `NavigationItem`.

  Nothing here knows a platform. Every renderer, `LiveViewNative.UI.App`
  and `LiveViewNative.UI.ScreenManager` call the same functions, so the
  selected item, the forged-event check and the focus after a selection
  are the same everywhere.

    * **Bars and items.** A *bar* is a `TabBar` (its items are `Tab`s) or a
      `BottomNavigationBar` or `Drawer` (their items are
      `NavigationItem`s). A bar's `:selected` is the `:value` of one item.
    * **`resolve/1`** copies the bar's `:selected` into each item: `Tab`
      gets `selected: true | false`, `NavigationItem` gets
      `current: true | false`. A value the app set is replaced, as
      `LiveViewNative.UI.FormErrors.resolve/1` does for `:error`.
    * **`check_selection/2`** tells whether an `:on_select` value is the
      `:value` of an enabled item, so a forged or stale value never runs a
      handler.
    * **`references/1`** finds the widgets a bar names by id: the panel of
      a `TabBar` and the opener of a `Drawer`.
    * **`focus_target/3`** picks the widget to focus after a selection
      made a child screen manager navigate.
    * **`slots/1`** sorts the children of a `Scaffold`.

  The `__*_errors__` functions hold the structure rules that the widget
  modules return from `c:LiveViewNative.UI.WidgetDef.structure_errors/2`.
  """

  alias LiveViewNative.UI.{Event, Widget, WidgetDef}

  @bar_types ~w(TabBar BottomNavigationBar Drawer)
  @item_types %{
    "TabBar" => "Tab",
    "BottomNavigationBar" => "NavigationItem",
    "Drawer" => "NavigationItem"
  }
  @item_state %{"Tab" => :selected, "NavigationItem" => :current}
  @slot_types %{
    "AppBar" => :app_bar,
    "Drawer" => :drawer,
    "BottomNavigationBar" => :bottom_bar,
    "FloatingActionButton" => :fab
  }

  @typedoc "The reason of a structure error of the app structure widgets."
  @type structure_reason ::
          :blank_prop
          | :misplaced_item
          | :invalid_child
          | :too_few_items
          | :too_many_items
          | :duplicate_value
          | :unknown_selected
          | :duplicate_slot
          | :nested_scaffold
          | :empty_body
          | :unknown_panel
          | :invalid_panel
          | :unknown_opener

  @typedoc """
  The children of a `Scaffold` by slot. `body` holds every child that
  does not take a slot, in order.
  """
  @type slots :: %{
          app_bar: Widget.t() | nil,
          drawer: Widget.t() | nil,
          body: [Widget.t() | String.t()],
          bottom_bar: Widget.t() | nil,
          fab: Widget.t() | nil
        }

  @typedoc """
  The widgets the bars of a tree name by id: each `TabBar` panel with the
  id of the selected tab (or `nil`), the bar's label and the bar's id, and
  each `Drawer` opener with the drawer's id and whether it is open.
  """
  @type references :: %{
          panels: %{
            optional(String.t()) => %{
              tab_id: String.t() | nil,
              tab_label: String.t() | nil,
              label: String.t() | nil,
              tablist_id: String.t() | nil
            }
          },
          openers: %{optional(String.t()) => %{drawer_id: String.t() | nil, open: boolean()}}
        }

  @doc """
  Returns the bar widget types: `"TabBar"`, `"BottomNavigationBar"` and
  `"Drawer"`.

      iex> LiveViewNative.UI.Navigation.bar_types()
      ["TabBar", "BottomNavigationBar", "Drawer"]

  """
  @spec bar_types() :: [String.t()]
  def bar_types, do: @bar_types

  @doc """
  Returns the item type of a bar type, or `nil` for any other type.

      iex> LiveViewNative.UI.Navigation.item_type("TabBar")
      "Tab"
      iex> LiveViewNative.UI.Navigation.item_type("Drawer")
      "NavigationItem"
      iex> LiveViewNative.UI.Navigation.item_type("Column")
      nil

  """
  @spec item_type(String.t()) :: String.t() | nil
  def item_type(bar_type), do: Map.get(@item_types, bar_type)

  @doc """
  Sets the `selected` prop of every `Tab` and the `current` prop of every
  `NavigationItem` that is a direct child of its bar to whether its
  `:value` equals the bar's `:selected`. A value the app set is replaced.
  Items outside a bar and every other node are unchanged. Idempotent.

      iex> alias LiveViewNative.UI.{Navigation, Widget}
      iex> tabs = Widget.new("TabBar", [id: "t", label: "S", panel: "p", selected: "b"], [
      ...>   Widget.new("Tab", label: "A", value: "a"),
      ...>   Widget.new("Tab", label: "B", value: "b")
      ...> ])
      iex> Navigation.resolve(tabs).children |> Enum.map(& &1.props.selected)
      [false, true]

  """
  @spec resolve(Widget.t() | String.t()) :: Widget.t() | String.t()
  def resolve(%Widget{type: type, children: children} = widget) when type in @bar_types do
    item_type = Map.fetch!(@item_types, type)
    selected = Map.get(widget.props, :selected)

    children =
      Enum.map(children, fn
        %Widget{type: ^item_type, props: props} = item ->
          state = Map.fetch!(@item_state, item_type)
          value = Map.get(props, :value)
          item = %{item | props: Map.put(props, state, is_binary(value) and value == selected)}
          resolve(item)

        other ->
          resolve(other)
      end)

    %{widget | children: children}
  end

  def resolve(%Widget{children: children} = widget),
    do: %{widget | children: Enum.map(children, &resolve/1)}

  def resolve(text), do: text

  @doc """
  Returns `{:ok, item}`, the item child of `bar` whose `:value` equals
  `value`, or `:error`.

      iex> alias LiveViewNative.UI.{Navigation, Widget}
      iex> bar = Widget.new("Drawer", [id: "d", label: "Menu"], [
      ...>   Widget.new("NavigationItem", id: "n", label: "Home", value: "home")
      ...> ])
      iex> {:ok, item} = Navigation.item(bar, "home")
      iex> item.id
      "n"
      iex> Navigation.item(bar, "nope")
      :error

  """
  @spec item(Widget.t(), term()) :: {:ok, Widget.t()} | :error
  def item(%Widget{type: type, children: children}, value)
      when type in @bar_types and is_binary(value) do
    item_type = Map.fetch!(@item_types, type)

    case Enum.find(children, &match?(%Widget{type: ^item_type, props: %{value: ^value}}, &1)) do
      nil -> :error
      item -> {:ok, item}
    end
  end

  def item(_bar, _value), do: :error

  @doc """
  Checks an `:on_select` value sent for `bar`.

  Returns `:ok` when it is the `:value` of an item, `{:error,
  :invalid_value}` when no item has it (a forged or stale message), and
  `{:error, :disabled}` when that item is disabled. The reasons are those
  of `LiveViewNative.UI.Event`, so a rejected selection is logged like any
  other rejected event.

      iex> alias LiveViewNative.UI.{Navigation, Widget}
      iex> bar = Widget.new("BottomNavigationBar", [id: "b", label: "Main"], [
      ...>   Widget.new("NavigationItem", label: "A", value: "a"),
      ...>   Widget.new("NavigationItem", label: "B", value: "b", disabled: true)
      ...> ])
      iex> Navigation.check_selection(bar, "a")
      :ok
      iex> Navigation.check_selection(bar, "b")
      {:error, :disabled}
      iex> Navigation.check_selection(bar, "c")
      {:error, :invalid_value}

  """
  @spec check_selection(Widget.t(), term()) :: :ok | {:error, :invalid_value | :disabled}
  def check_selection(bar, value) do
    case item(bar, value) do
      {:ok, %Widget{props: %{disabled: true}}} -> {:error, :disabled}
      {:ok, _item} -> :ok
      :error -> {:error, :invalid_value}
    end
  end

  @doc """
  Returns the widgets the bars of `tree` name by id, in one pre-order
  walk: `%{panels: panels, openers: openers}` (see `t:references/0`).
  When two bars name the same id, the first one in pre-order wins.

      iex> alias LiveViewNative.UI.{Navigation, Widget}
      iex> tree = Widget.new("Column", [], [
      ...>   Widget.new("Drawer", [id: "d", label: "Menu", opener: "menu", open: true], [])
      ...> ])
      iex> Navigation.references(tree).openers
      %{"menu" => %{drawer_id: "d", open: true}}

  """
  @spec references(Widget.t()) :: references()
  def references(tree), do: collect_references(tree, %{panels: %{}, openers: %{}})

  defp collect_references(%Widget{type: "TabBar", props: props} = bar, acc) do
    acc =
      case Map.get(props, :panel) do
        panel when is_binary(panel) ->
          selected =
            case item(bar, Map.get(props, :selected)) do
              {:ok, tab} -> tab
              :error -> nil
            end

          info = %{
            tab_id: selected && selected.id,
            tab_label: selected && Map.get(selected.props, :label),
            label: Map.get(props, :label),
            tablist_id: bar.id
          }

          %{acc | panels: Map.put_new(acc.panels, panel, info)}

        _none ->
          acc
      end

    collect_children(bar, acc)
  end

  defp collect_references(%Widget{type: "Drawer", props: props} = drawer, acc) do
    acc =
      case Map.get(props, :opener) do
        opener when is_binary(opener) ->
          info = %{drawer_id: drawer.id, open: Map.get(props, :open) == true}
          %{acc | openers: Map.put_new(acc.openers, opener, info)}

        _none ->
          acc
      end

    collect_children(drawer, acc)
  end

  defp collect_references(%Widget{} = widget, acc), do: collect_children(widget, acc)
  defp collect_references(_text, acc), do: acc

  defp collect_children(%Widget{children: children}, acc),
    do: Enum.reduce(children, acc, &collect_references/2)

  @doc """
  Returns the id of the widget to focus after `event` made a child screen
  manager navigate, or `nil`. `old_tree` and `new_tree` are the trees
  before and after the event.

  For an event of a `TabBar`, `BottomNavigationBar` or `Drawer` the
  candidates are, in order: the item whose `:value` is `event.value`, for
  a `Drawer` its `:opener`, and the bar itself. The first one that is in
  `new_tree`, and not inside a closed `Drawer` (which renders nothing),
  wins, so focus stays on the pressed tab, or goes back to the menu
  button when the drawer closed. For any other widget it is
  `event.widget_id` when that id is in `new_tree` (`docs/adr/R-018.md`).
  """
  @spec focus_target(Widget.t(), Widget.t(), Event.t()) :: String.t() | nil
  def focus_target(old_tree, new_tree, %Event{widget_id: id, value: value}) do
    ids = ids(new_tree)

    candidates =
      case find(old_tree, id) do
        %Widget{type: type} = bar when type in @bar_types ->
          item_id =
            case item(bar, value) do
              {:ok, %Widget{id: item_id}} -> item_id
              :error -> nil
            end

          opener = if type == "Drawer", do: Map.get(bar.props, :opener)
          [item_id, opener, id]

        _other ->
          [id]
      end

    Enum.find(candidates, &(is_binary(&1) and &1 in ids))
  end

  @doc """
  Sorts the children of a `Scaffold` by slot. The first `AppBar`,
  `Drawer`, `BottomNavigationBar` and `FloatingActionButton` take their
  slots; every other child, a later one of a slot type included, goes to
  `body` in order. A tree that passed `LiveViewNative.UI.WidgetDef.validate_tree/2`
  has no such later child.

      iex> alias LiveViewNative.UI.{Navigation, Widget}
      iex> scaffold = Widget.new("Scaffold", [], [
      ...>   Widget.new("Text", [], ["Body"]),
      ...>   Widget.new("AppBar", title: "Home")
      ...> ])
      iex> slots = Navigation.slots(scaffold)
      iex> {slots.app_bar.props.title, length(slots.body)}
      {"Home", 1}

  """
  @spec slots(Widget.t()) :: slots()
  def slots(%Widget{children: children}) do
    empty = %{app_bar: nil, drawer: nil, body: [], bottom_bar: nil, fab: nil}

    slots =
      Enum.reduce(children, empty, fn child, acc ->
        with %Widget{type: type} <- child,
             {:ok, slot} <- Map.fetch(@slot_types, type),
             nil <- Map.fetch!(acc, slot) do
          Map.put(acc, slot, child)
        else
          _body -> %{acc | body: [child | acc.body]}
        end
      end)

    %{slots | body: Enum.reverse(slots.body)}
  end

  # Structure rules (docs/adr/R-030.md, D3)

  @doc false
  # `:blank_prop` for each of `props` (prop name to what it is) whose value
  # is a string that is blank after `String.trim/1`.
  @spec __blank_errors__(Widget.t(), WidgetDef.structure_context(), keyword(String.t())) ::
          [WidgetDef.error()]
  def __blank_errors__(%Widget{type: type, props: props}, ctx, names) do
    for {prop, what} <- names,
        value = Map.get(props, prop),
        is_binary(value) and String.trim(value) == "" do
      error(
        ctx.path,
        :props,
        :blank_prop,
        prop,
        "#{article(type)} #{type}'s #{inspect(prop)} is #{what}, so it cannot be empty or " <>
          "only whitespace; " <>
          "set #{inspect(prop)} to text"
      )
    end
  end

  @doc false
  # `:misplaced_item` for an item whose parent is not one of `parents`.
  @spec __item_errors__(Widget.t(), WidgetDef.structure_context(), [String.t()]) ::
          [WidgetDef.error()]
  def __item_errors__(%Widget{type: type}, ctx, parents) do
    case ctx.parent do
      %Widget{type: parent} when is_binary(parent) ->
        if parent in parents, do: [], else: [misplaced(type, ctx.path, parents)]

      nil ->
        [misplaced(type, ctx.path, parents)]
    end
  end

  defp misplaced(type, path, parents) do
    error(
      path,
      :type,
      :misplaced_item,
      nil,
      "a #{type} is one item of a #{Enum.join(parents, " or a ")} and is valid only as its " <>
        "direct child; move it into one"
    )
  end

  @doc false
  # The child rules of a bar: `:invalid_child` per child that is not an
  # item, `:too_few_items` or `:too_many_items` outside `min..max` (`max`
  # may be `:infinity`), `:duplicate_value` per later item with an earlier
  # sibling's value, and `:unknown_selected`.
  @spec __bar_errors__(
          Widget.t(),
          WidgetDef.structure_context(),
          non_neg_integer(),
          pos_integer() | :infinity
        ) :: [WidgetDef.error()]
  def __bar_errors__(%Widget{type: type, props: props, children: children}, ctx, min, max) do
    item_type = Map.fetch!(@item_types, type)
    path = ctx.path

    {invalid, items} =
      children
      |> Enum.with_index()
      |> Enum.reduce({[], []}, fn
        {%Widget{type: ^item_type} = item, i}, {invalid, items} ->
          {invalid, [{item, path ++ [i]} | items]}

        {child, i}, {invalid, items} ->
          what = if is_binary(child), do: "text", else: "a #{child.type}"

          error =
            error(
              path ++ [i],
              :children,
              :invalid_child,
              nil,
              "a #{type} holds only #{item_type} children, got #{what}; wrap each item in a " <>
                item_type
            )

          {[error | invalid], items}
      end)

    items = Enum.reverse(items)
    count = length(items)

    count_errors =
      cond do
        count < min ->
          [
            error(
              path,
              :children,
              :too_few_items,
              nil,
              "a #{type} needs at least #{min} #{item_type} children, got #{count}; add items"
            )
          ]

        max != :infinity and count > max ->
          [
            error(
              path,
              :children,
              :too_many_items,
              nil,
              "a #{type} holds at most #{max} #{item_type} children, got #{count}; move the " <>
                "others into a Drawer"
            )
          ]

        true ->
          []
      end

    {duplicates, _seen} =
      Enum.reduce(items, {[], %{}}, fn {item, item_path}, {acc, seen} ->
        value = Map.get(item.props, :value)

        case seen do
          %{^value => first_path} ->
            error =
              item_path
              |> error(
                :props,
                :duplicate_value,
                :value,
                "two #{item_type}s of one #{type} have the :value #{inspect(value)}, so a " <>
                  "selection could not tell them apart; give each item its own :value"
              )
              |> Map.put(:first_path, first_path)

            {[error | acc], seen}

          _new ->
            {acc, Map.put(seen, value, item_path)}
        end
      end)

    selected = Map.get(props, :selected)

    unknown =
      if is_binary(selected) and
           not Enum.any?(items, fn {item, _} -> Map.get(item.props, :value) == selected end) do
        [
          error(
            path,
            :props,
            :unknown_selected,
            :selected,
            "a #{type}'s :selected must be the :value of one of its #{item_type} children, " <>
              "got: #{inspect(selected)}; add the item or change :selected"
          )
        ]
      else
        []
      end

    count_errors ++ unknown ++ Enum.reverse(invalid) ++ Enum.reverse(duplicates)
  end

  @doc false
  # The `:panel` rules of a `TabBar`: `:unknown_panel` when no widget of
  # the tree has that id; `:invalid_panel` when it is the bar itself or a
  # node inside it, when its role is not `:generic`, or when an earlier
  # `TabBar` names the same panel (with `first_path`).
  @spec __panel_errors__(Widget.t(), WidgetDef.structure_context()) :: [WidgetDef.error()]
  def __panel_errors__(%Widget{props: %{panel: panel}} = bar, ctx) when is_binary(panel) do
    case find_path(ctx.root, panel, []) do
      nil ->
        [unknown_panel(ctx.path, panel)]

      {panel_widget, panel_path} ->
        cond do
          List.starts_with?(panel_path, ctx.path) ->
            [
              invalid_panel(
                ctx.path,
                "the panel #{inspect(panel)} is the TabBar itself or inside it; name the " <>
                  "widget that shows the selected tab's content"
              )
            ]

          role(ctx.definitions, panel_widget) != :generic ->
            [
              invalid_panel(
                ctx.path,
                "the panel #{inspect(panel)} is a #{panel_widget.type}, whose role is not " <>
                  ":generic; use a layout container such as a Column as the panel"
              )
            ]

          true ->
            earlier_bar(ctx.root, panel, ctx.path, bar)
        end
    end
  end

  def __panel_errors__(_bar, _ctx), do: []

  defp earlier_bar(root, panel, path, _bar) do
    case root |> all_tab_bars() |> Enum.find(fn {_path, other} -> other == panel end) do
      {^path, _panel} ->
        []

      {first_path, _panel} ->
        [
          path
          |> invalid_panel(
            "the panel #{inspect(panel)} is already named by the TabBar at " <>
              "#{inspect(first_path)}; a panel belongs to one TabBar"
          )
          |> Map.put(:first_path, first_path)
        ]

      nil ->
        []
    end
  end

  # Every `TabBar` of `tree` as `{path, panel}`, in pre-order.
  defp all_tab_bars(tree), do: tree |> tab_bars([], []) |> Enum.reverse()

  defp tab_bars(%Widget{type: "TabBar", props: props, children: children}, path, acc) do
    children_bars(children, path, [{path, Map.get(props, :panel)} | acc])
  end

  defp tab_bars(%Widget{children: children}, path, acc), do: children_bars(children, path, acc)
  defp tab_bars(_text, _path, acc), do: acc

  defp children_bars(children, path, acc) do
    children
    |> Enum.with_index()
    |> Enum.reduce(acc, fn {child, i}, acc -> tab_bars(child, path ++ [i], acc) end)
  end

  @doc false
  # `:unknown_panel` for a panel id that is not in `tree` (an `Adaptive`
  # layout that is not chosen dropped it). Used by renderers after
  # `LiveViewNative.UI.Adaptive.resolve/2`.
  @spec __missing_panels__(Widget.t()) :: [WidgetDef.error()]
  def __missing_panels__(tree) do
    tree
    |> all_tab_bars()
    |> Enum.flat_map(fn {path, panel} ->
      if is_binary(panel) and find_path(tree, panel, []) == nil,
        do: [unknown_panel(path, panel)],
        else: []
    end)
  end

  defp unknown_panel(path, panel) do
    error(
      path,
      :props,
      :unknown_panel,
      :panel,
      "a TabBar's :panel must be the id of a widget in the same tree that shows the " <>
        "selected tab's content, but no widget has the id #{inspect(panel)}"
    )
  end

  defp invalid_panel(path, text), do: error(path, :props, :invalid_panel, :panel, text)

  @doc false
  # `:unknown_opener` for an `:opener` that is not the id of a widget with
  # role `:button` that declares `:on_press`.
  @spec __opener_errors__(Widget.t(), WidgetDef.structure_context()) :: [WidgetDef.error()]
  def __opener_errors__(%Widget{type: type, props: %{opener: opener}}, ctx)
      when is_binary(opener) do
    found = find_path(ctx.root, opener, [])

    ok? =
      case found do
        {%Widget{type: type} = widget, _path} ->
          definition = Map.get(ctx.definitions, type)

          role(ctx.definitions, widget) == :button and is_map(definition) and
            Map.has_key?(Map.get(definition, :events, %{}), :on_press)

        nil ->
          false
      end

    if ok? do
      []
    else
      [
        error(
          ctx.path,
          :props,
          :unknown_opener,
          :opener,
          "#{article(type)} #{type}'s :opener must be the id of the button that opens it, " <>
            "but " <>
            if(found,
              do: "#{inspect(opener)} is not a button with on_press",
              else: "no widget has the id #{inspect(opener)}"
            )
        )
      ]
    end
  end

  def __opener_errors__(_drawer, _ctx), do: []

  @doc false
  # The `Scaffold` rules: `:nested_scaffold`, `:duplicate_slot` per later
  # child of a slot type (with `first_path`), then `:empty_body`.
  @spec __scaffold_errors__(Widget.t(), WidgetDef.structure_context()) :: [WidgetDef.error()]
  def __scaffold_errors__(%Widget{children: children}, ctx) do
    nested =
      if "Scaffold" in ctx.ancestors do
        [
          error(
            ctx.path,
            :type,
            :nested_scaffold,
            nil,
            "a Scaffold can't be inside another Scaffold, because a page has one main " <>
              "landmark; render the inner content without a Scaffold"
          )
        ]
      else
        []
      end

    {duplicates, _seen, body} =
      children
      |> Enum.with_index()
      |> Enum.reduce({[], %{}, 0}, fn {child, i}, {acc, seen, body} ->
        case child do
          %Widget{type: type} when is_map_key(@slot_types, type) ->
            case seen do
              %{^type => first_path} ->
                error =
                  (ctx.path ++ [i])
                  |> error(
                    :type,
                    :duplicate_slot,
                    nil,
                    "a Scaffold has one #{type}, but this is a second one; remove it or move " <>
                      "it out of the Scaffold"
                  )
                  |> Map.put(:first_path, first_path)

                {[error | acc], seen, body}

              _first ->
                {acc, Map.put(seen, type, ctx.path ++ [i]), body}
            end

          _body ->
            {acc, seen, body + 1}
        end
      end)

    empty =
      if body == 0 do
        [
          error(
            ctx.path,
            :children,
            :empty_body,
            nil,
            "a Scaffold needs body content besides its AppBar, Drawer, BottomNavigationBar " <>
              "and FloatingActionButton; add the screen's content as a child"
          )
        ]
      else
        []
      end

    nested ++ Enum.reverse(duplicates) ++ empty
  end

  # Tree helpers

  defp article(<<first, _rest::binary>>) when first in ~c"AEIOU", do: "an"
  defp article(_type), do: "a"

  # The role of the instance, so a static `ListTile` or `Chip` is not taken
  # for a button (docs/adr/R-032.md, D2.2).
  defp role(definitions, %Widget{type: type} = widget) do
    case Map.get(definitions, type) do
      %{accessibility: _} = definition -> WidgetDef.role(definition, widget)
      _none -> nil
    end
  end

  defp find(%Widget{id: id} = widget, id) when is_binary(id), do: widget

  defp find(%Widget{children: children}, id) do
    Enum.find_value(children, &find(&1, id))
  end

  defp find(_text, _id), do: nil

  defp find_path(%Widget{id: id} = widget, id, path) when is_binary(id), do: {widget, path}

  defp find_path(%Widget{children: children}, id, path) do
    children
    |> Enum.with_index()
    |> Enum.find_value(fn {child, i} -> find_path(child, id, path ++ [i]) end)
  end

  defp find_path(_text, _id, _path), do: nil

  # A closed Drawer renders nothing, so neither it nor its items can take
  # focus.
  defp ids(%Widget{type: "Drawer", props: props, id: id, children: children}) do
    if Map.get(props, :open, false) == true,
      do: own_id(id) ++ Enum.flat_map(children, &ids/1),
      else: []
  end

  defp ids(%Widget{id: id, children: children}) do
    own_id(id) ++ Enum.flat_map(children, &ids/1)
  end

  defp ids(_text), do: []

  defp own_id(id) when is_binary(id), do: [id]
  defp own_id(_id), do: []

  defp error(path, field, reason, prop, text) do
    %{
      path: path,
      field: field,
      reason: reason,
      prop: prop,
      message: "widget at path #{inspect(path)}: #{text}"
    }
  end
end
