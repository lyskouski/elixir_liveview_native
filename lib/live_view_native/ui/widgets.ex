defmodule LiveViewNative.UI.Widgets do
  @moduledoc """
  The core widget definitions shipped with the framework.

  Each module is a `LiveViewNative.UI.WidgetDef` for one widget type:

    * `LiveViewNative.UI.Widgets.Column` (`"Column"`): children stacked
      vertically.
    * `LiveViewNative.UI.Widgets.Row` (`"Row"`): children side by side,
      wrapping when space runs out.
    * `LiveViewNative.UI.Widgets.Text` (`"Text"`): a run of text.
    * `LiveViewNative.UI.Widgets.Button` (`"Button"`): a push button whose
      visible text is its `label`.
    * `LiveViewNative.UI.Widgets.Container` (`"Container"`): one child in a
      box with padding, margin, size, border, radius and a background
      color token.
    * `LiveViewNative.UI.Widgets.Padding` (`"Padding"`): space around one
      child.
    * `LiveViewNative.UI.Widgets.Center` (`"Center"`): one child centered.
    * `LiveViewNative.UI.Widgets.Align` (`"Align"`): one child placed at
      one of nine points.
    * `LiveViewNative.UI.Widgets.SizedBox` (`"SizedBox"`): a box of a given
      size, empty or around one child.
    * `LiveViewNative.UI.Widgets.Spacer` (`"Spacer"`): empty space taking a
      share of the free space in a `Column` or `Row`.
    * `LiveViewNative.UI.Widgets.Expanded` (`"Expanded"`): one child filling
      a share of the free space in a `Column` or `Row`.
    * `LiveViewNative.UI.Widgets.Flexible` (`"Flexible"`): one child that may
      grow into a share of the free space in a `Column` or `Row`.
    * `LiveViewNative.UI.Widgets.Stack` (`"Stack"`): children layered in
      the same area, the first at the bottom.
    * `LiveViewNative.UI.Widgets.Positioned` (`"Positioned"`): one child
      placed by offsets from the edges of its `Stack`.
    * `LiveViewNative.UI.Widgets.Wrap` (`"Wrap"`): children in runs that
      break onto a new run when space runs out.
    * `LiveViewNative.UI.Widgets.ScrollView` (`"ScrollView"`): a bounded,
      keyboard-reachable area whose children scroll.
    * `LiveViewNative.UI.Widgets.ListView` (`"ListView"`): a list of keyed
      items, given as children or built from a LiveView stream.
    * `LiveViewNative.UI.Widgets.GridView` (`"GridView"`): keyed items in a
      fixed number of columns or in as many columns as fit.
    * `LiveViewNative.UI.Widgets.Adaptive` (`"Adaptive"`): several layouts
      of the same content, of which the one chosen for the screen's width
      class and input type is shown.
    * `LiveViewNative.UI.Widgets.AdaptiveLayout` (`"AdaptiveLayout"`): one
      layout of an `Adaptive`, with its conditions.
    * `LiveViewNative.UI.Widgets.SafeArea` (`"SafeArea"`): one child padded
      clear of the notch and system bars.
    * `LiveViewNative.UI.Widgets.RichText` (`"RichText"`): one paragraph
      built from runs of text.
    * `LiveViewNative.UI.Widgets.Span` (`"Span"`): one run of text inside a
      `RichText`, bold, italic or monospace.
    * `LiveViewNative.UI.Widgets.Image` (`"Image"`): a picture from the
      app's static files or an `http(s)` URL, with a text alternative or
      marked decorative.
    * `LiveViewNative.UI.Widgets.Icon` (`"Icon"`): one glyph of the bundled
      icon set, `LiveViewNative.UI.Icons`.
    * `LiveViewNative.UI.Widgets.ElevatedButton` (`"ElevatedButton"`): a
      filled push button raised by a shadow.
    * `LiveViewNative.UI.Widgets.TextButton` (`"TextButton"`): a
      low-emphasis push button with no fill and no visible border.
    * `LiveViewNative.UI.Widgets.OutlinedButton` (`"OutlinedButton"`): a
      push button with a visible border and no fill.
    * `LiveViewNative.UI.Widgets.IconButton` (`"IconButton"`): a push
      button that shows only a glyph and is named by its `label`.
    * `LiveViewNative.UI.Widgets.FloatingActionButton`
      (`"FloatingActionButton"`): a prominent button for a screen's main
      action, showing a glyph, and its label when extended.
    * `LiveViewNative.UI.Widgets.TextField` (`"TextField"`): a single-line
      text input with a visible label, optionally masked for passwords.
    * `LiveViewNative.UI.Widgets.Checkbox` (`"Checkbox"`): a labelled
      yes/no box.
    * `LiveViewNative.UI.Widgets.Switch` (`"Switch"`): a labelled on/off
      switch.
    * `LiveViewNative.UI.Widgets.Radio` (`"Radio"`): one labelled option of
      a group, of which one can be chosen.
    * `LiveViewNative.UI.Widgets.Slider` (`"Slider"`): a labelled control
      that picks a number in a range.
    * `LiveViewNative.UI.Widgets.Dropdown` (`"Dropdown"`): a labelled
      control that picks one item of a list.
    * `LiveViewNative.UI.Widgets.DropdownItem` (`"DropdownItem"`): one
      option of a `Dropdown`.
    * `LiveViewNative.UI.Widgets.DatePicker` (`"DatePicker"`): a labelled
      field that picks a calendar date.
    * `LiveViewNative.UI.Widgets.Form` (`"Form"`): a named group of inputs
      with one submit button, which shows changeset errors and blocks the
      submit while invalid.
    * `LiveViewNative.UI.Widgets.Theme` (`"Theme"`): overrides theme
      tokens or the brightness for its subtree.

  Pass `core/0` to `LiveViewNative.UI.WidgetDef.validate_tree/2` or to a
  renderer that accepts definitions. Later widget items (R-030 to R-034)
  extend `core/0` and the renderers' mappings. See `docs/adr/R-007.md`,
  `docs/adr/R-020.md`, `docs/adr/R-021.md`, `docs/adr/R-022.md`,
  `docs/adr/R-023.md`, `docs/adr/R-093.md`, `docs/adr/R-024.md`,
  `docs/adr/R-025.md`, `docs/adr/R-026.md`, `docs/adr/R-027.md`,
  `docs/adr/R-028.md` and `docs/adr/R-029.md`.
  """

  alias LiveViewNative.UI.Widgets.{
    Adaptive,
    AdaptiveLayout,
    Align,
    Button,
    Center,
    Checkbox,
    Column,
    Container,
    DatePicker,
    Dropdown,
    DropdownItem,
    ElevatedButton,
    Expanded,
    Flexible,
    FloatingActionButton,
    Form,
    GridView,
    Icon,
    IconButton,
    Image,
    ListView,
    OutlinedButton,
    Padding,
    Positioned,
    Radio,
    RichText,
    Row,
    SafeArea,
    ScrollView,
    SizedBox,
    Slider,
    Spacer,
    Span,
    Stack,
    Switch,
    Text,
    TextButton,
    TextField,
    Theme,
    Wrap
  }

  @doc """
  Returns the core widget definition modules, in a fixed order.

  ## Examples

      iex> LiveViewNative.UI.Widgets.core()
      [
        LiveViewNative.UI.Widgets.Column,
        LiveViewNative.UI.Widgets.Row,
        LiveViewNative.UI.Widgets.Text,
        LiveViewNative.UI.Widgets.Button,
        LiveViewNative.UI.Widgets.Container,
        LiveViewNative.UI.Widgets.Padding,
        LiveViewNative.UI.Widgets.Center,
        LiveViewNative.UI.Widgets.Align,
        LiveViewNative.UI.Widgets.SizedBox,
        LiveViewNative.UI.Widgets.Spacer,
        LiveViewNative.UI.Widgets.Expanded,
        LiveViewNative.UI.Widgets.Flexible,
        LiveViewNative.UI.Widgets.Stack,
        LiveViewNative.UI.Widgets.Positioned,
        LiveViewNative.UI.Widgets.Wrap,
        LiveViewNative.UI.Widgets.ScrollView,
        LiveViewNative.UI.Widgets.ListView,
        LiveViewNative.UI.Widgets.GridView,
        LiveViewNative.UI.Widgets.Adaptive,
        LiveViewNative.UI.Widgets.AdaptiveLayout,
        LiveViewNative.UI.Widgets.SafeArea,
        LiveViewNative.UI.Widgets.RichText,
        LiveViewNative.UI.Widgets.Span,
        LiveViewNative.UI.Widgets.Image,
        LiveViewNative.UI.Widgets.Icon,
        LiveViewNative.UI.Widgets.ElevatedButton,
        LiveViewNative.UI.Widgets.TextButton,
        LiveViewNative.UI.Widgets.OutlinedButton,
        LiveViewNative.UI.Widgets.IconButton,
        LiveViewNative.UI.Widgets.FloatingActionButton,
        LiveViewNative.UI.Widgets.TextField,
        LiveViewNative.UI.Widgets.Checkbox,
        LiveViewNative.UI.Widgets.Switch,
        LiveViewNative.UI.Widgets.Radio,
        LiveViewNative.UI.Widgets.Slider,
        LiveViewNative.UI.Widgets.Dropdown,
        LiveViewNative.UI.Widgets.DropdownItem,
        LiveViewNative.UI.Widgets.DatePicker,
        LiveViewNative.UI.Widgets.Form,
        LiveViewNative.UI.Widgets.Theme
      ]

  """
  @spec core() :: [module()]
  def core,
    do: [
      Column,
      Row,
      Text,
      Button,
      Container,
      Padding,
      Center,
      Align,
      SizedBox,
      Spacer,
      Expanded,
      Flexible,
      Stack,
      Positioned,
      Wrap,
      ScrollView,
      ListView,
      GridView,
      Adaptive,
      AdaptiveLayout,
      SafeArea,
      RichText,
      Span,
      Image,
      Icon,
      ElevatedButton,
      TextButton,
      OutlinedButton,
      IconButton,
      FloatingActionButton,
      TextField,
      Checkbox,
      Switch,
      Radio,
      Slider,
      Dropdown,
      DropdownItem,
      DatePicker,
      Form,
      Theme
    ]
end
