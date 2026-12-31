defmodule LiveViewNative.UI.Theme do
  @moduledoc """
  Platform-neutral design tokens for an app: colors with a light and a dark
  variant, typography and a spacing scale. It plays the part of Flutter's
  `ThemeData`.

  A theme is plain data. `LiveViewNative.UI.HTMLRenderer` turns it into
  CSS custom properties (see `LiveViewNative.UI.HTMLRenderer.theme_attrs/1`),
  and later native renderers read the same struct, so a theme is written
  once for every platform. An app sets its theme with the socket assign
  `:lvn_theme` (see `LiveViewNative.UI.App`), and a subtree overrides some
  tokens with the `"Theme"` widget (`LiveViewNative.UI.Widgets.Theme`).

      iex> alias LiveViewNative.UI.Theme
      iex> {:ok, theme} = Theme.new(brightness: :dark, spacing: %{m: 20})
      iex> theme.spacing
      %{xs: 4, s: 8, m: 20, l: 24, xl: 32}
      iex> Theme.effective_colors(theme, :dark).background
      "#131314"

  ## Tokens

    * `colors` - `%{light: colors, dark: colors}`. Each `colors` map holds
      exactly `text`, `background`, `primary`, `on_primary`, `border`,
      `focus`, `surface` and `error`, each a `#rrggbb` string (stored in
      lower case).
    * `typography` - `font_family` and `monospace_family` (`nil` or a
      string of letters, digits, spaces and `, _ -`, at most 200
      characters, where `'` may only come in pairs around a name such as
      `'Open Sans'`; `nil` for `font_family` means the page font at the app
      root, and inside a `"Theme"` widget it keeps the font in effect
      around the widget, because CSS cannot name the page font), and for each
      `Text` style (`display`, `headline`, `title`, `body`, `label`,
      `caption`) a `size` (an integer of 1 or more, in CSS pixels at the
      default text size) and a `line_height` (a number above 0, no unit).
    * `spacing` - `xs`, `s`, `m`, `l` and `xl`, integers of 0 or more in
      CSS pixels. The defaults are 4, 8, 16, 24 and 32.
    * `brightness` - `:system` (the default: follow the device setting),
      `:light` or `:dark`.

  ## Contrast

  Every theme `new/1` and `merge/2` return meets WCAG 2.1 AA in both
  variants. These pairs are checked, light first, in this order:

    * at least 4.5:1 (1.4.3): `text` on `background`, `text` on `surface`,
      `on_primary` on `primary`, `primary` on `background` (outlined and
      text button labels), `primary` on `surface` (text buttons inside
      surface containers such as `AppBar`, `Drawer`, `Snackbar` and
      `Card`), `error` on `background`, `error` on `surface`;
    * at least 3:1 (1.4.11, 2.4.7): `border` on `background`, `border` on
      `surface` (outlined controls inside surface containers), `focus` on
      `background`, `focus` on `surface`, `on_primary` as the focus ring
      on `primary`, and `primary` on `surface` as non-text (progress fills
      on their track and the current navigation pill).

  `contrast_pairs/0` returns this list. A pair is reported once, for the
  first minimum it fails. Both variants are always checked, also when
  `brightness` forces one, because a later change of brightness is not
  checked again.

  ## Errors

  `new/1`, `merge/2`, `validate/1` and `apply_widget/3` never raise. Each
  error is a map with `field` (the path in the struct, such as
  `[:colors, :dark, :text]`), `reason` and `message`. A message names the
  field and the rule and never contains the rejected value. Reasons:

    * `:unknown_token` - a key that is not a token at that level. String
      keys are never turned into atoms. `brightness` is unknown inside a
      `"Theme"` widget's `overrides`.
    * `:invalid_color` - not `#` followed by exactly six hex digits.
    * `:out_of_range` - a size that is not an integer of 1 or more, a line
      height that is not a number above 0, a spacing value that is not an
      integer of 0 or more, or a brightness that is not one of the three
      values.
    * `:invalid_font` - a font family that is not `nil` or a string of 1 to
      200 allowed characters. This keeps `;`, `:`, double quotes,
      unpaired apostrophes, backslashes, braces and parentheses out of CSS.
    * `:invalid_shape` - overrides or a group that is neither a map nor a
      keyword list, or a struct missing a token.
    * `:insufficient_contrast` - also carries `variant` (`:light` or
      `:dark`), `pair` (`{foreground, background}`) and `ratio`, the actual
      ratio truncated to 2 decimals (so a failing 4.499 shows as 4.49,
      never 4.5). It is checked only when there is no other error.

  See `docs/adr/R-029.md`.
  """

  alias LiveViewNative.UI.Widget

  @color_tokens [:text, :background, :primary, :on_primary, :border, :focus, :surface, :error]
  @variants [:light, :dark]
  @text_styles [:display, :headline, :title, :body, :label, :caption]
  @font_keys [:font_family, :monospace_family]
  @style_keys [:size, :line_height]
  @spacing_tokens [:xs, :s, :m, :l, :xl]
  @brightness_values [:system, :light, :dark]

  # `{foreground, background, minimum, kind}` in the documented order. R-035
  # added `{:primary, :surface}` and `{:border, :surface}`: the stylesheet
  # puts primary text, progress fills and the navigation pill, and the
  # borders of outlined controls, on `surface` containers.
  @pairs [
    {:text, :background, 4.5, :text},
    {:text, :surface, 4.5, :text},
    {:on_primary, :primary, 4.5, :text},
    {:primary, :background, 4.5, :text},
    {:primary, :surface, 4.5, :text},
    {:error, :background, 4.5, :text},
    {:error, :surface, 4.5, :text},
    {:border, :background, 3.0, :non_text},
    {:border, :surface, 3.0, :non_text},
    {:focus, :background, 3.0, :non_text},
    {:focus, :surface, 3.0, :non_text},
    {:on_primary, :primary, 3.0, :non_text},
    {:primary, :surface, 3.0, :non_text}
  ]

  @default_light %{
    text: "#1f1f1f",
    background: "#ffffff",
    primary: "#0b57d0",
    on_primary: "#ffffff",
    border: "#767676",
    focus: "#0b57d0",
    surface: "#f3f3f3",
    error: "#b3261e"
  }

  @default_dark %{
    text: "#e3e3e3",
    background: "#131314",
    primary: "#a8c7fa",
    on_primary: "#062e6f",
    border: "#8e918f",
    focus: "#a8c7fa",
    surface: "#1f1f1f",
    error: "#f2b8b5"
  }

  @default_typography %{
    font_family: nil,
    monospace_family: "ui-monospace, monospace",
    display: %{size: 36, line_height: 1.2},
    headline: %{size: 28, line_height: 1.25},
    title: %{size: 22, line_height: 1.3},
    body: %{size: 16, line_height: 1.5},
    label: %{size: 14, line_height: 1.4},
    caption: %{size: 12, line_height: 1.4}
  }

  @default_spacing %{xs: 4, s: 8, m: 16, l: 24, xl: 32}

  defstruct colors: %{light: @default_light, dark: @default_dark},
            typography: @default_typography,
            spacing: @default_spacing,
            brightness: :system

  @typedoc "A color token name."
  @type color_token ::
          :text | :background | :primary | :on_primary | :border | :focus | :surface | :error

  @typedoc "A color variant."
  @type variant :: :light | :dark

  @typedoc "The eight colors of one variant, each a `#rrggbb` string."
  @type colors :: %{required(color_token()) => String.t()}

  @typedoc "The size and line height of one `Text` style."
  @type text_style :: %{size: pos_integer(), line_height: number()}

  @typedoc "A theme. See the module documentation for each token."
  @type t :: %__MODULE__{
          colors: %{light: colors(), dark: colors()},
          typography: %{
            font_family: String.t() | nil,
            monospace_family: String.t() | nil,
            display: text_style(),
            headline: text_style(),
            title: text_style(),
            body: text_style(),
            label: text_style(),
            caption: text_style()
          },
          spacing: %{
            xs: non_neg_integer(),
            s: non_neg_integer(),
            m: non_neg_integer(),
            l: non_neg_integer(),
            xl: non_neg_integer()
          },
          brightness: :system | :light | :dark
        }

  @typedoc "One error of `new/1`, `merge/2`, `validate/1` or `apply_widget/3`."
  @type error :: %{
          required(:field) => [atom()],
          required(:reason) =>
            :unknown_token
            | :invalid_color
            | :out_of_range
            | :invalid_font
            | :invalid_shape
            | :insufficient_contrast,
          required(:message) => String.t(),
          optional(:variant) => variant(),
          optional(:pair) => {color_token(), color_token()},
          optional(:ratio) => float()
        }

  @doc """
  Returns the default theme.

  Its light colors are the `--lvn-color-*` values on `:root` in the
  stylesheet, its dark colors meet every contrast pair, its type scale is
  the stylesheet's, and its spacing scale is 4, 8, 16, 24 and 32.

      iex> LiveViewNative.UI.Theme.default().brightness
      :system
  """
  @spec default() :: t()
  def default, do: %__MODULE__{}

  @doc """
  Builds a theme from partial overrides deep-merged over `default/0`.

  `overrides` is a keyword list or a map, and so may be each nested group.
  Returns `{:ok, theme}` or `{:error, errors}`; see "Errors" in the module
  documentation. Never raises.

      iex> {:error, [error | _]} = LiveViewNative.UI.Theme.new(colors: %{dark: %{text: "#777777"}})
      iex> {error.reason, error.variant, error.pair}
      {:insufficient_contrast, :dark, {:text, :background}}
  """
  @spec new(keyword() | map()) :: {:ok, t()} | {:error, [error(), ...]}
  def new(overrides), do: merge(default(), overrides)

  @doc """
  Applies partial overrides to `theme`, with the same rules as `new/1`.
  Every token that `overrides` does not name is kept.

      iex> alias LiveViewNative.UI.Theme
      iex> {:ok, theme} = Theme.merge(Theme.default(), typography: [body: [size: 18]])
      iex> theme.typography.body
      %{size: 18, line_height: 1.5}
  """
  @spec merge(t(), keyword() | map()) :: {:ok, t()} | {:error, [error(), ...]}
  def merge(%__MODULE__{} = theme, overrides) do
    with :ok <- check_base(theme) do
      do_merge(theme, overrides, [:colors, :typography, :spacing, :brightness])
    end
  end

  def merge(_theme, _overrides) do
    {:error, [shape_error([], "the theme must be a LiveViewNative.UI.Theme struct")]}
  end

  @doc """
  Returns the colors of `theme` for `variant` (`:light` or `:dark`).

      iex> alias LiveViewNative.UI.Theme
      iex> Theme.effective_colors(Theme.default(), :light).primary
      "#0b57d0"
  """
  @spec effective_colors(t(), variant()) :: colors()
  def effective_colors(%__MODULE__{colors: colors}, variant) when variant in @variants,
    do: Map.fetch!(colors, variant)

  @doc """
  Checks a whole theme struct, for example one built by hand without
  `new/1`. Returns `:ok` or `{:error, errors}` with the errors of `new/1`;
  a value that is not a `%Theme{}`, or a struct missing a token, gives
  `:invalid_shape`. Never raises.

      iex> LiveViewNative.UI.Theme.validate(LiveViewNative.UI.Theme.default())
      :ok
  """
  @spec validate(term()) :: :ok | {:error, [error(), ...]}
  def validate(%__MODULE__{} = theme) do
    case merge(default(), Map.from_struct(theme)) do
      {:ok, ^theme} ->
        :ok

      {:ok, _filled} ->
        {:error,
         [shape_error([], "the theme struct must hold every token; build it with Theme.new/1")]}

      {:error, _errors} = error ->
        error
    end
  end

  def validate(_other) do
    {:error, [shape_error([], "the theme must be a LiveViewNative.UI.Theme struct")]}
  end

  @doc """
  Returns the theme in effect inside a `"Theme"` widget whose parent is in
  `theme`: `overrides` merged over `theme`, with `brightness` set to the
  effective value (`:inherit` keeps `theme.brightness`).

  Returns `{:ok, theme}`, `{:error, {:invalid_theme_override, errors}}`
  when `overrides` is malformed (`brightness` is an unknown token here), or
  `{:error, {:insufficient_contrast, errors}}` when the merged theme fails
  a contrast pair, including when the failing token comes from `theme`.
  Never raises.
  """
  @spec apply_widget(t(), term(), :inherit | :light | :dark) ::
          {:ok, t()}
          | {:error, {:invalid_theme_override | :insufficient_contrast, [error(), ...]}}
  def apply_widget(%__MODULE__{} = theme, overrides, brightness) do
    result =
      with :ok <- check_base(theme) do
        do_merge(theme, overrides, [:colors, :typography, :spacing])
      end

    case result do
      {:ok, merged} ->
        {:ok, %{merged | brightness: widget_brightness(theme.brightness, brightness)}}

      {:error, [%{reason: :insufficient_contrast} | _] = errors} ->
        {:error, {:insufficient_contrast, errors}}

      {:error, errors} ->
        {:error, {:invalid_theme_override, errors}}
    end
  end

  defp widget_brightness(_inherited, brightness) when brightness in [:light, :dark],
    do: brightness

  defp widget_brightness(inherited, _inherit), do: inherited

  @doc """
  Returns the theme in effect at the node at `path` in `tree` (child
  indexes from the root, as in render errors), starting from `theme` at
  the root and applying every `"Theme"` widget on the way, the node itself
  included. Its `brightness` is the effective one.

  Returns `:error` for a path that names no node or when a `"Theme"`
  widget on the way has an invalid override.
  """
  @spec at(Widget.t(), t(), [non_neg_integer()]) :: {:ok, t()} | :error
  def at(tree, %__MODULE__{} = theme, path) when is_list(path) do
    with {:ok, theme} <- node_theme(tree, theme) do
      case path do
        [] ->
          {:ok, theme}

        [index | rest] when is_integer(index) and index >= 0 ->
          case tree do
            %Widget{children: children} when index < length(children) ->
              at(Enum.at(children, index), theme, rest)

            _other ->
              :error
          end

        _invalid ->
          :error
      end
    end
  end

  def at(_tree, _theme, _path), do: :error

  defp node_theme(%Widget{type: "Theme", props: props}, theme) do
    case apply_widget(theme, Map.get(props, :overrides, %{}), Map.get(props, :brightness)) do
      {:ok, applied} -> {:ok, applied}
      {:error, _errors} -> :error
    end
  end

  defp node_theme(_node, theme), do: {:ok, theme}

  @doc """
  Returns the errors of every `"Theme"` widget in `tree`, in pre-order,
  with `theme` in effect at the root. Per widget: `:too_many_children`
  (`field: :children`), then `:invalid_theme_override` (`field: :props`,
  `prop: :overrides`, `errors`), or one `:insufficient_contrast` per
  failing pair (`field: :props`, `prop: :overrides`, `variant`, `pair`,
  `ratio`). Each error has a `path` and a `message`. Used by both
  renderers so they report the same errors.
  """
  @spec tree_errors(Widget.t(), t()) :: [map()]
  def tree_errors(tree, %__MODULE__{} = theme) do
    tree |> walk_errors([], theme, []) |> Enum.reverse()
  end

  defp walk_errors(%Widget{children: children} = widget, path, theme, acc) do
    {errors, child_theme} = __widget_errors__(widget, path, theme)
    acc = Enum.reverse(errors, acc)

    children
    |> Enum.with_index()
    |> Enum.reduce(acc, fn {child, i}, acc ->
      walk_errors(child, path ++ [i], child_theme, acc)
    end)
  end

  defp walk_errors(_text, _path, _theme, acc), do: acc

  @doc false
  # The errors of one node, in order, and the theme its children inherit.
  # A node that is not a `"Theme"` widget has no errors and passes `theme`
  # on. A `"Theme"` widget whose override fails passes `theme` on, so one
  # bad override gives one error.
  @spec __widget_errors__(Widget.t() | String.t(), Widget.path(), t()) :: {[map()], t()}
  def __widget_errors__(%Widget{type: "Theme", props: props, children: children}, path, theme) do
    count =
      case children do
        [_, _ | _] ->
          [
            %{
              path: path,
              field: :children,
              reason: :too_many_children,
              message:
                "a Theme holds at most one child, got: #{length(children)}; wrap the " <>
                  "children in a Column or a Row"
            }
          ]

        _one_or_none ->
          []
      end

    overrides = Map.get(props, :overrides, %{})

    case apply_widget(theme, overrides, Map.get(props, :brightness, :inherit)) do
      {:ok, applied} ->
        {count, applied}

      {:error, {:invalid_theme_override, errors}} ->
        error = %{
          path: path,
          field: :props,
          reason: :invalid_theme_override,
          prop: :overrides,
          errors: errors,
          message:
            "the :overrides of this Theme are not valid theme tokens: " <>
              Enum.map_join(errors, "; ", & &1.message)
        }

        {count ++ [error], theme}

      {:error, {:insufficient_contrast, errors}} ->
        contrast =
          for error <- errors do
            %{
              path: path,
              field: :props,
              reason: :insufficient_contrast,
              prop: :overrides,
              variant: error.variant,
              pair: error.pair,
              ratio: error.ratio,
              message:
                "with the :overrides of this Theme and the theme it inherits, " <> error.message
            }
          end

        {count ++ contrast, theme}
    end
  end

  def __widget_errors__(_node, _path, theme), do: {[], theme}

  @doc false
  # Whether `overrides` (a map or keyword list, nested the same way) names
  # the token at `path`. Used by renderers to write only the overridden
  # tokens of a `"Theme"` widget. Never raises.
  @spec __overridden__?(term(), [atom()]) :: boolean()
  def __overridden__?(_overrides, []), do: true

  def __overridden__?(overrides, [key | rest]) do
    case group_pairs(overrides) do
      {:ok, pairs} ->
        case List.keyfind(Enum.reverse(pairs), key, 0) do
          {^key, value} -> __overridden__?(value, rest)
          nil -> false
        end

      :error ->
        false
    end
  end

  @doc """
  Returns every contrast pair a theme must meet, in check order, as
  `{foreground, background, minimum, kind}`. `kind` is `:text` (WCAG 1.4.3)
  or `:non_text` (1.4.11 and 2.4.7). See "Contrast" in the module
  documentation and `docs/accessibility.md`.

      iex> {:primary, :surface, 4.5, :text} in LiveViewNative.UI.Theme.contrast_pairs()
      true
  """
  @spec contrast_pairs() :: [{color_token(), color_token(), float(), :text | :non_text}]
  def contrast_pairs, do: @pairs

  @doc """
  Returns the WCAG 2.1 contrast ratio of two `#rrggbb` colors, from 1.0 to
  21.0.

      iex> LiveViewNative.UI.Theme.contrast_ratio("#000000", "#ffffff")
      21.0
  """
  @spec contrast_ratio(String.t(), String.t()) :: float()
  def contrast_ratio(a, b) do
    la = luminance(a)
    lb = luminance(b)
    (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
  end

  defp luminance(<<"#", r::binary-size(2), g::binary-size(2), b::binary-size(2)>>) do
    [r, g, b]
    |> Enum.map(&(String.to_integer(&1, 16) / 255))
    |> Enum.map(fn c ->
      if c <= 0.03928, do: c / 12.92, else: :math.pow((c + 0.055) / 1.055, 2.4)
    end)
    |> then(fn [r, g, b] -> 0.2126 * r + 0.7152 * g + 0.0722 * b end)
  end

  ## Merging and validation

  # A struct built by hand may miss tokens, and merging into it could then
  # raise, so anything other than the default is checked first.
  defp check_base(theme) do
    if theme == default(), do: :ok, else: validate(theme)
  end

  defp do_merge(theme, overrides, allowed) do
    case group_pairs(overrides, allowed) do
      {:ok, pairs} ->
        {theme, errors} =
          Enum.reduce(pairs, {theme, []}, fn {key, value}, {theme, errors} ->
            if key in allowed do
              merge_top(theme, key, value, errors)
            else
              {theme, [unknown_error([], key, allowed) | errors]}
            end
          end)

        case Enum.reverse(errors) do
          [] -> check_contrast(theme)
          errors -> {:error, errors}
        end

      :error ->
        {:error, [shape_error([], "theme overrides must be a map or a keyword list")]}
    end
  end

  defp merge_top(theme, :brightness, value, errors) do
    if value in @brightness_values do
      {%{theme | brightness: value}, errors}
    else
      error = %{
        field: [:brightness],
        reason: :out_of_range,
        message: "brightness must be system, light or dark"
      }

      {theme, [error | errors]}
    end
  end

  defp merge_top(theme, :colors, value, errors) do
    {colors, errors} =
      merge_group(theme.colors, value, [:colors], @variants, errors, fn base,
                                                                        value,
                                                                        field,
                                                                        errors ->
        merge_group(base, value, field, @color_tokens, errors, &merge_color/4)
      end)

    {%{theme | colors: colors}, errors}
  end

  defp merge_top(theme, :typography, value, errors) do
    {typography, errors} =
      merge_group(
        theme.typography,
        value,
        [:typography],
        @font_keys ++ @text_styles,
        errors,
        fn
          _base, value, [_, key] = field, errors when key in @font_keys ->
            merge_font(field, value, errors)

          base, value, field, errors ->
            merge_group(base, value, field, @style_keys, errors, &merge_style/4)
        end
      )

    {%{theme | typography: typography}, errors}
  end

  defp merge_top(theme, :spacing, value, errors) do
    {spacing, errors} =
      merge_group(theme.spacing, value, [:spacing], @spacing_tokens, errors, &merge_space/4)

    {%{theme | spacing: spacing}, errors}
  end

  # Deep-merges `overrides` into the map `base`: each pair whose key is in
  # `allowed` goes through `fun.(base_value, value, path ++ [key], errors)`,
  # which returns the merged value and the errors. `errors` are prepended.
  defp merge_group(base, overrides, path, allowed, errors, fun) do
    case group_pairs(overrides, allowed) do
      {:ok, pairs} ->
        Enum.reduce(pairs, {base, errors}, fn {key, value}, {base, errors} ->
          if key in allowed do
            {merged, errors} = fun.(Map.get(base, key), value, path ++ [key], errors)
            {Map.put(base, key, merged), errors}
          else
            {base, [unknown_error(path, key, allowed) | errors]}
          end
        end)

      :error ->
        message = "#{name(path)} must be a map or a keyword list"
        {base, [shape_error(path, message) | errors]}
    end
  end

  defp merge_color(base, value, field, errors) do
    if is_binary(value) and Regex.match?(~r/\A#[0-9a-fA-F]{6}\z/, value) do
      {String.downcase(value), errors}
    else
      error = %{
        field: field,
        reason: :invalid_color,
        message: "#{name(field)} must be a # followed by exactly six hexadecimal digits"
      }

      {base, [error | errors]}
    end
  end

  defp merge_style(base, value, [_, _, :size] = field, errors) do
    if is_integer(value) and value >= 1 do
      {value, errors}
    else
      rule = "must be a positive whole number of CSS pixels"
      {base, [range_error(field, rule) | errors]}
    end
  end

  defp merge_style(base, value, [_, _, :line_height] = field, errors) do
    if is_number(value) and value > 0 do
      {value, errors}
    else
      {base, [range_error(field, "must be a positive number with no unit") | errors]}
    end
  end

  defp merge_space(base, value, field, errors) do
    if is_integer(value) and value >= 0 do
      {value, errors}
    else
      rule = "must be a whole number of CSS pixels, zero or more"
      {base, [range_error(field, rule) | errors]}
    end
  end

  defp merge_font(field, value, errors) do
    if is_nil(value) or
         (is_binary(value) and String.length(value) <= 200 and
            Regex.match?(~r/\A(?:[A-Za-z0-9 ,_-]|'[A-Za-z0-9 ,_-]*')+\z/, value)) do
      {value, errors}
    else
      error = %{
        field: field,
        reason: :invalid_font,
        message:
          "#{name(field)} must be nil or a non-empty string of at most two hundred " <>
            "letters, digits, spaces, commas, underscores and hyphens, where " <>
            "apostrophes come in pairs around a name"
      }

      {nil, [error | errors]}
    end
  end

  # The pairs of a map or a keyword list. Anything else is `:error`.
  defp group_pairs(%{} = map), do: {:ok, Map.to_list(map)}

  defp group_pairs(list) when is_list(list) do
    if Keyword.keyword?(list), do: {:ok, list}, else: :error
  end

  defp group_pairs(_other), do: :error

  # The same, sorted into the order of `allowed` with unknown keys last, so
  # errors come in token order. The sort is stable, so a repeated keyword
  # key still lets the last value win.
  defp group_pairs(overrides, allowed) do
    with {:ok, pairs} <- group_pairs(overrides) do
      rank = fn {key, _value} -> Enum.find_index(allowed, &(&1 == key)) || length(allowed) end
      {:ok, Enum.sort_by(pairs, rank)}
    end
  end

  defp unknown_error(path, key, allowed) do
    field = if is_atom(key), do: path ++ [key], else: path
    where = if path == [], do: "a theme", else: name(path)

    %{
      field: field,
      reason: :unknown_token,
      message:
        "#{where} has a key that is not a token; the tokens are " <>
          Enum.map_join(allowed, ", ", &Atom.to_string/1)
    }
  end

  defp range_error(field, rule) do
    %{field: field, reason: :out_of_range, message: "#{name(field)} #{rule}"}
  end

  defp shape_error(path, message), do: %{field: path, reason: :invalid_shape, message: message}

  defp name(path), do: Enum.map_join(path, ".", &Atom.to_string/1)

  defp kind_name(:text), do: "text"
  defp kind_name(:non_text), do: "non-text"

  defp check_contrast(theme) do
    errors =
      for variant <- @variants,
          error <- variant_errors(theme.colors[variant], variant),
          do: error

    case errors do
      [] -> {:ok, theme}
      errors -> {:error, errors}
    end
  end

  defp variant_errors(colors, variant) do
    {errors, _failed} =
      Enum.reduce(@pairs, {[], MapSet.new()}, fn {fg, bg, minimum, kind}, {errors, failed} ->
        ratio = contrast_ratio(colors[fg], colors[bg])

        if ratio < minimum and not MapSet.member?(failed, {fg, bg}) do
          shown = Float.floor(ratio * 100) / 100

          error = %{
            field: [:colors, variant],
            reason: :insufficient_contrast,
            variant: variant,
            pair: {fg, bg},
            ratio: shown,
            message:
              "the #{variant} #{fg} color on #{bg} has a contrast ratio of " <>
                "#{:erlang.float_to_binary(shown, decimals: 2)}:1, below the " <>
                "#{minimum}:1 WCAG 2.1 AA minimum for #{kind_name(kind)} content"
          }

          {[error | errors], MapSet.put(failed, {fg, bg})}
        else
          {errors, failed}
        end
      end)

    Enum.reverse(errors)
  end
end
