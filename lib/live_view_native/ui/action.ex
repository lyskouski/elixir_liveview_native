defmodule LiveViewNative.UI.Action do
  @moduledoc """
  One named action, such as "Save", with an optional hotkey per platform.

  An action is pure data. It does not know which widget triggers it: a button,
  a menu item and a hotkey can all refer to the same action. The effective
  hotkeys of a set of actions, including the user's remapping, live in
  `LiveViewNative.UI.Action.Keymap`. The design is recorded in
  `docs/adr/R-060.md`.

  ## Fields

  - `id` (required): an atom other than `nil`, `true` or `false`.
  - `label` (required): the accessible name and the visible text. It must not
    be blank and is stored trimmed.
  - `enabled`: `true` (default) or `false`.
  - `description`: optional help text, also usable as a screen reader
    description. A blank description is stored as `nil`.
  - `hotkeys`: a map (or keyword list) from a platform to a hotkey string, a
    `%LiveViewNative.UI.Action.Hotkey{}` or `nil`. Default `%{}`.

  ## Hotkeys per platform

  The platforms are `:web`, `:windows`, `:linux`, `:macos`, `:ios` and
  `:android` (`platforms/0`). The extra key `:default` applies to every
  platform without its own entry. A platform entry that is present but `nil`
  means "no hotkey on this platform", even when `:default` is set; an absent
  entry falls back to `:default`.

      hotkeys: %{default: "Ctrl+S", macos: "Cmd+S", ios: "Cmd+S"}

  Strings are parsed with `LiveViewNative.UI.Action.Hotkey.parse/1` and stored
  as `%Hotkey{}`.

  `Mod` (also `CmdOrCtrl` or `Primary`) is Command on `:macos` and `:ios`
  and Ctrl everywhere else, so one entry covers every platform:

      hotkeys: %{default: "Mod+S"}

  It is stored as written and resolved by `hotkey/2`. A stored hotkey must
  resolve on every platform it applies to, so `default: "Mod+Ctrl+S"` is
  `:invalid_hotkey` with `hotkey_reason: :duplicate_modifier`, while
  `macos: "Mod+Ctrl+S"` is accepted (`docs/adr/R-064.md`).

  ## Errors

  `new/1` never raises. It collects every problem at once and returns
  `{:error, errors}`, each error a map
  `%{action: id | nil, field: atom | nil, platform: platform | :default | nil,
  reason: atom, message: String.t()}`. `action` is the id when the id is
  valid. `message` is for people and says what to write instead; code should
  match on the other keys.

  | Reason | When |
  |---|---|
  | `:invalid_attrs` | the input is not a map or a keyword list |
  | `:unknown_field` | a key other than `id`, `label`, `enabled`, `hotkeys`, `description` |
  | `:duplicate_field` | a keyword list repeats a key |
  | `:invalid_id` | `id` is absent or not an atom other than `nil`, `true`, `false` |
  | `:missing_label` | `label` is absent, `nil`, empty or only whitespace |
  | `:invalid_label` | `label` is not a valid UTF-8 string |
  | `:invalid_enabled` | `enabled` is not `true` or `false` |
  | `:invalid_description` | `description` is not `nil` or a valid UTF-8 string |
  | `:invalid_hotkeys` | `hotkeys` is not a map or keyword list, or repeats a platform |
  | `:unknown_platform` | a `hotkeys` key other than `:default` and `platforms/0` |
  | `:invalid_hotkey` | a `hotkeys` value `Hotkey.parse/1` rejects; the error also has `:hotkey_reason` |

  ## Accessibility

  - **Accessible name.** `label` is required and never blank, so every action
    has an accessible name (WCAG 4.1.2). It is also the visible text, so the
    name contains what is shown (WCAG 2.5.3). Renderers show a hotkey hint next
    to the label, never inside the accessible name.
  - **Enabled state.** `enabled` is part of the action, so renderers can expose
    the disabled state; `LiveViewNative.UI.Action.Keymap.lookup/3` reports a
    disabled action as `{:disabled, id}` instead of triggering it.
  - **Hotkeys.** How a hotkey is shown is
    `LiveViewNative.UI.Action.Hotkey.to_string/2`; how it is exposed to screen
    readers is `LiveViewNative.UI.Action.Hotkey.to_aria/1`
    (`aria-keyshortcuts`). Remapping and turning off through
    `LiveViewNative.UI.Action.Keymap` satisfy WCAG 2.1.4 options (a) and (b).
    "Only active on focus" (option (c)) and ignoring single-character hotkeys
    while the user types are R-061.
  - **Not applicable here.** Contrast, text resize, reflow and focus
    visibility (WCAG 1.4.3, 1.4.4, 1.4.10, 1.4.11, 2.4.7) do not apply because
    this module renders nothing; every renderer must meet them.

  ## Examples

      iex> alias LiveViewNative.UI.Action
      iex> alias LiveViewNative.UI.Action.Hotkey
      iex> {:ok, action} = Action.new(id: :save, label: "Save", hotkeys: %{default: "Ctrl+S", macos: "Cmd+S"})
      iex> action.enabled
      true
      iex> Action.hotkey(action, :linux) |> Hotkey.to_string(:linux)
      "Ctrl+S"
      iex> Action.hotkey(action, :macos) |> Hotkey.to_string(:macos)
      "⌘S"
  """

  alias LiveViewNative.UI.Action.Hotkey

  defstruct [:id, :label, :description, enabled: true, hotkeys: %{}]

  @typedoc "A platform an action can have a hotkey on."
  @type platform :: :web | :windows | :linux | :macos | :ios | :android

  @typedoc """
  A validated action. `hotkeys` keys are `:default` or a `t:platform/0`;
  a `nil` value means "no hotkey on this platform".
  """
  @type t :: %__MODULE__{
          id: atom(),
          label: String.t(),
          description: String.t() | nil,
          enabled: boolean(),
          hotkeys: %{optional(platform() | :default) => Hotkey.t() | nil}
        }

  @typedoc "Why an action could not be built."
  @type reason ::
          :invalid_attrs
          | :unknown_field
          | :duplicate_field
          | :invalid_id
          | :missing_label
          | :invalid_label
          | :invalid_enabled
          | :invalid_description
          | :invalid_hotkeys
          | :unknown_platform
          | :invalid_hotkey

  @typedoc """
  One problem found by `new/1`. `message` is for people; match on the other
  keys. `:hotkey_reason` is present only for `:invalid_hotkey`.
  """
  @type error :: %{
          required(:action) => atom() | nil,
          required(:field) => atom() | nil,
          required(:platform) => platform() | :default | nil,
          required(:reason) => reason(),
          required(:message) => String.t(),
          optional(:hotkey_reason) => Hotkey.reason()
        }

  @platforms [:web, :windows, :linux, :macos, :ios, :android]
  @fields [:id, :label, :enabled, :hotkeys, :description]

  @doc """
  Returns the platforms in their canonical order.

      iex> LiveViewNative.UI.Action.platforms()
      [:web, :windows, :linux, :macos, :ios, :android]
  """
  @spec platforms() :: [platform()]
  def platforms, do: @platforms

  @doc """
  Builds an action from a keyword list or a map.

  Returns `{:ok, action}` or `{:error, errors}` with every problem found. Never
  raises. See the moduledoc for the fields and the error reasons.
  """
  @spec new(term()) :: {:ok, t()} | {:error, [error()]}
  def new(attrs) do
    case normalize_attrs(attrs) do
      {:error, error} ->
        {:error, [error]}

      {:ok, map, duplicates} ->
        {id, id_errors} = check_id(map)
        action = if id_errors == [], do: id, else: nil

        {label, label_errors} = check_label(map, action)
        {enabled, enabled_errors} = check_enabled(map, action)
        {description, description_errors} = check_description(map, action)
        {hotkeys, hotkey_errors} = check_hotkeys(map, action)
        hotkey_errors = hotkey_errors ++ resolve_errors(hotkeys, action)

        errors =
          field_errors(map, duplicates, action) ++
            id_errors ++
            label_errors ++ enabled_errors ++ description_errors ++ hotkey_errors

        if errors == [] do
          {:ok,
           %__MODULE__{
             id: id,
             label: label,
             enabled: enabled,
             description: description,
             hotkeys: hotkeys
           }}
        else
          {:error, errors}
        end
    end
  end

  @doc """
  Like `new/1`, but returns the action or raises `ArgumentError` whose message
  joins every error message.
  """
  @spec new!(term()) :: t()
  def new!(attrs) do
    case new(attrs) do
      {:ok, action} ->
        action

      {:error, errors} ->
        raise ArgumentError,
              "invalid action: " <> Enum.map_join(errors, "; ", & &1.message)
    end
  end

  @doc """
  Returns the declared hotkey of `action` on `platform`, or `nil`.

  The platform's own entry wins when present, even when it is `nil`;
  otherwise the `:default` entry applies. For a platform the result is
  resolved (`LiveViewNative.UI.Action.Hotkey.resolve/2`), so `Mod+S` is
  `⌘S` on `:macos` and `Ctrl+S` on `:linux`. `hotkey(action, :default)`
  returns the `:default` entry as stored, possibly with `Mod`. Any other
  platform value returns `nil`.

      iex> alias LiveViewNative.UI.Action
      iex> action = Action.new!(id: :save, label: "Save", hotkeys: %{default: "Ctrl+S", ios: nil})
      iex> Action.hotkey(action, :ios)
      nil
      iex> action = Action.new!(id: :save, label: "Save", hotkeys: %{default: "Mod+S"})
      iex> Action.hotkey(action, :macos)
      %LiveViewNative.UI.Action.Hotkey{modifiers: [:meta], key: "S"}
  """
  @spec hotkey(t(), platform() | :default) :: Hotkey.t() | nil
  def hotkey(%__MODULE__{hotkeys: hotkeys}, :default), do: Map.get(hotkeys, :default)

  def hotkey(%__MODULE__{hotkeys: hotkeys}, platform) when platform in @platforms do
    case declared(hotkeys, platform) do
      %Hotkey{} = hotkey ->
        # `new/1` refuses a hotkey that cannot be resolved; a hand-built
        # struct that still holds one has no hotkey on this platform.
        case Hotkey.resolve(hotkey, platform) do
          {:ok, resolved} -> resolved
          {:error, _error} -> nil
        end

      nil ->
        nil
    end
  end

  def hotkey(%__MODULE__{}, _platform), do: nil

  @doc """
  Returns the platform whose hotkeys the running app uses: the build target
  (`LiveViewNative.UI.Target.current/0`). Target atoms and `platforms/0`
  are the same set.

  Only the framework calls this, to pick the hotkey that renderers show,
  that `aria-keyshortcuts` exposes, that native menus draw and that the
  server accepts. Screens, widgets and examples must not branch on it, as
  `LiveViewNative.UI.Target` says (`docs/adr/R-064.md`, D3).
  """
  @spec current_platform() :: platform()
  def current_platform, do: LiveViewNative.UI.Target.current()

  defp declared(hotkeys, platform) do
    case Map.fetch(hotkeys, platform) do
      {:ok, hotkey} -> hotkey
      :error -> Map.get(hotkeys, :default)
    end
  end

  # Every stored hotkey must resolve on every platform it applies to: a
  # platform entry on its platform, `:default` on each platform without its
  # own entry. `default: "Mod+Ctrl+S"` is refused, `macos: "Mod+Ctrl+S"` is
  # accepted (docs/adr/R-064.md, D3).
  defp resolve_errors(hotkeys, action) do
    [:default | @platforms]
    |> Enum.filter(&match?(%Hotkey{}, Map.get(hotkeys, &1)))
    |> Enum.flat_map(fn entry ->
      platforms =
        if entry == :default,
          do: Enum.reject(@platforms, &Map.has_key?(hotkeys, &1)),
          else: [entry]

      hotkey = Map.fetch!(hotkeys, entry)

      Enum.find_value(platforms, [], fn platform ->
        case Hotkey.resolve(hotkey, platform) do
          {:ok, _resolved} ->
            nil

          {:error, hotkey_error} ->
            [
              action
              |> error(
                :hotkeys,
                platform,
                :invalid_hotkey,
                "invalid hotkey for #{inspect(entry)}: #{hotkey_error.message}"
              )
              |> Map.put(:hotkey_reason, hotkey_error.reason)
            ]
        end
      end)
    end)
  end

  ## Input shape

  defp normalize_attrs(attrs) when is_map(attrs) and not is_struct(attrs), do: {:ok, attrs, []}

  defp normalize_attrs(attrs) when is_list(attrs) do
    if keyword?(attrs) do
      keys = Enum.map(attrs, &elem(&1, 0))
      duplicates = (keys -- Enum.uniq(keys)) |> Enum.uniq() |> Enum.sort()
      # The first value of a repeated key wins, as with Keyword.get/2.
      map = attrs |> Enum.reverse() |> Map.new()
      {:ok, map, duplicates}
    else
      {:error, invalid_attrs(attrs)}
    end
  end

  defp normalize_attrs(attrs), do: {:error, invalid_attrs(attrs)}

  defp invalid_attrs(attrs) do
    error(
      nil,
      nil,
      nil,
      :invalid_attrs,
      "an action must be a keyword list or a map such as [id: :save, label: \"Save\"], " <>
        "got #{inspect(attrs)}"
    )
  end

  defp keyword?(list),
    do: proper_list?(list) and Enum.all?(list, &match?({k, _} when is_atom(k), &1))

  defp proper_list?([]), do: true
  defp proper_list?([_ | rest]), do: proper_list?(rest)
  defp proper_list?(_other), do: false

  defp field_errors(map, duplicates, action) do
    unknown =
      map
      |> Map.keys()
      |> Enum.reject(&(&1 in @fields))
      |> Enum.sort()
      |> Enum.map(fn key ->
        hint =
          case suggest(key, @fields) do
            nil -> ""
            name -> ", did you mean #{inspect(name)}?"
          end

        error(
          action,
          nil,
          nil,
          :unknown_field,
          "unknown field #{inspect(key)}, use one of #{inspect(@fields)}#{hint}"
        )
      end)

    repeated =
      Enum.map(duplicates, fn key ->
        error(
          action,
          key,
          nil,
          :duplicate_field,
          "field #{inspect(key)} is given more than once, give it once"
        )
      end)

    unknown ++ repeated
  end

  ## Fields

  defp check_id(map) do
    case Map.fetch(map, :id) do
      {:ok, id} when is_atom(id) and id not in [nil, true, false] ->
        {id, []}

      {:ok, id} ->
        {nil,
         [
           error(
             nil,
             :id,
             nil,
             :invalid_id,
             "id must be an atom such as :save, got #{inspect(id)}"
           )
         ]}

      :error ->
        {nil,
         [error(nil, :id, nil, :invalid_id, "id is required, add an atom such as id: :save")]}
    end
  end

  defp check_label(map, action) do
    missing =
      error(
        action,
        :label,
        nil,
        :missing_label,
        "label is required and is the accessible name, add visible text such as label: \"Save\""
      )

    case Map.get(map, :label) do
      nil ->
        {nil, [missing]}

      label when is_binary(label) ->
        cond do
          not String.valid?(label) ->
            {nil,
             [
               error(
                 action,
                 :label,
                 nil,
                 :invalid_label,
                 "label must be valid UTF-8 text such as \"Save\""
               )
             ]}

          String.trim(label) == "" ->
            {nil, [missing]}

          true ->
            {String.trim(label), []}
        end

      label ->
        {nil,
         [
           error(
             action,
             :label,
             nil,
             :invalid_label,
             "label must be a string such as \"Save\", got #{inspect(label)}"
           )
         ]}
    end
  end

  defp check_enabled(map, action) do
    case Map.get(map, :enabled, true) do
      enabled when is_boolean(enabled) ->
        {enabled, []}

      other ->
        {true,
         [
           error(
             action,
             :enabled,
             nil,
             :invalid_enabled,
             "enabled must be true or false, got #{inspect(other)}"
           )
         ]}
    end
  end

  defp check_description(map, action) do
    case Map.get(map, :description) do
      nil ->
        {nil, []}

      text when is_binary(text) ->
        cond do
          not String.valid?(text) ->
            {nil, [invalid_description(action, text)]}

          String.trim(text) == "" ->
            {nil, []}

          true ->
            {text, []}
        end

      other ->
        {nil, [invalid_description(action, other)]}
    end
  end

  defp invalid_description(action, value) do
    error(
      action,
      :description,
      nil,
      :invalid_description,
      "description must be nil or valid UTF-8 text such as \"Saves the document\", " <>
        "got #{inspect(value)}"
    )
  end

  defp check_hotkeys(map, action) do
    case Map.get(map, :hotkeys, %{}) do
      hotkeys when is_map(hotkeys) and not is_struct(hotkeys) ->
        check_hotkey_entries(hotkeys, action)

      hotkeys when is_list(hotkeys) ->
        if keyword?(hotkeys) do
          keys = Enum.map(hotkeys, &elem(&1, 0))
          repeated = (keys -- Enum.uniq(keys)) |> Enum.uniq() |> Enum.sort()

          if repeated == [] do
            check_hotkey_entries(Map.new(hotkeys), action)
          else
            {%{},
             [
               error(
                 action,
                 :hotkeys,
                 nil,
                 :invalid_hotkeys,
                 "hotkeys repeats #{inspect(repeated)}, give each platform once"
               )
             ]}
          end
        else
          {%{}, [invalid_hotkeys(action, hotkeys)]}
        end

      other ->
        {%{}, [invalid_hotkeys(action, other)]}
    end
  end

  defp invalid_hotkeys(action, value) do
    error(
      action,
      :hotkeys,
      nil,
      :invalid_hotkeys,
      "hotkeys must be a map such as %{default: \"Ctrl+S\", macos: \"Cmd+S\"}, " <>
        "got #{inspect(value)}"
    )
  end

  defp check_hotkey_entries(hotkeys, action) do
    known = [:default | @platforms]

    {valid, errors} =
      known
      |> Enum.filter(&Map.has_key?(hotkeys, &1))
      |> Enum.reduce({%{}, []}, fn platform, {acc, errors} ->
        case Map.fetch!(hotkeys, platform) do
          nil ->
            {Map.put(acc, platform, nil), errors}

          value ->
            case Hotkey.cast(value) do
              {:ok, hotkey} ->
                {Map.put(acc, platform, hotkey), errors}

              {:error, hotkey_error} ->
                error =
                  action
                  |> error(
                    :hotkeys,
                    platform,
                    :invalid_hotkey,
                    "invalid hotkey for #{inspect(platform)}: #{hotkey_error.message}"
                  )
                  |> Map.put(:hotkey_reason, hotkey_error.reason)

                {acc, [error | errors]}
            end
        end
      end)

    unknown =
      hotkeys
      |> Map.keys()
      |> Enum.reject(&(&1 in known))
      |> Enum.sort()
      |> Enum.map(fn platform ->
        error(
          action,
          :hotkeys,
          nil,
          :unknown_platform,
          "unknown platform #{inspect(platform)} in hotkeys, use :default or one of " <>
            inspect(@platforms)
        )
      end)

    {valid, Enum.reverse(errors) ++ unknown}
  end

  # The closest name with a Jaro distance of at least 0.8. Ties go to the name
  # listed first. A local copy of the private helper in WidgetDef.
  defp suggest(key, names) when is_atom(key) or is_binary(key) do
    key = Kernel.to_string(key)

    {best, _score} =
      Enum.reduce(names, {nil, 0.8}, fn name, {best, score} ->
        distance = String.jaro_distance(key, Atom.to_string(name))

        if (best == nil and distance >= score) or distance > score,
          do: {name, distance},
          else: {best, score}
      end)

    best
  end

  defp suggest(_key, _names), do: nil

  defp error(action, field, platform, reason, message) do
    %{action: action, field: field, platform: platform, reason: reason, message: message}
  end
end
