defmodule LiveViewNative.UI.Display do
  @moduledoc """
  Pure rules shared by the display widgets (`docs/adr/R-032.md`):
  `LiveViewNative.UI.Widgets.Card`, `ListTile`, `Divider`, `Chip`, `Badge`,
  `Avatar`, `LinearProgress` and `CircularProgress`.

  Nothing here knows a platform. Every renderer and
  `LiveViewNative.UI.TestRenderer` call the same functions, so the text of
  a badge (`99+`), the filled part of a progress bar and whether a part
  button is disabled are computed once.

  The functions read the props as given and fall back to the defaults of
  the widget definitions, so they also work on a tree that was not
  validated (and so has no defaults filled in).

  The `__*_errors__` functions hold the structure rules that the widget
  modules return from `c:LiveViewNative.UI.WidgetDef.structure_errors/2`.
  """

  alias LiveViewNative.UI.{Widget, WidgetDef}

  @url_schemes ["http", "https"]

  # The roles a `Badge` child may have: those whose HTML element takes
  # `aria-describedby` and whose description screen readers read. Static
  # text, a `:generic` box and an unlabelled group drop it, so the count
  # would never be heard (docs/adr/R-032.md, D3).
  @describable_roles [
    :button,
    :checkbox,
    :radio,
    :switch,
    :slider,
    :textbox,
    :combobox,
    :image
  ]

  @typedoc "The reason of a structure error of the display widgets."
  @type structure_reason ::
          :missing_alt
          | :conflicting_alt
          | :invalid_image_source
          | :invalid_prop_value
          | :children_not_allowed
          | :invalid_child
          | :duplicate_slot
          | :invalid_range
          | :out_of_range
          | :missing_required_prop
          | :state_without_event
          | :blank_prop

  @doc """
  Returns why the picture source of an `Image` or `Avatar` is invalid, or
  `nil` when it is valid.

  `props` holds `:asset` (a relative path under the app's static files)
  and `:url` (an absolute `http` or `https` URL). Exactly one must be set.
  A blank string counts as set, so it fails the asset or URL rule. The
  text never repeats the rejected source.

      iex> alias LiveViewNative.UI.Display
      iex> Display.image_source_problem(%{asset: "images/ada.png"})
      nil
      iex> Display.image_source_problem(%{url: "ftp://example.com/ada.png"})
      ":url must use http or https"
      iex> Display.image_source_problem(%{url: "javascript:alert(1)"})
      ":url must be an absolute http or https URL with a host"
      iex> Display.image_source_problem(%{})
      "neither is set; set one of them"

  """
  @spec image_source_problem(map()) :: String.t() | nil
  def image_source_problem(props) do
    case {props[:asset], props[:url]} do
      {nil, nil} -> "neither is set; set one of them"
      {asset, nil} -> asset_problem(asset)
      {nil, url} -> url_problem(url)
      {_asset, _url} -> "both are set; remove one of them"
    end
  end

  defp asset_problem(asset) do
    cond do
      String.trim(asset) == "" ->
        ":asset is blank; give a path such as \"images/logo.png\""

      # Browsers drop tabs and newlines from URLs, so "\n/host/x.png" would
      # become the external "//host/x.png" after the renderer adds "/".
      Regex.match?(~r/[\x00-\x1F\x7F]/, asset) ->
        ":asset contains a control character; give a plain relative path"

      String.starts_with?(asset, ["/", "\\"]) ->
        ":asset is absolute; give a path relative to the static root"

      String.contains?(asset, "\\") ->
        ":asset contains a backslash; use / between folders"

      String.contains?(asset, "..") ->
        ":asset contains \"..\"; give a path inside the static root"

      Regex.match?(~r/^[A-Za-z][A-Za-z0-9+.\-]*:/, asset) ->
        ":asset has a URL scheme; use :url for a network image"

      true ->
        nil
    end
  end

  defp url_problem(url) do
    case URI.new(url) do
      {:ok, %URI{scheme: scheme, host: host}}
      when is_binary(scheme) and is_binary(host) and host != "" ->
        if String.downcase(scheme) in @url_schemes,
          do: nil,
          else: ":url must use http or https"

      _invalid ->
        ":url must be an absolute http or https URL with a host"
    end
  end

  @doc """
  Returns whether `widget` binds `:on_press`, which makes a `ListTile` or a
  `Chip` a button.

      iex> alias LiveViewNative.UI.{Display, Widget}
      iex> Display.pressable?(Widget.new("Chip", id: "py", label: "Python", events: [on_press: "tag"]))
      true
      iex> Display.pressable?(Widget.new("Chip", label: "Python"))
      false

  """
  @spec pressable?(Widget.t()) :: boolean()
  def pressable?(%Widget{events: events}) when is_map(events), do: is_map_key(events, :on_press)
  def pressable?(_widget), do: false

  @doc """
  Returns the visible text of a `Badge`: the count, `"<max>+"` above
  `:max`, `""` for a dot (no `:count`), or `nil` when nothing is shown
  (`count: 0` with `show_zero: false`).

      iex> alias LiveViewNative.UI.{Display, Widget}
      iex> Display.badge_text(Widget.new("Badge", label: "3 unread", count: 3))
      "3"
      iex> Display.badge_text(Widget.new("Badge", label: "Many", count: 120))
      "99+"
      iex> Display.badge_text(Widget.new("Badge", label: "New"))
      ""
      iex> Display.badge_text(Widget.new("Badge", label: "None", count: 0))
      nil

  """
  @spec badge_text(Widget.t()) :: String.t() | nil
  def badge_text(%Widget{props: props}) do
    max = prop(props, :max, 99)

    case Map.get(props, :count) do
      nil -> ""
      0 -> if prop(props, :show_zero, false) == true, do: "0", else: nil
      count when is_integer(count) and count > max -> "#{max}+"
      count when is_integer(count) -> Integer.to_string(count)
    end
  end

  @doc """
  Returns the filled part of a `LinearProgress` or `CircularProgress`,
  `(value - min) / (max - min)` as a float clamped to `0.0..1.0`, or `nil`
  when it is indeterminate (`value: nil`).

      iex> alias LiveViewNative.UI.{Display, Widget}
      iex> Display.progress_fraction(Widget.new("LinearProgress", label: "Upload", value: 40))
      0.4
      iex> Display.progress_fraction(Widget.new("LinearProgress", label: "Upload", value: 3, min: 1, max: 5))
      0.5
      iex> Display.progress_fraction(Widget.new("LinearProgress", label: "Upload"))
      nil

  """
  @spec progress_fraction(Widget.t()) :: float() | nil
  def progress_fraction(%Widget{props: props}) do
    low = prop(props, :min, 0)
    high = prop(props, :max, 100)

    case Map.get(props, :value) do
      value when is_number(value) and is_number(low) and is_number(high) and high > low ->
        fraction = (value - low) / (high - low)
        fraction |> Kernel.max(0.0) |> Kernel.min(1.0)

      value when is_number(value) ->
        0.0

      _indeterminate ->
        nil
    end
  end

  @doc """
  Returns whether the part button that sends one event is disabled: the
  widget's own `:disabled` prop is `true`, or the prop the event spec's
  `part` names in `:disabled` is `true` (`docs/adr/R-032.md`, D2.5).

  `event_spec` is one entry of the definition's `:events` map. An event
  without a `part` is disabled only by `:disabled`.

      iex> alias LiveViewNative.UI.{Display, Widget}
      iex> spec = LiveViewNative.UI.Widgets.Chip.__widget_def__().events.on_delete
      iex> Display.part_disabled?(Widget.new("Chip", label: "Py", delete_disabled: true), spec)
      true
      iex> Display.part_disabled?(Widget.new("Chip", label: "Py"), spec)
      false

  """
  @spec part_disabled?(Widget.t(), map()) :: boolean()
  def part_disabled?(%Widget{props: props}, event_spec) do
    own = Map.get(props, :disabled) == true

    part =
      case event_spec do
        %{part: %{disabled: {:prop, prop}}} -> Map.get(props, prop) == true
        _none -> false
      end

    own or part
  end

  @doc """
  Returns the prop that holds the keymap action of `event`: the `:action`
  of its `part` when it declares one, and `:action` otherwise.

  `events` is the definition's `:events` map.

      iex> alias LiveViewNative.UI.Display
      iex> events = LiveViewNative.UI.Widgets.Chip.__widget_def__().events
      iex> Display.action_prop(events, :on_delete)
      :delete_action
      iex> Display.action_prop(events, :on_press)
      :action

  """
  @spec action_prop(map(), atom()) :: atom()
  def action_prop(events, event) do
    case events do
      %{^event => %{part: %{action: action}}} when is_atom(action) and not is_nil(action) ->
        action

      _other ->
        :action
    end
  end

  @doc """
  Returns the part events of a definition's `:events` map in sorted order,
  each as `{event, action_prop, disabled_prop}` (`docs/adr/R-034.md`, D5).
  `action_prop` and `disabled_prop` are `nil` when the part declares none.

  `LiveViewNative.UI.HTMLRenderer`, `LiveViewNative.UI.App` and
  `LiveViewNative.UI.Test` read every part through it, so a new widget with
  `part:` events needs no type-specific code there.

      iex> alias LiveViewNative.UI.Display
      iex> Display.part_specs(LiveViewNative.UI.Widgets.Chip.__widget_def__().events)
      [{:on_delete, :delete_action, :delete_disabled}]
      iex> Display.part_specs(LiveViewNative.UI.Widgets.Button.__widget_def__().events)
      []

  """
  @spec part_specs(map()) :: [{atom(), atom() | nil, atom() | nil}]
  def part_specs(events) when is_map(events) do
    for {event, %{part: %{} = part}} <- Enum.sort(events) do
      disabled =
        case Map.get(part, :disabled) do
          {:prop, prop} -> prop
          _none -> nil
        end

      {event, Map.get(part, :action), disabled}
    end
  end

  @gesture_parts [
    :on_double_tap,
    :on_long_press,
    :on_swipe_down,
    :on_swipe_left,
    :on_swipe_right,
    :on_swipe_up
  ]

  @doc """
  Returns the events of a `GestureDetector` that are bound and enabled, in
  the order of the Web's `data-lvn-gestures`: `:on_tap` first, then the
  other gestures in sorted order (`docs/adr/R-034.md`, D5). A disabled
  detector has none, and a gesture whose `<g>_disabled` is `true` is left
  out.

      iex> alias LiveViewNative.UI.{Display, Widget}
      iex> row = Widget.new("GestureDetector", [id: "row", label: "Ada", swipe_left_label: "Archive", swipe_right_label: "Pin", swipe_right_disabled: true, events: [on_swipe_left: "archive", on_tap: "open", on_swipe_right: "pin"]], [Widget.new("Text", text: "Ada")])
      iex> Display.gesture_events(row)
      [:on_tap, :on_swipe_left]
      iex> Display.gesture_events(%{row | props: Map.put(row.props, :disabled, true)})
      []

  """
  @spec gesture_events(Widget.t()) :: [atom()]
  def gesture_events(%Widget{props: props, events: events}) when is_map(events) do
    if Map.get(props, :disabled) == true do
      []
    else
      for event <- [:on_tap | @gesture_parts],
          is_map_key(events, event),
          Map.get(props, gesture_prop(event, "disabled")) != true,
          do: event
    end
  end

  def gesture_events(_widget), do: []

  # `:double_tap_label` for `(:on_double_tap, "label")`, and so on. The
  # atoms are built at compile time, so the result does not depend on
  # which other modules happen to be loaded when this runs.
  @gesture_props for event <- @gesture_parts,
                     suffix <- ["label", "disabled"],
                     into: %{},
                     do:
                       {{event, suffix},
                        String.to_atom(
                          String.replace_prefix(Atom.to_string(event), "on_", "") <>
                            "_" <> suffix
                        )}

  defp gesture_prop(:on_tap, _suffix), do: nil
  defp gesture_prop(event, suffix), do: Map.fetch!(@gesture_props, {event, suffix})

  # Structure rules (docs/adr/R-032.md, D3)

  @doc false
  # The structure rules of a `GestureDetector` (docs/adr/R-034.md, D3):
  # `:invalid_child` unless it has exactly one widget child with no control
  # in its subtree; `:missing_required_prop` for a bound gesture without
  # its `<g>_label`; `:state_without_event` for `<g>_disabled: true` on an
  # unbound gesture.
  @spec __gesture_detector_errors__(Widget.t(), WidgetDef.structure_context()) ::
          [WidgetDef.error()]
  def __gesture_detector_errors__(%Widget{props: props, events: events} = widget, ctx) do
    events = if is_map(events), do: events, else: %{}

    child =
      case gesture_child_problem(widget, ctx) do
        nil ->
          []

        problem ->
          [
            error(
              ctx.path,
              :children,
              :invalid_child,
              nil,
              "a GestureDetector makes one widget react to gestures, but #{problem}"
            )
          ]
      end

    labels =
      for event <- @gesture_parts,
          is_map_key(events, event),
          label = gesture_prop(event, "label"),
          is_nil(props[label]) do
        "on_" <> gesture = Atom.to_string(event)

        error(
          ctx.path,
          :props,
          :missing_required_prop,
          label,
          "a GestureDetector that binds #{event} needs #{inspect(label)}, because the " <>
            "#{String.replace(gesture, "_", " ")} button needs a name; write what it does, " <>
            "for example \"Archive message\", so it can be translated"
        )
      end

    states =
      for event <- @gesture_parts,
          not is_map_key(events, event),
          disabled = gesture_prop(event, "disabled"),
          props[disabled] == true do
        state_error(
          ctx.path,
          disabled,
          "a GestureDetector's #{inspect(disabled)} turns off #{event}, which is not bound; " <>
            "bind #{event} or remove #{inspect(disabled)}"
        )
      end

    child ++ labels ++ states
  end

  defp gesture_child_problem(%Widget{children: children}, ctx) do
    case children do
      [%Widget{} = child] ->
        case control_in(child, ctx.definitions, [0]) do
          nil ->
            nil

          {type, path} ->
            where =
              if path == [0], do: "its child", else: "the widget at child path #{inspect(path)}"

            "#{where} is #{article(type)} #{type}, a control; a control inside the gesture " <>
              "surface cannot be reached by keyboard or screen reader, so move it out and " <>
              "use a gesture or its button instead"
        end

      [text] when is_binary(text) ->
        "its child is text; wrap it in a Text widget"

      other ->
        "it has #{length(other)} children; give it exactly one, the surface the gestures " <>
          "act on, for example a Container"
    end
  end

  # The type and path (relative to the detector) of the first control in
  # `widget`'s subtree in pre-order: a widget whose instance role is
  # interactive, or that binds any event. `nil` when there is none.
  defp control_in(%Widget{type: type, events: events, children: children} = widget, defs, path) do
    role =
      case Map.get(defs, type) do
        %{} = definition -> WidgetDef.role(definition, widget)
        nil -> nil
      end

    bound? = is_map(events) and map_size(events) > 0

    if bound? or role in WidgetDef.interactive_roles() do
      {type, path}
    else
      (children || [])
      |> Enum.with_index()
      |> Enum.find_value(fn {child, i} -> control_in(child, defs, path ++ [i]) end)
    end
  end

  defp control_in(_text, _defs, _path), do: nil

  @doc false
  # `:children_not_allowed` when `widget` has any child.
  @spec __children_errors__(Widget.t(), WidgetDef.structure_context()) :: [WidgetDef.error()]
  def __children_errors__(%Widget{type: type, children: [_ | _]}, ctx) do
    [
      error(
        ctx.path,
        :children,
        :children_not_allowed,
        nil,
        "#{article(type)} #{type} has no children; remove them"
      )
    ]
  end

  def __children_errors__(_widget, _ctx), do: []

  @doc false
  # `:missing_alt`, `:conflicting_alt`, `:invalid_image_source` and
  # `:invalid_prop_value` (initials) of an `Avatar`.
  @spec __avatar_errors__(Widget.t(), WidgetDef.structure_context()) :: [WidgetDef.error()]
  def __avatar_errors__(%Widget{props: props}, ctx) do
    decorative? = Map.get(props, :decorative) == true
    labelled? = present?(props[:label])

    alt =
      cond do
        decorative? and labelled? ->
          [
            error(
              ctx.path,
              :props,
              :conflicting_alt,
              :label,
              "a decorative Avatar is hidden from screen readers, so its :label would never " <>
                "be read; remove :label or set decorative: false"
            )
          ]

        not decorative? and is_nil(props[:label]) ->
          [
            error(
              ctx.path,
              :props,
              :missing_alt,
              :label,
              "an Avatar needs :label, the name of the person or thing it shows, which a " <>
                "screen reader reads instead of the picture; set :label, or set " <>
                "decorative: true when a nearby text already names it"
            )
          ]

        true ->
          []
      end

    source =
      if is_nil(props[:asset]) and is_nil(props[:url]) do
        []
      else
        case image_source_problem(props) do
          nil ->
            []

          problem ->
            [
              error(
                ctx.path,
                :props,
                :invalid_image_source,
                nil,
                "an Avatar shows either a relative :asset path from the app's static files " <>
                  "or an http(s) :url, but #{problem}"
              )
            ]
        end
      end

    initials =
      case props[:initials] do
        text when is_binary(text) ->
          if String.length(String.trim(text)) > 3 do
            [
              error(
                ctx.path,
                :props,
                :invalid_prop_value,
                :initials,
                "an Avatar's :initials must fit the circle, so they have at most 3 " <>
                  "characters, got #{String.length(String.trim(text))}; shorten them"
              )
            ]
          else
            []
          end

        _none ->
          []
      end

    alt ++ source ++ initials
  end

  @doc false
  # `:invalid_child` when a `Badge` has not exactly one widget child that
  # is exposed, and `:out_of_range` for `count < 0` or `max < 1`.
  @spec __badge_errors__(Widget.t(), WidgetDef.structure_context()) :: [WidgetDef.error()]
  def __badge_errors__(%Widget{props: props, children: children}, ctx) do
    problem =
      case children do
        # The child of a `Tooltip` is already a focusable control
        # (`Overlay`'s own `:invalid_child`), and the badge's label passes
        # through to it.
        [%Widget{type: "Tooltip"}] ->
          nil

        [%Widget{type: type} = child] ->
          case Map.get(ctx.definitions, type) do
            %{} = definition ->
              cond do
                WidgetDef.hidden?(definition, child) ->
                  "its child #{type} is hidden from screen readers, so it cannot carry the " <>
                    "badge's description; give it a child that is exposed"

                WidgetDef.role(definition, child) not in @describable_roles ->
                  "its child #{type} has role " <>
                    "#{inspect(WidgetDef.role(definition, child))}, and screen readers do " <>
                    "not read a description there; mark a button, an input or an image " <>
                    "instead"

                true ->
                  nil
              end

            nil ->
              nil
          end

        [text] when is_binary(text) ->
          "its child is text; give it one widget, for example an IconButton"

        other ->
          "it has #{length(other)} children; give it exactly one, the widget the badge " <>
            "is attached to"
      end

    child =
      if problem do
        [
          error(
            ctx.path,
            :children,
            :invalid_child,
            nil,
            "a Badge marks one widget, but #{problem}"
          )
        ]
      else
        []
      end

    count =
      case props[:count] do
        count when is_integer(count) and count < 0 ->
          [
            error(
              ctx.path,
              :props,
              :out_of_range,
              :count,
              "a Badge's :count must be 0 or more, got: #{count}; leave :count out for a dot"
            )
          ]

        _ok ->
          []
      end

    max =
      case props[:max] do
        max when is_integer(max) and max < 1 ->
          [
            error(
              ctx.path,
              :props,
              :out_of_range,
              :max,
              "a Badge's :max must be 1 or more, got: #{max}"
            )
          ]

        _ok ->
          []
      end

    child ++ count ++ max
  end

  @doc false
  # `:invalid_range` for `min >= max`, else `:out_of_range` for a `value`
  # outside `min..max`, as for a `Slider`.
  @spec __progress_errors__(Widget.t(), WidgetDef.structure_context()) :: [WidgetDef.error()]
  def __progress_errors__(%Widget{type: type, props: props}, ctx) do
    min = prop(props, :min, 0)
    max = prop(props, :max, 100)

    cond do
      min >= max ->
        [
          error(
            ctx.path,
            :props,
            :invalid_range,
            :min,
            "#{article(type)} #{type}'s :min must be less than :max, got min #{min} and " <>
              "max #{max}; fix one of them"
          )
        ]

      is_number(props[:value]) and (props[:value] < min or props[:value] > max) ->
        [
          error(
            ctx.path,
            :props,
            :out_of_range,
            :value,
            "#{article(type)} #{type}'s :value must lie within #{min}..#{max}, got: " <>
              "#{props[:value]}; clamp it, or leave it out while the progress is unknown"
          )
        ]

      true ->
        []
    end
  end

  @doc false
  # `:missing_required_prop` for an `on_delete` without `delete_label`, and
  # `:state_without_event` for a toggle or disabled state on a chip that
  # has no button.
  @spec __chip_errors__(Widget.t(), WidgetDef.structure_context()) :: [WidgetDef.error()]
  def __chip_errors__(%Widget{props: props, events: events} = widget, ctx) do
    pressable? = pressable?(widget)
    deletable? = is_map(events) and is_map_key(events, :on_delete)

    delete =
      if deletable? and is_nil(props[:delete_label]) do
        [
          error(
            ctx.path,
            :props,
            :missing_required_prop,
            :delete_label,
            "a Chip that binds on_delete needs :delete_label, because the remove button " <>
              "needs a name; write the whole name, for example \"Remove Python\", so it can " <>
              "be translated"
          )
        ]
      else
        []
      end

    selected =
      if not pressable? and not is_nil(props[:selected]) do
        [
          state_error(
            ctx.path,
            :selected,
            "a Chip with :selected is a toggle button, so it must bind on_press; bind " <>
              "on_press or remove :selected"
          )
        ]
      else
        []
      end

    disabled =
      if props[:disabled] == true and not pressable? and not deletable? do
        [
          state_error(
            ctx.path,
            :disabled,
            "a Chip without on_press or on_delete has no button, so it cannot be disabled; " <>
              "remove :disabled"
          )
        ]
      else
        []
      end

    delete ++ selected ++ disabled
  end

  @doc false
  # The leading content and state rules of a `ListTile`: `:invalid_child`
  # unless it has at most one child, a decorative `Avatar`;
  # `:duplicate_slot` for an `Avatar` child together with `leading_icon`;
  # `:state_without_event` for `selected` or `disabled` without `on_press`.
  @spec __list_tile_errors__(Widget.t(), WidgetDef.structure_context()) :: [WidgetDef.error()]
  def __list_tile_errors__(%Widget{props: props, children: children} = widget, ctx) do
    problem =
      case children do
        [] ->
          nil

        [%Widget{type: "Avatar", props: avatar}] ->
          if Map.get(avatar, :decorative) == true,
            do: nil,
            else:
              "its Avatar must set decorative: true, because the tile's :title already " <>
                "names the person and would be read twice"

        [text] when is_binary(text) ->
          "its child is text; use :title, :subtitle or :trailing_text"

        [%Widget{type: type}] ->
          "its child is #{article(type)} #{type}; only one decorative Avatar is allowed, use " <>
            ":leading_icon, :trailing_icon or :trailing_text for the rest"

        other ->
          "it has #{length(other)} children; give it at most one, a decorative Avatar"
      end

    child =
      if problem,
        do: [
          error(
            ctx.path,
            :children,
            :invalid_child,
            nil,
            "a ListTile's content is props, but #{problem}"
          )
        ],
        else: []

    slot =
      case {children, props[:leading_icon]} do
        {[%Widget{type: "Avatar"}], icon} when is_binary(icon) ->
          [
            error(
              ctx.path,
              :props,
              :duplicate_slot,
              :leading_icon,
              "a ListTile shows one thing at its start, but it has both an Avatar child and " <>
                ":leading_icon; remove one of them"
            )
          ]

        _one ->
          []
      end

    pressable? = pressable?(widget)

    selected =
      if props[:selected] == true and not pressable? do
        [
          state_error(
            ctx.path,
            :selected,
            "a ListTile with selected: true is a toggle button, so it must bind on_press; " <>
              "bind on_press or remove :selected"
          )
        ]
      else
        []
      end

    disabled =
      if props[:disabled] == true and not pressable? do
        [
          state_error(
            ctx.path,
            :disabled,
            "a ListTile without on_press has no button, so it cannot be disabled; remove " <>
              ":disabled"
          )
        ]
      else
        []
      end

    child ++ slot ++ selected ++ disabled
  end

  defp state_error(path, prop, text), do: error(path, :props, :state_without_event, prop, text)

  defp prop(props, key, default) do
    case Map.get(props, key) do
      nil -> default
      value -> value
    end
  end

  defp present?(text) when is_binary(text), do: String.trim(text) != ""
  defp present?(_text), do: false

  defp article(<<first, _rest::binary>>) when first in ~c"AEIOU", do: "an"
  defp article(_type), do: "a"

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
