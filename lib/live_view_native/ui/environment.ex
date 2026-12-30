defmodule LiveViewNative.UI.Environment do
  @moduledoc """
  Where a screen is shown: its available width, width class, primary input
  type and system insets.

  `LiveViewNative.UI.Adaptive.resolve/2` reads it to choose one layout of
  every `"Adaptive"` widget, and `LiveViewNative.UI.TestRenderer` reads the
  insets for `"SafeArea"`. It never names a platform, so one screen serves
  phone, tablet and desktop sizes. See `docs/adr/R-093.md`.

  Fields:

    * `:width` - the available width of the window (the viewport on the
      Web) in logical pixels, CSS pixels on the Web. A non-negative number.
    * `:width_class` - `:compact` (under 600), `:medium` (600 to 839) or
      `:expanded` (840 and up). It is always computed from `:width` by
      `width_class/1` and never set on its own. The breakpoints are fixed
      and follow the Material window size classes.
    * `:input` - `:touch` or `:pointer`, the primary input type.
    * `:insets` - `%{top: n, right: n, bottom: n, left: n}`, non-negative
      numbers in logical pixels, the space taken by a notch, status bar or
      home indicator on each physical edge. `0` in a desktop window.

  On the Web, `LiveViewNative.UI.App` fills `:width` and `:input` from the
  `LvnEnvironment` hook. The insets are applied by CSS `env()` there, so
  the hook does not send them. Native shells are expected to fill the same
  struct.

  ## Accessibility

  This module renders nothing. Its default, `default/0`, is a narrow touch
  screen, whose layout also works with a mouse and a keyboard and at 320
  CSS pixels (WCAG 1.4.10), so the first render is always usable. Only
  width and input are used to choose layouts, never height or orientation
  (1.3.4).
  """

  @medium 600
  @expanded 840

  defstruct width: 360,
            width_class: :compact,
            input: :touch,
            insets: %{top: 0, right: 0, bottom: 0, left: 0}

  @typedoc "The width class, from `width_class/1`."
  @type width_class :: :compact | :medium | :expanded

  @typedoc "The primary input type."
  @type input :: :touch | :pointer

  @typedoc "The system insets on each physical edge, in logical pixels."
  @type insets :: %{top: number(), right: number(), bottom: number(), left: number()}

  @typedoc "An environment."
  @type t :: %__MODULE__{
          width: number(),
          width_class: width_class(),
          input: input(),
          insets: insets()
        }

  @typedoc """
  Returned by `new/1`. `message` names the field and the rule, never the
  value, so it may be logged.
  """
  @type error :: %{field: :opts | :width | :input | :insets, message: String.t()}

  @opt_keys [:width, :input, :insets]
  @edges [:top, :right, :bottom, :left]

  @doc """
  Builds an environment from `opts`.

  `opts` is a keyword list with `:width`, `:input` and `:insets`, each
  optional and defaulting to the value in `default/0`. A key missing from
  `insets` counts as `0`. `width_class` is computed with `width_class/1`.

  Returns `{:ok, env}` or `{:error, error}`. It never raises, for any term.
  It is an error when `opts` is not a keyword list or has an unknown or
  repeated key (`field: :opts`), when `width` is not a non-negative number
  (`:width`), when `input` is not `:touch` or `:pointer` (`:input`), or
  when `insets` is not a map, has a key other than `:top`, `:right`,
  `:bottom` and `:left`, or has a value that is not a non-negative number
  (`:insets`).

  ## Examples

      iex> {:ok, env} = LiveViewNative.UI.Environment.new(width: 1280, input: :pointer)
      iex> {env.width_class, env.input, env.insets}
      {:expanded, :pointer, %{top: 0, right: 0, bottom: 0, left: 0}}

      iex> {:error, error} = LiveViewNative.UI.Environment.new(width: -1)
      iex> error.field
      :width

  """
  @spec new(term()) :: {:ok, t()} | {:error, error()}
  def new(opts) do
    with :ok <- check_opts(opts),
         {:ok, width} <- fetch_width(opts),
         {:ok, input} <- fetch_input(opts),
         {:ok, insets} <- fetch_insets(opts) do
      {:ok,
       %__MODULE__{width: width, width_class: width_class(width), input: input, insets: insets}}
    end
  end

  @doc """
  Returns the environment used before the client reports one: width `360`,
  `:compact`, `:touch` and zero insets.

  A layout that works on a narrow touch screen also works with a mouse and
  a keyboard, so this default always gives a usable screen.

      iex> LiveViewNative.UI.Environment.default()
      %LiveViewNative.UI.Environment{width: 360, width_class: :compact, input: :touch,
        insets: %{top: 0, right: 0, bottom: 0, left: 0}}

  """
  @spec default() :: t()
  def default, do: %__MODULE__{}

  @doc """
  Returns the width class of a non-negative width in logical pixels:
  `:compact` below 600, `:medium` from 600 to below 840, `:expanded` from
  840.

  Any other argument raises `FunctionClauseError`, because it is a
  programming error; client data goes through `new/1`.

      iex> LiveViewNative.UI.Environment.width_class(800)
      :medium

  """
  @spec width_class(number()) :: width_class()
  def width_class(width) when is_number(width) and width >= 0 and width < @medium, do: :compact

  def width_class(width) when is_number(width) and width >= @medium and width < @expanded,
    do: :medium

  def width_class(width) when is_number(width) and width >= @expanded, do: :expanded

  @doc false
  # The part of an environment that chooses layouts. `LiveViewNative.UI.App`
  # re-renders only when it changes (docs/adr/R-093.md, D8).
  @spec compare_key(t()) :: {width_class(), input()}
  def compare_key(%__MODULE__{width_class: width_class, input: input}), do: {width_class, input}

  defp check_opts(opts) do
    cond do
      not (is_list(opts) and Keyword.keyword?(opts)) ->
        error(:opts, "options must be a keyword list with :width, :input and :insets")

      Keyword.keys(opts) -- @opt_keys != [] ->
        error(:opts, "options may only have the keys :width, :input and :insets")

      length(Enum.uniq(Keyword.keys(opts))) != length(opts) ->
        error(:opts, "options must not repeat a key")

      true ->
        :ok
    end
  end

  defp fetch_width(opts) do
    case Keyword.get(opts, :width, 360) do
      width when is_number(width) and width >= 0 -> {:ok, width}
      _other -> error(:width, "width must be a non-negative number of logical pixels")
    end
  end

  defp fetch_input(opts) do
    case Keyword.get(opts, :input, :touch) do
      input when input in [:touch, :pointer] -> {:ok, input}
      _other -> error(:input, "input must be :touch or :pointer")
    end
  end

  defp fetch_insets(opts) do
    case Keyword.get(opts, :insets, %{}) do
      insets when is_map(insets) and not is_struct(insets) ->
        cond do
          Map.keys(insets) -- @edges != [] ->
            error(:insets, "insets may only have the keys :top, :right, :bottom and :left")

          not Enum.all?(insets, fn {_edge, n} -> is_number(n) and n >= 0 end) ->
            error(:insets, "every inset must be a non-negative number of logical pixels")

          true ->
            {:ok, Map.new(@edges, &{&1, Map.get(insets, &1, 0)})}
        end

      _other ->
        error(:insets, "insets must be a map with :top, :right, :bottom and :left")
    end
  end

  defp error(field, message), do: {:error, %{field: field, message: message}}
end
