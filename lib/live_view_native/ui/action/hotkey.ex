defmodule LiveViewNative.UI.Action.Hotkey do
  @moduledoc """
  One key combination, such as `Ctrl+S` or `⇧⌘Z`, in a platform-neutral form.

  A hotkey is a list of modifiers and exactly one key. It is the value stored
  in `LiveViewNative.UI.Action` and `LiveViewNative.UI.Action.Keymap`, and it
  can be turned into the text shown to the user on each platform
  (`to_string/2`) and into the WAI-ARIA `aria-keyshortcuts` value
  (`to_aria/1`). The design is recorded in `docs/adr/R-060.md`.

  ## Syntax

  `parse/1` takes names joined with `+`, in any order and any case, with
  optional spaces around each name: `"Ctrl+S"`, `"shift+ctrl+s"`,
  `"Cmd + Shift + Z"`.

  Modifiers and their aliases:

  | Modifier | Names |
  |---|---|
  | `:ctrl` | `Ctrl`, `Control` |
  | `:alt` | `Alt`, `Option`, `Opt` |
  | `:shift` | `Shift` |
  | `:meta` | `Cmd`, `Command`, `Meta`, `Super`, `Win` |

  `:meta` is the Command key on macOS and iOS, and the Windows or Super key
  everywhere else. Modifiers are always stored without duplicates in the order
  `[:ctrl, :alt, :shift, :meta]`, so two hotkeys are equal exactly when their
  structs are equal.

  Keys (see `keys/0`): the letters `A`-`Z` (stored upper case), the digits
  `0`-`9`, `F1`-`F24`, `Enter`, `Escape`, `Tab`, `Space`, `Backspace`,
  `Delete`, `Insert`, `Home`, `End`, `PageUp`, `PageDown`, `ArrowUp`,
  `ArrowDown`, `ArrowLeft`, `ArrowRight`, and the punctuation characters
  `` ` - = [ ] \\ ; ' , . / ``. Keys are stored in their UI Events
  `KeyboardEvent.key` name. The `+` key itself cannot be named; write
  `Shift+=` instead.

  ## Reserved combinations

  `Tab`, `Shift+Tab`, `Enter` and `Space` with no other modifier are rejected
  with `:reserved_key`. They move focus or activate the focused control on
  every platform, and a hotkey must never take that over (WCAG 2.1.1, 2.1.2,
  2.4.3). Any other modifier makes them valid: `Ctrl+Tab`, `Ctrl+Enter`,
  `Shift+Enter`.

  ## Errors

  `parse/1` never raises. It returns `{:error, %{reason: reason, input: input,
  message: message}}` with one of these reasons: `:not_a_string`, `:empty`,
  `:unknown_key`, `:unknown_modifier`, `:missing_key`, `:multiple_keys`,
  `:duplicate_modifier`, `:reserved_key`. `message` is for people and says
  what to write instead; code should match on `reason`.

  ## Accessibility

  - **Accessible name.** A hotkey has no name of its own. The accessible name
    of the action it triggers is the action's `label`
    (`LiveViewNative.UI.Action`); the hotkey is extra information next to it.
  - **Shown to the user.** `to_string/2` gives the visible text in each
    platform's convention (`"⌘S"` on macOS and iOS, `"Ctrl+S"` elsewhere).
  - **Exposed to screen readers.** `to_aria/1` gives the WAI-ARIA 1.2
    `aria-keyshortcuts` value (`"Control+S"`). Emitting it into markup is
    R-061.
  - **WCAG 2.1.4 Character Key Shortcuts.** `single_character?/1` tells which
    hotkeys are "character key shortcuts". Every hotkey can be remapped and
    turned off through `LiveViewNative.UI.Action.Keymap`, which meets options
    (a) and (b) of 2.1.4. Option (c), "only active on focus", and ignoring
    single-character hotkeys while the user types are R-061.
  - **Keyboard operation.** The reserved combinations above keep Tab, Shift+Tab,
    Enter and Space for focus movement and activation (WCAG 2.1.1, 2.1.2,
    2.4.3).
  - **Not applicable here.** Contrast, text resize, reflow and focus
    visibility (WCAG 1.4.3, 1.4.4, 1.4.10, 1.4.11, 2.4.7) do not apply because
    this module renders nothing; every renderer that shows hotkey text must
    meet them.

  ## Examples

      iex> alias LiveViewNative.UI.Action.Hotkey
      iex> Hotkey.parse("shift+ctrl+s")
      {:ok, %Hotkey{modifiers: [:ctrl, :shift], key: "S"}}
      iex> Hotkey.parse!("Cmd+Shift+Z") |> Hotkey.to_string(:macos)
      "⇧⌘Z"
      iex> Hotkey.parse!("Ctrl+ArrowUp") |> Hotkey.to_aria()
      "Control+ArrowUp"
      iex> Hotkey.parse("Tab") |> elem(1) |> Map.get(:reason)
      :reserved_key
  """

  defstruct modifiers: [], key: nil

  @typedoc "A modifier key. `:meta` is Command on Apple platforms and Windows or Super elsewhere."
  @type modifier :: :ctrl | :alt | :shift | :meta

  @typedoc """
  A validated hotkey. `modifiers` has no duplicates and is in the order
  `[:ctrl, :alt, :shift, :meta]`; `key` is a name from `keys/0`.
  """
  @type t :: %__MODULE__{modifiers: [modifier()], key: String.t()}

  @typedoc "Why a hotkey could not be parsed."
  @type reason ::
          :not_a_string
          | :empty
          | :unknown_key
          | :unknown_modifier
          | :missing_key
          | :multiple_keys
          | :duplicate_modifier
          | :reserved_key

  @typedoc """
  A parse error. `message` is for people; match on `reason`.
  """
  @type error :: %{reason: reason(), input: term(), message: String.t()}

  @typedoc "A platform `to_string/2` can format for."
  @type platform :: :web | :windows | :linux | :macos | :ios | :android

  @modifiers [:ctrl, :alt, :shift, :meta]

  @modifier_aliases %{
    "ctrl" => :ctrl,
    "control" => :ctrl,
    "alt" => :alt,
    "option" => :alt,
    "opt" => :alt,
    "shift" => :shift,
    "cmd" => :meta,
    "command" => :meta,
    "meta" => :meta,
    "super" => :meta,
    "win" => :meta
  }

  @letters for c <- ?A..?Z, do: <<c>>
  @digits for c <- ?0..?9, do: <<c>>
  @function_keys for n <- 1..24, do: "F#{n}"
  @named_keys ~w(Enter Escape Tab Space Backspace Delete Insert Home End
                 PageUp PageDown ArrowUp ArrowDown ArrowLeft ArrowRight)
  @punctuation ["`", "-", "=", "[", "]", "\\", ";", "'", ",", ".", "/"]

  @keys @letters ++ @digits ++ @function_keys ++ @named_keys ++ @punctuation
  @key_lookup Map.new(@keys, &{String.downcase(&1), &1})
  @character_keys @letters ++ @digits ++ @punctuation

  @reserved [{[], "Tab"}, {[:shift], "Tab"}, {[], "Enter"}, {[], "Space"}]

  @apple_platforms [:macos, :ios]
  @other_platforms [:web, :windows, :linux, :android]

  @apple_modifier_symbols %{ctrl: "⌃", alt: "⌥", shift: "⇧", meta: "⌘"}

  @apple_key_symbols %{
    "Enter" => "↩",
    "Escape" => "⎋",
    "Tab" => "⇥",
    "Backspace" => "⌫",
    "Delete" => "⌦",
    "ArrowUp" => "↑",
    "ArrowDown" => "↓",
    "ArrowLeft" => "←",
    "ArrowRight" => "→",
    "PageUp" => "⇞",
    "PageDown" => "⇟",
    "Home" => "↖",
    "End" => "↘"
  }

  @plain_key_names %{
    "Escape" => "Esc",
    "ArrowUp" => "Up",
    "ArrowDown" => "Down",
    "ArrowLeft" => "Left",
    "ArrowRight" => "Right"
  }

  @meta_names %{web: "Meta", windows: "Win", linux: "Super", android: "Meta"}

  @aria_modifier_order [:ctrl, :alt, :meta, :shift]

  @aria_modifier_names %{ctrl: "Control", alt: "Alt", shift: "Shift", meta: "Meta"}

  @key_help "a letter A-Z, a digit 0-9, F1-F24, Enter, Escape, Tab, Space, Backspace, " <>
              "Delete, Insert, Home, End, PageUp, PageDown, ArrowUp, ArrowDown, ArrowLeft, " <>
              "ArrowRight, or one of ` - = [ ] \\ ; ' , . /"

  @modifier_help "Ctrl (Control), Alt (Option, Opt), Shift, or Cmd (Command, Meta, Super, Win)"

  @doc """
  Returns the modifiers in their canonical order.

      iex> LiveViewNative.UI.Action.Hotkey.modifiers()
      [:ctrl, :alt, :shift, :meta]
  """
  @spec modifiers() :: [modifier()]
  def modifiers, do: @modifiers

  @doc """
  Returns every key name `parse/1` accepts, in the canonical spelling stored in
  `t:t/0`.
  """
  @spec keys() :: [String.t()]
  def keys, do: @keys

  @doc """
  Parses a hotkey such as `"Ctrl+S"`, `"shift+ctrl+s"` or `"Cmd+Shift+Z"`.

  Returns `{:ok, hotkey}` or `{:error, error}`. Never raises, whatever the
  input. See the moduledoc for the syntax and the error reasons.

      iex> LiveViewNative.UI.Action.Hotkey.parse("Cmd+Shift+Z")
      {:ok, %LiveViewNative.UI.Action.Hotkey{modifiers: [:shift, :meta], key: "Z"}}
  """
  @spec parse(term()) :: {:ok, t()} | {:error, error()}
  def parse(input) when is_binary(input) do
    if String.valid?(input) do
      do_parse(input)
    else
      error(:not_a_string, input, "a hotkey must be valid UTF-8 text such as \"Ctrl+S\"")
    end
  end

  def parse(input) do
    error(
      :not_a_string,
      input,
      "a hotkey must be a string such as \"Ctrl+S\", got #{inspect(input)}"
    )
  end

  @doc """
  Like `parse/1`, but returns the hotkey or raises `ArgumentError` with the
  error message.
  """
  @spec parse!(term()) :: t()
  def parse!(input) do
    case parse(input) do
      {:ok, hotkey} -> hotkey
      {:error, %{message: message}} -> raise ArgumentError, message
    end
  end

  @doc """
  Accepts a hotkey string or a `%Hotkey{}` and returns a validated hotkey.

  A string goes through `parse/1`. A struct is checked the same way, so a
  hand-built struct with an unknown key, a duplicate modifier or a reserved
  combination is rejected, and one with modifiers out of order or a lower-case
  letter is returned in canonical form. Anything else is `:not_a_string`.
  Never raises.
  """
  @spec cast(term()) :: {:ok, t()} | {:error, error()}
  def cast(%__MODULE__{modifiers: modifiers, key: key} = hotkey) do
    cond do
      not (proper_list?(modifiers) and Enum.all?(modifiers, &(&1 in @modifiers))) ->
        error(
          :unknown_modifier,
          hotkey,
          "modifiers must be a list of #{inspect(@modifiers)}, got #{inspect(modifiers)}"
        )

      # The key must be one key name, not a whole combination such as "Ctrl+S"
      # or a name padded with spaces, which parse/1 would otherwise accept
      # through to_aria/1.
      not (is_binary(key) and String.valid?(key) and
               Map.has_key?(@key_lookup, String.downcase(key))) ->
        error(:unknown_key, hotkey, "key must be #{@key_help}, got #{inspect(key)}")

      true ->
        case parse(to_aria(hotkey)) do
          {:ok, parsed} -> {:ok, parsed}
          {:error, error} -> {:error, %{error | input: hotkey}}
        end
    end
  end

  def cast(input), do: parse(input)

  @doc """
  Returns `true` when the hotkey is a WCAG 2.1.4 "character key shortcut":
  no modifier, or only Shift, and a letter, digit or punctuation key.

      iex> alias LiveViewNative.UI.Action.Hotkey
      iex> Hotkey.single_character?(Hotkey.parse!("Shift+K"))
      true
      iex> Hotkey.single_character?(Hotkey.parse!("Ctrl+K"))
      false
  """
  @spec single_character?(t()) :: boolean()
  def single_character?(%__MODULE__{modifiers: modifiers, key: key}) do
    modifiers in [[], [:shift]] and key in @character_keys
  end

  @doc """
  Returns the text shown to the user on `platform`.

  On `:macos` and `:ios` the Apple symbols `⌃⌥⇧⌘` come first in that order,
  followed by the key (`"⌘S"`, `"⇧⌘Z"`, `"⌘↑"`). On `:web`, `:windows`,
  `:linux` and `:android` the names are joined with `+` in the order
  `Ctrl+Alt+Shift+Meta`, where `:meta` shows as `"Win"` on `:windows`,
  `"Super"` on `:linux` and `"Meta"` on `:web` and `:android`.

  Raises `ArgumentError` for any other platform, because a hotkey has no
  platform-free text.

      iex> alias LiveViewNative.UI.Action.Hotkey
      iex> Hotkey.parse!("Ctrl+Shift+Z") |> Hotkey.to_string(:windows)
      "Ctrl+Shift+Z"
      iex> Hotkey.parse!("Win+E") |> Hotkey.to_string(:linux)
      "Super+E"
  """
  @spec to_string(t(), platform()) :: String.t()
  def to_string(%__MODULE__{modifiers: modifiers, key: key}, platform)
      when platform in @apple_platforms do
    Enum.map_join(sort_modifiers(modifiers), "", &Map.fetch!(@apple_modifier_symbols, &1)) <>
      Map.get(@apple_key_symbols, key, key)
  end

  def to_string(%__MODULE__{modifiers: modifiers, key: key}, platform)
      when platform in @other_platforms do
    names = Enum.map(sort_modifiers(modifiers), &plain_modifier(&1, platform))
    Enum.join(names ++ [Map.get(@plain_key_names, key, key)], "+")
  end

  def to_string(%__MODULE__{}, platform) do
    raise ArgumentError,
          "unknown platform #{inspect(platform)}, use one of " <>
            inspect(@other_platforms ++ @apple_platforms)
  end

  @doc """
  Returns the WAI-ARIA 1.2 `aria-keyshortcuts` value: the modifiers named
  `Control`, `Alt`, `Meta`, `Shift` in that order, then the key in UI Events
  `key` naming, all joined with `+` (`"Control+S"`, `"Meta+Shift+Z"`,
  `"Control+Alt+Meta+Shift+K"`).

  WAI-ARIA only asks for modifiers before the key. `Meta` comes before `Shift`
  so the result matches the ticket's `"Meta+Shift+Z"` acceptance example.
  `parse/1` accepts every result and gives back an equal hotkey.

      iex> alias LiveViewNative.UI.Action.Hotkey
      iex> Hotkey.parse!("Cmd+Shift+Z") |> Hotkey.to_aria()
      "Meta+Shift+Z"
  """
  @spec to_aria(t()) :: String.t()
  def to_aria(%__MODULE__{modifiers: modifiers, key: key}) do
    names =
      modifiers
      |> Enum.sort_by(fn mod -> Enum.find_index(@aria_modifier_order, &(&1 == mod)) end)
      |> Enum.map(&Map.fetch!(@aria_modifier_names, &1))

    Enum.join(names ++ [key], "+")
  end

  ## Parsing

  defp do_parse(input) do
    trimmed = String.trim(input)

    if trimmed == "" do
      error(:empty, input, "a hotkey cannot be empty, write a key such as \"Ctrl+S\"")
    else
      segments = trimmed |> String.split("+") |> Enum.map(&String.trim/1)

      if "" in segments do
        error(
          :unknown_key,
          input,
          "a key name is missing between \"+\" signs in #{inspect(input)}; " <>
            "write a name on each side such as \"Ctrl+S\" " <>
            "(the plus key itself cannot be named, write \"Shift+=\")"
        )
      else
        check(Enum.map(segments, &classify/1), input)
      end
    end
  end

  defp classify(segment) do
    downcased = String.downcase(segment)

    cond do
      Map.has_key?(@modifier_aliases, downcased) -> {:modifier, @modifier_aliases[downcased]}
      Map.has_key?(@key_lookup, downcased) -> {:key, @key_lookup[downcased]}
      true -> {:unknown, segment}
    end
  end

  defp check(classified, input) do
    unknown = for {:unknown, segment} <- classified, do: segment
    keys = for {:key, key} <- classified, do: key
    mods = for {:modifier, mod} <- classified, do: mod

    cond do
      unknown != [] and keys != [] ->
        error(
          :unknown_modifier,
          input,
          "#{inspect(hd(unknown))} in #{inspect(input)} is not a modifier, use #{@modifier_help}"
        )

      unknown != [] ->
        error(
          :unknown_key,
          input,
          "#{inspect(hd(unknown))} in #{inspect(input)} is not a key name, use #{@key_help}"
        )

      length(mods) != length(Enum.uniq(mods)) ->
        error(
          :duplicate_modifier,
          input,
          "#{inspect(input)} names the same modifier twice, write each modifier once " <>
            "such as \"Ctrl+S\""
        )

      length(keys) > 1 ->
        error(
          :multiple_keys,
          input,
          "#{inspect(input)} names #{length(keys)} keys (#{Enum.join(keys, ", ")}), " <>
            "a hotkey has exactly one key plus modifiers such as \"Ctrl+S\""
        )

      keys == [] ->
        error(
          :missing_key,
          input,
          "#{inspect(input)} has only modifiers, add one key such as \"#{trim_plus(input)}+S\""
        )

      true ->
        modifiers = sort_modifiers(mods)
        [key] = keys

        if {modifiers, key} in @reserved do
          error(
            :reserved_key,
            input,
            "#{inspect(input)} moves focus or activates the focused control and cannot be " <>
              "a hotkey; add a modifier such as \"Ctrl+#{key}\""
          )
        else
          {:ok, %__MODULE__{modifiers: modifiers, key: key}}
        end
    end
  end

  defp proper_list?([]), do: true
  defp proper_list?([_ | rest]), do: proper_list?(rest)
  defp proper_list?(_other), do: false

  defp trim_plus(input), do: input |> String.trim() |> String.trim_trailing("+")

  defp sort_modifiers(modifiers) do
    Enum.sort_by(modifiers, fn mod -> Enum.find_index(@modifiers, &(&1 == mod)) end)
  end

  defp plain_modifier(:ctrl, _platform), do: "Ctrl"
  defp plain_modifier(:alt, _platform), do: "Alt"
  defp plain_modifier(:shift, _platform), do: "Shift"
  defp plain_modifier(:meta, platform), do: Map.fetch!(@meta_names, platform)

  defp error(reason, input, message),
    do: {:error, %{reason: reason, input: input, message: message}}
end
