defmodule LiveViewNative.UI.Icons do
  @moduledoc """
  The icon set bundled with the framework, used by
  `LiveViewNative.UI.Widgets.Icon`.

  The icons are 24×24 outline glyphs from Lucide (ISC license, see
  `priv/icons/LICENSE`), renamed to snake_case names such as `"close"`,
  `"arrow_back"` and `"more_vert"`. Each one is a file
  `priv/icons/<name>.svg`.

  The files are read when this module compiles, so no file is read at run
  time and an icon added to `priv/icons/` recompiles this module and
  `LiveViewNative.UI.Widgets.Icon`. For each file the inner markup (all
  children of the root `<svg>`) is kept, with the whitespace between
  lines removed. The root's own attributes are dropped: the renderer writes
  its own `<svg>` element, and the stroke comes from the stylesheet.

  Compilation fails with `ArgumentError`, naming the file, when a name does
  not match `~r/^[a-z][a-z0-9_]*$/`, when the file has no root `<svg>`, or
  when the markup holds `<script`, `<foreignObject`, an `on…=` attribute,
  `href` or `<title`. The markup is written into HTML without escaping, so
  these checks keep a bad file from shipping, and a `<title>` would add a
  second accessible name that disagrees with the icon's `label`.

  See `docs/adr/R-024.md`.

  ## Examples

      iex> "close" in LiveViewNative.UI.Icons.names()
      true
      iex> LiveViewNative.UI.Icons.svg("add")
      ~s(<path d="M5 12h14" /><path d="M12 5v14" />)

  """

  @dir Path.expand("../../../priv/icons", __DIR__)
  @files @dir |> Path.join("*.svg") |> Path.wildcard() |> Enum.sort()

  for file <- @files do
    @external_resource file
  end

  @files_hash :erlang.md5(Enum.map(@files, &Path.basename/1))

  # Recompiles this module when a file is added to or removed from the
  # directory, not only when a known file changes.
  @doc false
  @spec __mix_recompile__?() :: boolean()
  def __mix_recompile__? do
    files = @dir |> Path.join("*.svg") |> Path.wildcard() |> Enum.sort()
    :erlang.md5(Enum.map(files, &Path.basename/1)) != @files_hash
  end

  @forbidden [
    {~r/<script/i, "<script"},
    {~r/<foreignObject/i, "<foreignObject"},
    {~r/\son[a-z]+\s*=/i, "an on…= attribute"},
    {~r/href/i, "href"},
    {~r/<title/i, "<title"}
  ]

  @icons (for file <- @files, into: %{} do
            name = Path.basename(file, ".svg")

            unless Regex.match?(~r/^[a-z][a-z0-9_]*$/, name) do
              raise ArgumentError,
                    "#{inspect(__MODULE__)}: icon file #{file} has an invalid name; " <>
                      "names must match ~r/^[a-z][a-z0-9_]*$/"
            end

            source = File.read!(file)

            inner =
              case Regex.run(~r/<svg\b[^>]*>(.*)<\/svg>/s, source, capture: :all_but_first) do
                [inner] ->
                  inner
                  |> String.split("\n")
                  |> Enum.map_join(&String.trim/1)

                nil ->
                  raise ArgumentError,
                        "#{inspect(__MODULE__)}: icon file #{file} has no root <svg> element"
              end

            for {pattern, label} <- @forbidden, Regex.match?(pattern, inner) do
              raise ArgumentError,
                    "#{inspect(__MODULE__)}: icon file #{file} contains #{label}, which is " <>
                      "not allowed in a bundled icon"
            end

            {name, inner}
          end)

  @names @icons |> Map.keys() |> Enum.sort()

  @doc """
  Returns the names of all bundled icons, sorted.
  """
  @spec names() :: [String.t(), ...]
  def names, do: @names

  @doc """
  Returns the inner SVG markup of the icon `name`: the children of its
  root `<svg>` element, for a 24×24 view box.

  Raises `ArgumentError` for a name that is not in `names/0`. That is a
  programming error, because `LiveViewNative.UI.Widgets.Icon` already
  rejects unknown names.
  """
  @spec svg(String.t()) :: String.t()
  def svg(name) do
    case Map.fetch(@icons, name) do
      {:ok, markup} ->
        markup

      :error ->
        raise ArgumentError,
              "#{inspect(__MODULE__)}.svg/1: unknown icon #{inspect(name)}, known icons are " <>
                inspect(@names)
    end
  end
end
