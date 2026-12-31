defmodule LiveViewNative.UI.Widgets do
  @moduledoc """
  The core widget definitions shipped with the framework.

  `docs/accessibility.md` lists, for every core widget, its role, name
  source, value, states, keyboard operation and hotkey support, and which
  WCAG 2.1 AA criteria the framework meets (`docs/adr/R-035.md`).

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
    * `LiveViewNative.UI.Widgets.Scaffold` (`"Scaffold"`): the shell of a
      page, with slots for an app bar, a drawer, the body, a bottom
      navigation bar and a floating action button.
    * `LiveViewNative.UI.Widgets.AppBar` (`"AppBar"`): the top bar with the
      page title as its heading and the page's actions.
    * `LiveViewNative.UI.Widgets.TabBar` (`"TabBar"`): a row of tabs over
      a panel, one tab selected.
    * `LiveViewNative.UI.Widgets.Tab` (`"Tab"`): one tab of a `TabBar`.
    * `LiveViewNative.UI.Widgets.BottomNavigationBar`
      (`"BottomNavigationBar"`): 2 to 5 top destinations at the bottom of a
      page.
    * `LiveViewNative.UI.Widgets.Drawer` (`"Drawer"`): a side panel of
      destinations, opened by a menu button.
    * `LiveViewNative.UI.Widgets.NavigationItem` (`"NavigationItem"`): one
      destination of a `BottomNavigationBar` or a `Drawer`.
    * `LiveViewNative.UI.Widgets.Dialog` (`"Dialog"`): a modal dialog with
      a title, content and the buttons that answer it, opened and closed by
      the server.
    * `LiveViewNative.UI.Widgets.DialogAction` (`"DialogAction"`): one
      answer button of a `Dialog`.
    * `LiveViewNative.UI.Widgets.BottomSheet` (`"BottomSheet"`): a modal
      panel at the bottom edge with extra choices and a close button.
    * `LiveViewNative.UI.Widgets.Snackbar` (`"Snackbar"`): a short status
      message that is announced without taking focus, with an optional
      action.
    * `LiveViewNative.UI.Widgets.Tooltip` (`"Tooltip"`): a short
      description of one control, shown on hover, focus or long press.
    * `LiveViewNative.UI.Widgets.Card` (`"Card"`): a bordered surface that
      groups related content, a named group when it has a label.
    * `LiveViewNative.UI.Widgets.ListTile` (`"ListTile"`): one row of a
      list with a title, an optional second line and leading and trailing
      content, a button when it binds `on_press`.
    * `LiveViewNative.UI.Widgets.Divider` (`"Divider"`): a thin line
      between sections.
    * `LiveViewNative.UI.Widgets.Chip` (`"Chip"`): a compact label for a
      tag, a filter or an input, which can be pressed, toggled or removed.
    * `LiveViewNative.UI.Widgets.Badge` (`"Badge"`): a small count or dot
      attached to one widget.
    * `LiveViewNative.UI.Widgets.Avatar` (`"Avatar"`): a round picture or
      initials that identify a person or thing.
    * `LiveViewNative.UI.Widgets.LinearProgress` (`"LinearProgress"`): a
      horizontal progress bar.
    * `LiveViewNative.UI.Widgets.CircularProgress` (`"CircularProgress"`):
      a round progress indicator.
    * `LiveViewNative.UI.Widgets.AnimatedContainer` (`"AnimatedContainer"`):
      a `Container` that animates to its new size and color.
    * `LiveViewNative.UI.Widgets.AnimatedOpacity` (`"AnimatedOpacity"`): one
      child that fades in or out.
    * `LiveViewNative.UI.Widgets.AnimatedSwitcher` (`"AnimatedSwitcher"`):
      one child that fades in when it is replaced by one with another `id`.
    * `LiveViewNative.UI.Widgets.GestureDetector` (`"GestureDetector"`): one
      child that reacts to tap, double tap, long press and swipes, with a
      visible button for every gesture other than tap.

  Pass `core/0` to `LiveViewNative.UI.WidgetDef.validate_tree/2` or to a
  renderer that accepts definitions. The widget items R-031 to R-034
  extended `core/0` and the renderers' mappings: R-031 added the overlays,
  R-032 the display widgets, R-033 the implicit animations and R-034 the
  `GestureDetector` above, so all widget items through R-034 are in place.
  See
  `docs/adr/R-007.md`, `docs/adr/R-020.md`, `docs/adr/R-021.md`,
  `docs/adr/R-022.md`, `docs/adr/R-023.md`, `docs/adr/R-093.md`,
  `docs/adr/R-024.md`, `docs/adr/R-025.md`, `docs/adr/R-026.md`,
  `docs/adr/R-027.md`, `docs/adr/R-028.md`, `docs/adr/R-029.md`,
  `docs/adr/R-030.md`, `docs/adr/R-031.md`, `docs/adr/R-032.md`,
  `docs/adr/R-033.md` and `docs/adr/R-034.md`.
  """

  alias LiveViewNative.UI.Widgets.{
    Adaptive,
    AdaptiveLayout,
    Align,
    AnimatedContainer,
    AnimatedOpacity,
    AnimatedSwitcher,
    AppBar,
    Avatar,
    Badge,
    BottomNavigationBar,
    BottomSheet,
    Button,
    Card,
    Center,
    Checkbox,
    Chip,
    CircularProgress,
    Column,
    Container,
    DatePicker,
    Dialog,
    DialogAction,
    Divider,
    Drawer,
    Dropdown,
    DropdownItem,
    ElevatedButton,
    Expanded,
    Flexible,
    FloatingActionButton,
    Form,
    GestureDetector,
    GridView,
    Icon,
    IconButton,
    Image,
    LinearProgress,
    ListTile,
    ListView,
    NavigationItem,
    OutlinedButton,
    Padding,
    Positioned,
    Radio,
    RichText,
    Row,
    SafeArea,
    Scaffold,
    ScrollView,
    SizedBox,
    Slider,
    Snackbar,
    Spacer,
    Span,
    Stack,
    Switch,
    Tab,
    TabBar,
    Text,
    TextButton,
    TextField,
    Theme,
    Tooltip,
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
        LiveViewNative.UI.Widgets.Theme,
        LiveViewNative.UI.Widgets.Scaffold,
        LiveViewNative.UI.Widgets.AppBar,
        LiveViewNative.UI.Widgets.TabBar,
        LiveViewNative.UI.Widgets.Tab,
        LiveViewNative.UI.Widgets.BottomNavigationBar,
        LiveViewNative.UI.Widgets.Drawer,
        LiveViewNative.UI.Widgets.NavigationItem,
        LiveViewNative.UI.Widgets.Dialog,
        LiveViewNative.UI.Widgets.DialogAction,
        LiveViewNative.UI.Widgets.BottomSheet,
        LiveViewNative.UI.Widgets.Snackbar,
        LiveViewNative.UI.Widgets.Tooltip,
        LiveViewNative.UI.Widgets.Card,
        LiveViewNative.UI.Widgets.ListTile,
        LiveViewNative.UI.Widgets.Divider,
        LiveViewNative.UI.Widgets.Chip,
        LiveViewNative.UI.Widgets.Badge,
        LiveViewNative.UI.Widgets.Avatar,
        LiveViewNative.UI.Widgets.LinearProgress,
        LiveViewNative.UI.Widgets.CircularProgress,
        LiveViewNative.UI.Widgets.AnimatedContainer,
        LiveViewNative.UI.Widgets.AnimatedOpacity,
        LiveViewNative.UI.Widgets.AnimatedSwitcher,
        LiveViewNative.UI.Widgets.GestureDetector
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
      Theme,
      Scaffold,
      AppBar,
      TabBar,
      Tab,
      BottomNavigationBar,
      Drawer,
      NavigationItem,
      Dialog,
      DialogAction,
      BottomSheet,
      Snackbar,
      Tooltip,
      Card,
      ListTile,
      Divider,
      Chip,
      Badge,
      Avatar,
      LinearProgress,
      CircularProgress,
      AnimatedContainer,
      AnimatedOpacity,
      AnimatedSwitcher,
      GestureDetector
    ]
end
