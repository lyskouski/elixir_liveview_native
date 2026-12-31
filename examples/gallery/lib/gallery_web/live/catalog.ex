# This directory is also compiled into the test build of `live_view_native`
# (root `mix.exs`, `elixirc_paths(:test)`, see docs/adr/R-011.md and
# docs/adr/R-037.md). Its files may depend only on Phoenix,
# `:live_view_native` and each other, never on another `Gallery` or
# `GalleryWeb` module outside this directory.
defmodule GalleryWeb.Catalog do
  @moduledoc """
  The single list of gallery entries: one per core widget, in display
  order, grouped as in the "Components" table of the library README.

  Each entry has:

    * `:module` - the widget module, from `LiveViewNative.UI.Widgets.core/0`;
    * `:name` - the screen name, the snake_case widget type, which is also
      the last URL segment (`/gallery/text_field`);
    * `:title` - the widget type, such as `"TextField"`. It is the screen
      title, the page title and the name of the index tile;
    * `:group` - one of `groups/0`;
    * `:description` - one line, shown as the tile's second line.

  The index screen, the screen list of `GalleryWeb.GalleryLive` and the
  tests all read this list. A test checks that it has exactly one entry per
  module of `LiveViewNative.UI.Widgets.core/0`.
  """

  alias LiveViewNative.UI.Widgets

  @typedoc "The name of a group of widgets, such as `\"Layout\"`."
  @type group :: String.t()

  @typedoc "One gallery entry. See the module documentation."
  @type entry :: %{
          module: module(),
          name: atom(),
          title: String.t(),
          group: group(),
          description: String.t()
        }

  # The groups of the README "Components" table, in its order. `Theme` is in
  # no group of that table, so it gets its own last group (docs/adr/R-037.md).
  @groups [
    "Layout",
    "Lists and grids",
    "Phone, tablet and desktop sizes",
    "Text and media",
    "Buttons",
    "Inputs",
    "Forms",
    "App structure",
    "Overlays",
    "Display",
    "Animations",
    "Gestures",
    "Theme"
  ]

  @entries [
    # Layout
    {Widgets.Column, :column, "Column", "Layout", "Places children one below the other."},
    {Widgets.Row, :row, "Row", "Layout", "Places children side by side."},
    {Widgets.Container, :container, "Container", "Layout",
     "A box with padding, a border and a background."},
    {Widgets.Padding, :padding, "Padding", "Layout", "Adds space around one child."},
    {Widgets.Center, :center, "Center", "Layout", "Centers its child in the space it has."},
    {Widgets.Align, :align, "Align", "Layout", "Places its child at a corner or an edge."},
    {Widgets.SizedBox, :sized_box, "SizedBox", "Layout", "A box of a fixed width or height."},
    {Widgets.Spacer, :spacer, "Spacer", "Layout", "Fills the free space in a row or a column."},
    {Widgets.Expanded, :expanded, "Expanded", "Layout",
     "Makes a child fill the rest of a row or a column."},
    {Widgets.Flexible, :flexible, "Flexible", "Layout",
     "Shares the space of a row or a column by flex factors."},
    {Widgets.Stack, :stack, "Stack", "Layout", "Layers children in the same area."},
    {Widgets.Positioned, :positioned, "Positioned", "Layout",
     "Places a child of a stack by offsets from its edges."},
    {Widgets.Wrap, :wrap, "Wrap", "Layout",
     "Flows children onto new lines when they run out of room."},
    # Lists and grids
    {Widgets.ScrollView, :scroll_view, "ScrollView", "Lists and grids",
     "A region that scrolls when its content is too long."},
    {Widgets.ListView, :list_view, "ListView", "Lists and grids",
     "A list of items that can be selected."},
    {Widgets.GridView, :grid_view, "GridView", "Lists and grids", "Places items in a grid."},
    # Phone, tablet and desktop sizes
    {Widgets.Adaptive, :adaptive, "Adaptive", "Phone, tablet and desktop sizes",
     "Shows one of several layouts, chosen by the screen size."},
    {Widgets.AdaptiveLayout, :adaptive_layout, "AdaptiveLayout",
     "Phone, tablet and desktop sizes", "One layout of an Adaptive, with its conditions."},
    {Widgets.SafeArea, :safe_area, "SafeArea", "Phone, tablet and desktop sizes",
     "Keeps content clear of notches and rounded corners."},
    # Text and media
    {Widgets.Text, :text, "Text", "Text and media", "Shows a line or a paragraph of text."},
    {Widgets.RichText, :rich_text, "RichText", "Text and media",
     "One paragraph with differently styled runs."},
    {Widgets.Span, :span, "Span", "Text and media", "One styled run of text in a RichText."},
    {Widgets.Image, :image, "Image", "Text and media",
     "Shows a picture with a text alternative."},
    {Widgets.Icon, :icon, "Icon", "Text and media", "Shows a glyph from the bundled icon set."},
    # Buttons
    {Widgets.Button, :button, "Button", "Buttons", "A button with a text label and a hotkey."},
    {Widgets.ElevatedButton, :elevated_button, "ElevatedButton", "Buttons",
     "A raised button for a main action."},
    {Widgets.TextButton, :text_button, "TextButton", "Buttons",
     "A button without a border, for a minor action."},
    {Widgets.OutlinedButton, :outlined_button, "OutlinedButton", "Buttons",
     "A button with an outline, for a second action."},
    {Widgets.IconButton, :icon_button, "IconButton", "Buttons",
     "A button that shows only an icon."},
    {Widgets.FloatingActionButton, :floating_action_button, "FloatingActionButton", "Buttons",
     "The main action of a page, floating above it."},
    # Inputs
    {Widgets.TextField, :text_field, "TextField", "Inputs", "A labelled field to type text in."},
    {Widgets.Checkbox, :checkbox, "Checkbox", "Inputs", "Turns one option on or off."},
    {Widgets.Switch, :switch, "Switch", "Inputs", "Turns a setting on or off at once."},
    {Widgets.Radio, :radio, "Radio", "Inputs", "Picks one option of a group."},
    {Widgets.Slider, :slider, "Slider", "Inputs", "Picks a number in a range."},
    {Widgets.Dropdown, :dropdown, "Dropdown", "Inputs", "Picks one option from a list."},
    {Widgets.DropdownItem, :dropdown_item, "DropdownItem", "Inputs", "One option of a Dropdown."},
    {Widgets.DatePicker, :date_picker, "DatePicker", "Inputs", "Picks a date."},
    # Forms
    {Widgets.Form, :form, "Form", "Forms",
     "Groups inputs, shows their errors and blocks an invalid submit."},
    # App structure
    {Widgets.Scaffold, :scaffold, "Scaffold", "App structure",
     "The shell of a page: bar, body and navigation."},
    {Widgets.AppBar, :app_bar, "AppBar", "App structure",
     "The top bar with the page heading and actions."},
    {Widgets.TabBar, :tab_bar, "TabBar", "App structure", "Switches between sections with tabs."},
    {Widgets.Tab, :tab, "Tab", "App structure", "One tab of a TabBar."},
    {Widgets.BottomNavigationBar, :bottom_navigation_bar, "BottomNavigationBar", "App structure",
     "Moves between the main sections from the bottom."},
    {Widgets.Drawer, :drawer, "Drawer", "App structure", "A side menu opened from the bar."},
    {Widgets.NavigationItem, :navigation_item, "NavigationItem", "App structure",
     "One item of a bottom bar or a drawer."},
    # Overlays
    {Widgets.Dialog, :dialog, "Dialog", "Overlays", "Asks a question in a modal window."},
    {Widgets.DialogAction, :dialog_action, "DialogAction", "Overlays",
     "One answer button of a Dialog."},
    {Widgets.BottomSheet, :bottom_sheet, "BottomSheet", "Overlays",
     "A panel that slides up with more options."},
    {Widgets.Snackbar, :snackbar, "Snackbar", "Overlays",
     "A short message that does not move focus."},
    {Widgets.Tooltip, :tooltip, "Tooltip", "Overlays", "Describes a control on hover or focus."},
    # Display
    {Widgets.Card, :card, "Card", "Display", "A bordered surface for related content."},
    {Widgets.ListTile, :list_tile, "ListTile", "Display",
     "One row of a list with a title and a second line."},
    {Widgets.Divider, :divider, "Divider", "Display", "A line between two groups of content."},
    {Widgets.Chip, :chip, "Chip", "Display", "A compact tag that can be toggled or removed."},
    {Widgets.Badge, :badge, "Badge", "Display", "A count attached to a control."},
    {Widgets.Avatar, :avatar, "Avatar", "Display", "A round picture or initials of a person."},
    {Widgets.LinearProgress, :linear_progress, "LinearProgress", "Display",
     "Shows progress as a bar."},
    {Widgets.CircularProgress, :circular_progress, "CircularProgress", "Display",
     "Shows progress as a ring."},
    # Animations
    {Widgets.AnimatedContainer, :animated_container, "AnimatedContainer", "Animations",
     "A container that animates changes of its size."},
    {Widgets.AnimatedOpacity, :animated_opacity, "AnimatedOpacity", "Animations",
     "Fades its child in or out."},
    {Widgets.AnimatedSwitcher, :animated_switcher, "AnimatedSwitcher", "Animations",
     "Fades in a new child when it is replaced."},
    # Gestures
    {Widgets.GestureDetector, :gesture_detector, "GestureDetector", "Gestures",
     "Reacts to taps, double taps, long presses and swipes."},
    # Theme
    {Widgets.Theme, :theme, "Theme", "Theme",
     "Changes colors or brightness for one part of a page."}
  ]

  @entry_maps Enum.map(@entries, fn {module, name, title, group, description} ->
                %{
                  module: module,
                  name: name,
                  title: title,
                  group: group,
                  description: description
                }
              end)

  @doc """
  Returns every entry, in display order: group by group, in the order of
  `groups/0`.

      iex> GalleryWeb.Catalog.entries() |> hd() |> Map.take([:name, :title, :group])
      %{name: :column, title: "Column", group: "Layout"}

  """
  @spec entries() :: [entry()]
  def entries, do: @entry_maps

  @doc """
  Returns the group names, in display order.

      iex> GalleryWeb.Catalog.groups() |> Enum.take(2)
      ["Layout", "Lists and grids"]

  """
  @spec groups() :: [group()]
  def groups, do: @groups

  @doc """
  Returns the entry whose screen name is `name`, or `:error`. `name` may be
  the atom or its text, so a widget id from the client never creates an
  atom.

      iex> {:ok, entry} = GalleryWeb.Catalog.fetch(:slider)
      iex> entry.title
      "Slider"
      iex> {:ok, entry} = GalleryWeb.Catalog.fetch("text_field")
      iex> entry.title
      "TextField"
      iex> GalleryWeb.Catalog.fetch("no_such_widget")
      :error

  """
  @spec fetch(atom() | String.t()) :: {:ok, entry()} | :error
  def fetch(name) when is_atom(name) do
    case Enum.find(@entry_maps, &(&1.name == name)) do
      nil -> :error
      entry -> {:ok, entry}
    end
  end

  def fetch(name) when is_binary(name) do
    case Enum.find(@entry_maps, &(Atom.to_string(&1.name) == name)) do
      nil -> :error
      entry -> {:ok, entry}
    end
  end

  def fetch(_name), do: :error

  @doc """
  Returns the widget id of the index tile that opens `entry`, such as
  `"open-slider"`.

      iex> GalleryWeb.Catalog.tile_id(%{name: :slider})
      "open-slider"

  """
  @spec tile_id(%{name: atom()}) :: String.t()
  def tile_id(%{name: name}), do: "open-#{name}"
end
