defmodule LiveViewNative.UI.Contrast do
  @moduledoc false
  # WCAG 2.1 contrast helpers for the R-007 stylesheet tests. Colors are read
  # from `--lvn-color-*: #rrggbb` declarations with a regex, so each must be a
  # 6-digit hex value.

  @doc "Every `--lvn-color-*` custom property in `css`, name to lowercase hex."
  def colors(css) do
    ~r/(--lvn-color-[a-z-]+):\s*(#[0-9a-fA-F]{6})\b/
    |> Regex.scan(css, capture: :all_but_first)
    |> Map.new(fn [name, hex] -> {name, String.downcase(hex)} end)
  end

  @doc """
  Every `--lvn-dark-color-*` custom property in `css`, with the `dark-`
  removed (`--lvn-color-text`), to lowercase hex (docs/adr/R-035.md, D3).
  """
  def dark_colors(css) do
    ~r/--lvn-dark-color-([a-z-]+):\s*(#[0-9a-fA-F]{6})\b/
    |> Regex.scan(css, capture: :all_but_first)
    |> Map.new(fn [name, hex] -> {"--lvn-color-" <> name, String.downcase(hex)} end)
  end

  @doc "WCAG 2.1 relative luminance of a `#rrggbb` color."
  def luminance("#" <> <<r::binary-size(2), g::binary-size(2), b::binary-size(2)>>) do
    [r, g, b] =
      Enum.map([r, g, b], fn channel ->
        c = String.to_integer(channel, 16) / 255
        if c <= 0.03928, do: c / 12.92, else: :math.pow((c + 0.055) / 1.055, 2.4)
      end)

    0.2126 * r + 0.7152 * g + 0.0722 * b
  end

  @doc "WCAG 2.1 contrast ratio of two `#rrggbb` colors, lighter over darker."
  def ratio(a, b) do
    [l1, l2] = Enum.sort([luminance(a), luminance(b)], :desc)
    (l1 + 0.05) / (l2 + 0.05)
  end
end
