defmodule LiveViewNative.UI.Action.Keymap do
  @moduledoc """
  The effective hotkeys of a set of actions, with the user's remapping.

  A keymap holds the `LiveViewNative.UI.Action` structs as declared by the app
  and, apart from them, the user's overrides. The **effective hotkey** of an
  action on a platform is its override for that platform when there is one
  (an override can also be "turned off"), and otherwise the declared hotkey
  (`LiveViewNative.UI.Action.hotkey/2`). Every read function (`hotkey/3`,
  `lookup/3`, `conflicts/1`, `describe/3`) uses that one rule, so the visible
  hint, the screen reader value, key matching and conflict checks never
  disagree. The design is recorded in `docs/adr/R-060.md`.

  ## Per platform (`docs/adr/R-064.md`)

  - Every read function works on **resolved** hotkeys: `Mod`
    (`LiveViewNative.UI.Action.Hotkey`) is Command on `:macos` and `:ios`
    and Ctrl elsewhere, so `default: "Mod+S"` describes as `⌘S` /
    `Meta+S` on macOS and `Ctrl+S` / `Control+S` on Linux and Windows.
    `lookup/3` accepts a `Mod` hotkey and resolves it for the platform.
  - A hotkey that the OS or a screen reader owns on a platform
    (`LiveViewNative.UI.Action.SystemShortcuts`) is **off** there:
    `hotkey/3` and `describe/3` give `nil`, `lookup/3` gives `:error`, and
    it never conflicts. `new/1` still accepts it, because a `:default`
    hotkey is legal on other platforms; `system_conflicts/1` lists it.
  - `remap/4` and `apply_overrides/2` refuse such a hotkey with
    `:system_shortcut` and the `:owner` (`:system` or `:screen_reader`),
    naming the first platform in `Action.platforms/0` order where it is
    reserved. A `Mod` remap is stored resolved for each platform, so
    `overrides/1` never contains `"Mod"`.

  A keymap is pure data; keep it in the LiveView's assigns. Build it only with
  `new/1`. The struct is documented so tests can build one by hand, but a
  hand-built keymap is not checked.

  ## Changing hotkeys

  - `remap/4` sets an override for one platform, or for every platform with
    `:all`. It refuses a hotkey another action already uses on that platform
    (`:conflict`), whether that action is enabled or not. To swap the hotkeys
    of two actions, turn one off with `disable/3` first.
  - `disable/3`, `disable_all/1` and `disable_single_character/1` turn
    hotkeys off.
  - `reset/2` and `reset_all/1` return to the declared hotkeys.
  - An override equal to the declared hotkey is not stored, so remapping back
    to the declared hotkey gives the same keymap as `reset/2`.
  - `set_enabled/3` changes an action's enabled state. It is not an override.

  ## Storing overrides

  `overrides/1` returns the overrides as plain data,
  `%{action_id => %{platform => hotkey_string | :disabled}}`, with hotkey
  strings from `LiveViewNative.UI.Action.Hotkey.to_aria/1`. Store it wherever
  the app likes and load it back with `apply_overrides/2`, which replaces the
  current overrides. `apply_overrides/2` checks for conflicts only after all
  entries are applied, so swapped hotkeys load correctly.

  ## Errors

  Functions that take outside data return `{:error, error}` (or a list for
  `new/1`) and never raise. Each error is a map
  `%{action: id | nil, field: atom | nil, platform: platform | nil,
  reason: atom, message: String.t()}`; `:conflict` errors also have
  `:conflicts_with` (the other action) and `:hotkey`, and `:invalid_hotkey`
  errors have `:hotkey_reason`, and `:system_shortcut` errors have `:owner`
  and `:hotkey`. Reasons: `:invalid_actions`, `:duplicate_action`,
  `:conflict`, `:unknown_action`, `:unknown_platform`, `:invalid_hotkey`,
  `:invalid_enabled`, `:invalid_overrides`, `:system_shortcut`.

  ## Accessibility

  - **Accessible name.** Each action's `label` is its accessible name;
    `describe/3` returns it with the enabled state for renderers.
  - **Shown and exposed.** `describe/3` returns `hotkey_text`
    (`LiveViewNative.UI.Action.Hotkey.to_string/2`) to show next to the label,
    and `aria_keyshortcuts` (`LiveViewNative.UI.Action.Hotkey.to_aria/1`) for
    screen readers, both from the same effective hotkey. When a hotkey is
    turned off both are `nil`, so neither goes stale (WCAG 2.1.4, 4.1.2).
  - **WCAG 2.1.4.** Every hotkey can be remapped (`remap/4`, option (b)) and
    turned off (`disable/3`, `disable_all/1`, `disable_single_character/1`,
    option (a)). "Only active on focus" (option (c)) and ignoring
    single-character hotkeys while the user types are R-061.
  - **Enabled state.** `lookup/3` returns `{:disabled, id}` for a disabled
    action, so a renderer can announce it instead of ignoring the key
    (WCAG 4.1.2).
  - **Conflicts.** `conflicts/1` and `system_conflicts/1` are used by
    `LiveViewNative.UI.Test.assert_accessible/1`.
  - **Keys of the OS and of screen readers (2.1.1, 2.1.4).** They are never
    effective, and `remap/4` refuses them, so an app cannot take
    `Alt+F4`, NVDA's `Insert+…` or VoiceOver's `Ctrl+Option+…`.
  - **Not applicable here.** Contrast, text resize, reflow and focus
    visibility (WCAG 1.4.3, 1.4.4, 1.4.10, 1.4.11, 2.4.7) do not apply because
    this module renders nothing; every renderer must meet them.

  ## Examples

      iex> alias LiveViewNative.UI.Action
      iex> alias LiveViewNative.UI.Action.Keymap
      iex> save = Action.new!(id: :save, label: "Save", hotkeys: %{default: "Ctrl+S", macos: "Cmd+S"})
      iex> open = Action.new!(id: :open, label: "Open", hotkeys: %{default: "Ctrl+O"})
      iex> {:ok, km} = Keymap.new([save, open])
      iex> {:ok, km} = Keymap.remap(km, :save, :all, "Ctrl+Shift+S")
      iex> Keymap.describe(km, :save, :windows).hotkey_text
      "Ctrl+Shift+S"
      iex> Keymap.lookup(km, :windows, "Ctrl+O")
      {:ok, :open}
  """

  alias LiveViewNative.UI.Action
  alias LiveViewNative.UI.Action.{Hotkey, SystemShortcuts}

  defstruct actions: %{}, order: [], overrides: %{}

  @typedoc "An override: a hotkey, or `:disabled` for \"turned off\"."
  @type override :: Hotkey.t() | :disabled

  @typedoc """
  A keymap. `actions` maps ids to actions, `order` is the declaration order,
  `overrides` holds the user's changes per action and platform. Build it with
  `new/1`.
  """
  @type t :: %__MODULE__{
          actions: %{atom() => Action.t()},
          order: [atom()],
          overrides: %{atom() => %{Action.platform() => override()}}
        }

  @typedoc "Two or more actions with the same effective hotkey on one platform."
  @type conflict :: %{platform: Action.platform(), hotkey: Hotkey.t(), actions: [atom(), ...]}

  @typedoc "Why a keymap operation failed."
  @type reason ::
          :invalid_actions
          | :duplicate_action
          | :conflict
          | :unknown_action
          | :unknown_platform
          | :invalid_hotkey
          | :invalid_enabled
          | :invalid_overrides
          | :system_shortcut

  @typedoc """
  One keymap error. `message` is for people; match on the other keys.
  """
  @type error :: %{
          required(:action) => atom() | nil,
          required(:field) => atom() | nil,
          required(:platform) => Action.platform() | nil,
          required(:reason) => reason(),
          required(:message) => String.t(),
          optional(:owner) => SystemShortcuts.owner(),
          optional(:conflicts_with) => atom(),
          optional(:hotkey) => Hotkey.t(),
          optional(:hotkey_reason) => Hotkey.reason()
        }

  @typedoc """
  Overrides as plain, storable data: hotkey strings from
  `LiveViewNative.UI.Action.Hotkey.to_aria/1` or `:disabled`.
  `apply_overrides/2` also accepts `%Hotkey{}` values and the platform key
  `:all`.
  """
  @type overrides_map :: %{atom() => %{(Action.platform() | :all) => String.t() | :disabled}}

  @typedoc "What a renderer needs to show an action and expose it to screen readers."
  @type description :: %{
          label: String.t(),
          enabled: boolean(),
          hotkey_text: String.t() | nil,
          aria_keyshortcuts: String.t() | nil
        }

  @platforms Action.platforms()

  @doc """
  Builds a keymap from a list of actions.

  Returns `{:error, errors}` with `:invalid_actions` for a non-list or an
  element that is not an `%Action{}`, `:duplicate_action` for each repeated
  id, and, only when there are none of those, one `:conflict` per action that
  shares a hotkey on a platform with an earlier action.
  """
  @spec new(term()) :: {:ok, t()} | {:error, [error()]}
  def new(actions) when is_list(actions) do
    if proper_list?(actions), do: build(actions), else: invalid_actions(actions)
  end

  def new(actions), do: invalid_actions(actions)

  defp invalid_actions(actions) do
    {:error,
     [
       error(
         nil,
         nil,
         nil,
         :invalid_actions,
         "actions must be a list of %LiveViewNative.UI.Action{}, got #{inspect(actions)}"
       )
     ]}
  end

  defp build(actions) do
    # Every element goes through Action.new/1 again, so a hand-built or
    # modified %Action{} with bad data is reported instead of crashing later,
    # and hotkeys are stored in canonical form so conflicts compare equal.
    {actions, shape_errors} =
      actions
      |> Enum.with_index()
      |> Enum.map_reduce([], fn {action, index}, errors ->
        case revalidate(action) do
          {:ok, action} ->
            {action, errors}

          {:error, message} ->
            error =
              error(
                nil,
                nil,
                nil,
                :invalid_actions,
                "element #{index} is not a valid %LiveViewNative.UI.Action{}, build it with " <>
                  "LiveViewNative.UI.Action.new/1 (#{message}), got #{inspect(action)}"
              )

            {nil, [error | errors]}
        end
      end)

    shape_errors = Enum.reverse(shape_errors)
    actions = Enum.reject(actions, &is_nil/1)

    ids = for %Action{id: id} <- actions, do: id

    duplicate_errors =
      ids
      |> Enum.with_index()
      |> Enum.reject(fn {id, index} -> Enum.find_index(ids, &(&1 == id)) == index end)
      |> Enum.map(fn {id, _index} ->
        error(
          id,
          :id,
          nil,
          :duplicate_action,
          "action #{inspect(id)} is listed more than once, give each action a unique id"
        )
      end)

    case shape_errors ++ duplicate_errors do
      [] ->
        keymap = %__MODULE__{
          actions: Map.new(actions, &{&1.id, &1}),
          order: ids
        }

        case conflict_errors(keymap) do
          [] -> {:ok, keymap}
          errors -> {:error, errors}
        end

      errors ->
        {:error, errors}
    end
  end

  defp revalidate(%Action{} = action) do
    case action |> Map.from_struct() |> Action.new() do
      {:ok, action} -> {:ok, action}
      {:error, errors} -> {:error, Enum.map_join(errors, "; ", & &1.message)}
    end
  end

  defp revalidate(_other), do: {:error, "not an action struct"}

  defp proper_list?([]), do: true
  defp proper_list?([_ | rest]), do: proper_list?(rest)
  defp proper_list?(_other), do: false

  @doc """
  Sets the user's hotkey for one action on one platform, or on every platform
  with `:all`.

  `hotkey` is a string or a `%Hotkey{}`; use `disable/3` to turn a hotkey off.
  Returns `{:error, error}` with `:unknown_action`, `:unknown_platform`,
  `:invalid_hotkey`, `:system_shortcut` (with `:owner`, when the OS or a
  screen reader owns the hotkey on one of the platforms) or `:conflict`
  (with `:conflicts_with` naming the other action), and leaves the keymap
  unchanged. Remapping to the hotkey the action already has returns the same
  keymap. A `Mod` hotkey is stored resolved for each platform.
  """
  @spec remap(t(), atom(), Action.platform() | :all, Hotkey.t() | String.t()) ::
          {:ok, t()} | {:error, error()}
  def remap(%__MODULE__{} = keymap, id, platform, hotkey) do
    with {:ok, _action} <- fetch_action(keymap, id),
         {:ok, platforms} <- target_platforms(id, platform),
         {:ok, hotkey} <- cast_hotkey(id, hotkey, platform),
         {:ok, per_platform} <- resolve_all(id, hotkey, platforms),
         :ok <- check_system(id, per_platform),
         :ok <- check_free(keymap, id, per_platform) do
      {:ok,
       Enum.reduce(per_platform, keymap, fn {p, resolved}, acc ->
         put_override(acc, id, p, resolved)
       end)}
    end
  end

  @doc """
  Turns off one action's hotkey on one platform, or on every platform with
  `:all`. Returns `{:error, error}` with `:unknown_action` or
  `:unknown_platform`.
  """
  @spec disable(t(), atom(), Action.platform() | :all) :: {:ok, t()} | {:error, error()}
  def disable(%__MODULE__{} = keymap, id, platform) do
    with {:ok, _action} <- fetch_action(keymap, id),
         {:ok, platforms} <- target_platforms(id, platform) do
      {:ok, Enum.reduce(platforms, keymap, &put_override(&2, id, &1, :disabled))}
    end
  end

  @doc "Turns off every hotkey of every action on every platform."
  @spec disable_all(t()) :: t()
  def disable_all(%__MODULE__{} = keymap) do
    for id <- ids(keymap), platform <- @platforms, reduce: keymap do
      acc -> put_override(acc, id, platform, :disabled)
    end
  end

  @doc """
  Turns off every effective hotkey for which
  `LiveViewNative.UI.Action.Hotkey.single_character?/1` is true, on every
  platform (WCAG 2.1.4). A later `remap/4` to a single-character hotkey is
  still allowed, as the user's explicit choice.
  """
  @spec disable_single_character(t()) :: t()
  def disable_single_character(%__MODULE__{} = keymap) do
    for id <- ids(keymap), platform <- @platforms, reduce: keymap do
      acc ->
        case effective(acc, id, platform) do
          %Hotkey{} = hotkey ->
            if Hotkey.single_character?(hotkey),
              do: put_override(acc, id, platform, :disabled),
              else: acc

          nil ->
            acc
        end
    end
  end

  @doc """
  Drops every override of one action, returning to its declared hotkeys.
  Returns `{:error, error}` with `:unknown_action`.
  """
  @spec reset(t(), atom()) :: {:ok, t()} | {:error, error()}
  def reset(%__MODULE__{} = keymap, id) do
    with {:ok, _action} <- fetch_action(keymap, id) do
      {:ok, %{keymap | overrides: Map.delete(keymap.overrides, id)}}
    end
  end

  @doc "Drops every override, returning to the declared hotkeys."
  @spec reset_all(t()) :: t()
  def reset_all(%__MODULE__{} = keymap), do: %{keymap | overrides: %{}}

  @doc """
  Sets whether an action is enabled. A disabled action keeps its hotkey, but
  `lookup/3` reports it as `{:disabled, id}`. Returns `{:error, error}` with
  `:unknown_action` or `:invalid_enabled`.
  """
  @spec set_enabled(t(), atom(), boolean()) :: {:ok, t()} | {:error, error()}
  def set_enabled(%__MODULE__{} = keymap, id, enabled) do
    with {:ok, action} <- fetch_action(keymap, id) do
      if is_boolean(enabled) do
        action = %{action | enabled: enabled}
        {:ok, %{keymap | actions: Map.put(keymap.actions, id, action)}}
      else
        {:error,
         error(
           id,
           :enabled,
           nil,
           :invalid_enabled,
           "enabled must be true or false, got #{inspect(enabled)}"
         )}
      end
    end
  end

  @doc """
  Returns the effective hotkey of an action on a platform, or `nil` when it is
  turned off, never set, or the action or platform is unknown.
  """
  @spec hotkey(t(), atom(), Action.platform()) :: Hotkey.t() | nil
  def hotkey(%__MODULE__{} = keymap, id, platform) do
    if Map.has_key?(keymap.actions, id) and platform in @platforms,
      do: effective(keymap, id, platform),
      else: nil
  end

  @doc """
  Finds the action whose effective hotkey on `platform` is `hotkey` (a
  `%Hotkey{}` or a string).

  Returns `{:ok, id}` for an enabled action, `{:disabled, id}` for an action
  whose `enabled` is `false`, and `:error` when nothing matches, the hotkey
  cannot be parsed or the platform is unknown. A turned-off hotkey never
  matches.
  """
  @spec lookup(t(), Action.platform(), Hotkey.t() | String.t()) ::
          {:ok, atom()} | {:disabled, atom()} | :error
  def lookup(%__MODULE__{} = keymap, platform, hotkey) do
    with true <- platform in @platforms,
         {:ok, hotkey} <- Hotkey.cast(hotkey),
         {:ok, hotkey} <- Hotkey.resolve(hotkey, platform),
         id when not is_nil(id) <-
           Enum.find(ids(keymap), &(effective(keymap, &1, platform) == hotkey)) do
      if keymap.actions[id].enabled, do: {:ok, id}, else: {:disabled, id}
    else
      _ -> :error
    end
  end

  @doc """
  Returns every group of actions sharing an effective hotkey on one platform,
  sorted by platform order, then by `Hotkey.to_aria/1`, with action ids sorted.
  Disabled actions count, because their hotkey stays assigned.

  Returns `[]` for any keymap built and changed through this module.
  """
  @spec conflicts(t()) :: [conflict()]
  def conflicts(%__MODULE__{} = keymap) do
    ids = ids(keymap)

    for {platform, index} <- Enum.with_index(@platforms),
        {hotkey, group} <- group_by_hotkey(keymap, ids, platform),
        length(group) > 1 do
      {{index, Hotkey.to_aria(hotkey)},
       %{platform: platform, hotkey: hotkey, actions: Enum.sort(group)}}
    end
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.map(&elem(&1, 1))
  end

  @doc """
  Returns the overrides as plain data the app can store:
  `%{action_id => %{platform => hotkey_string | :disabled}}`. Actions without
  overrides are left out.
  """
  @spec overrides(t()) :: overrides_map()
  def overrides(%__MODULE__{overrides: overrides}) do
    Map.new(overrides, fn {id, per_platform} ->
      {id,
       Map.new(per_platform, fn
         {platform, :disabled} -> {platform, :disabled}
         {platform, %Hotkey{} = hotkey} -> {platform, Hotkey.to_aria(hotkey)}
       end)}
    end)
  end

  @doc """
  Replaces the current overrides with `overrides`, in the format of
  `overrides/1`. Platform keys may also be `:all`, applied before the specific
  platforms of the same action, and values may also be `%Hotkey{}`.

  Values may use `Mod`, resolved for each platform. Every entry is validated
  first (`:unknown_action`, `:unknown_platform`, `:invalid_hotkey`,
  `:system_shortcut`, the same errors as `remap/4`), then the result is checked
  once for conflicts, so swapped hotkeys load correctly. A map that is not of
  this shape is `:invalid_overrides`. On error the keymap is unchanged.
  """
  @spec apply_overrides(t(), term()) :: {:ok, t()} | {:error, error()}
  def apply_overrides(%__MODULE__{} = keymap, overrides)
      when is_map(overrides) and not is_struct(overrides) do
    with {:ok, entries} <- validate_overrides(keymap, overrides),
         {:ok, entries} <- resolve_entries(entries) do
      candidate =
        Enum.reduce(entries, %{keymap | overrides: %{}}, fn {id, platform, value}, acc ->
          put_override(acc, id, platform, value)
        end)

      case conflicts(candidate) do
        [] -> {:ok, candidate}
        [first | _] -> {:error, override_conflict_error(candidate, first)}
      end
    end
  end

  def apply_overrides(%__MODULE__{}, overrides) do
    {:error, invalid_overrides(nil, overrides)}
  end

  @doc """
  Returns what a renderer needs to show an action and expose it to screen
  readers on `platform`: its `label`, `enabled` state, the visible
  `hotkey_text` (`Hotkey.to_string/2`) and the `aria_keyshortcuts` value
  (`Hotkey.to_aria/1`). Both hotkey values are `nil` when there is no
  effective hotkey. Returns `nil` for an unknown action or platform.
  """
  @spec describe(t(), atom(), Action.platform()) :: description() | nil
  def describe(%__MODULE__{} = keymap, id, platform) do
    with %Action{} = action <- Map.get(keymap.actions, id),
         true <- platform in @platforms do
      hotkey = effective(keymap, id, platform)

      %{
        label: action.label,
        enabled: action.enabled,
        hotkey_text: hotkey && Hotkey.to_string(hotkey, platform),
        aria_keyshortcuts: hotkey && Hotkey.to_aria(hotkey)
      }
    else
      _ -> nil
    end
  end

  @doc """
  Returns every declared or overridden hotkey that the operating system or
  a screen reader owns on its platform
  (`LiveViewNative.UI.Action.SystemShortcuts`). Such a hotkey is treated as
  turned off on that platform: `hotkey/3` and `describe/3` give `nil` and
  `lookup/3` gives `:error`.

  Each entry is `%{action: id, platform: platform, owner: :system |
  :screen_reader, hotkey: hotkey}`, sorted by platform order, then by
  declaration order. `LiveViewNative.UI.Test.assert_accessible/1` reports
  each one as `:system_shortcut` (WCAG 2.1.4).
  """
  @spec system_conflicts(t()) :: [
          %{
            action: atom(),
            platform: Action.platform(),
            owner: SystemShortcuts.owner(),
            hotkey: Hotkey.t()
          }
        ]
  def system_conflicts(%__MODULE__{} = keymap) do
    ids = ids(keymap)

    for platform <- @platforms,
        id <- ids,
        %Hotkey{} = hotkey <- [declared_or_override(keymap, id, platform)],
        owner = SystemShortcuts.owner(hotkey, platform, action: id),
        owner != nil do
      %{action: id, platform: platform, owner: owner, hotkey: hotkey}
    end
  end

  @doc "Returns the actions in declaration order."
  @spec actions(t()) :: [Action.t()]
  def actions(%__MODULE__{} = keymap), do: Enum.map(ids(keymap), &keymap.actions[&1])

  @doc "Returns `{:ok, action}` for a known id, otherwise `:error`."
  @spec action(t(), atom()) :: {:ok, Action.t()} | :error
  def action(%__MODULE__{actions: actions}, id), do: Map.fetch(actions, id)

  ## Effective hotkeys

  # The effective hotkey: the override or the declared hotkey, resolved for
  # `platform`, and `nil` when the OS or a screen reader owns it there
  # (docs/adr/R-064.md, D3).
  defp effective(keymap, id, platform) do
    case declared_or_override(keymap, id, platform) do
      %Hotkey{} = hotkey ->
        if SystemShortcuts.reserved?(hotkey, platform, action: id), do: nil, else: hotkey

      nil ->
        nil
    end
  end

  defp declared_or_override(keymap, id, platform) do
    case keymap.overrides |> Map.get(id, %{}) |> Map.fetch(platform) do
      {:ok, :disabled} -> nil
      {:ok, %Hotkey{} = hotkey} -> resolve_or_nil(hotkey, platform)
      :error -> Action.hotkey(keymap.actions[id], platform)
    end
  end

  # Overrides stored by this module are resolved already; a hand-built
  # keymap may hold a `Mod` one.
  defp resolve_or_nil(hotkey, platform) do
    case Hotkey.resolve(hotkey, platform) do
      {:ok, resolved} -> resolved
      {:error, _error} -> nil
    end
  end

  # Declaration order, then any action missing from `order` in a hand-built
  # struct.
  defp ids(%__MODULE__{actions: actions, order: order}) do
    known = Enum.filter(order, &Map.has_key?(actions, &1)) |> Enum.uniq()
    known ++ (actions |> Map.keys() |> Enum.reject(&(&1 in known)) |> Enum.sort())
  end

  defp group_by_hotkey(keymap, ids, platform) do
    {groups, hotkeys} =
      Enum.reduce(ids, {%{}, []}, fn id, {groups, seen} ->
        case effective(keymap, id, platform) do
          nil ->
            {groups, seen}

          hotkey ->
            seen = if Map.has_key?(groups, hotkey), do: seen, else: [hotkey | seen]
            {Map.update(groups, hotkey, [id], &(&1 ++ [id])), seen}
        end
      end)

    hotkeys |> Enum.reverse() |> Enum.map(&{&1, Map.fetch!(groups, &1)})
  end

  # Stores an override, or drops it when it equals the declared hotkey.
  defp put_override(keymap, id, platform, value) do
    declared = Action.hotkey(keymap.actions[id], platform)
    current = Map.get(keymap.overrides, id, %{})

    updated =
      if value == declared or (value == :disabled and declared == nil),
        do: Map.delete(current, platform),
        else: Map.put(current, platform, value)

    overrides =
      if updated == %{},
        do: Map.delete(keymap.overrides, id),
        else: Map.put(keymap.overrides, id, updated)

    %{keymap | overrides: overrides}
  end

  # `per_platform` is `[{platform, resolved_hotkey}]`.
  defp check_free(keymap, id, per_platform) do
    others = Enum.reject(ids(keymap), &(&1 == id))

    Enum.find_value(per_platform, :ok, fn {platform, hotkey} ->
      case Enum.find(others, &(effective(keymap, &1, platform) == hotkey)) do
        nil -> nil
        other -> {:error, conflict_error(id, other, platform, hotkey)}
      end
    end)
  end

  # Resolves `hotkey` for each platform: `{:ok, [{platform, resolved}]}` or
  # the `:invalid_hotkey` error of the first platform where `Mod` clashes.
  defp resolve_all(id, hotkey, platforms) do
    Enum.reduce_while(platforms, {:ok, []}, fn platform, {:ok, acc} ->
      case Hotkey.resolve(hotkey, platform) do
        {:ok, resolved} ->
          {:cont, {:ok, acc ++ [{platform, resolved}]}}

        {:error, hotkey_error} ->
          {:halt,
           {:error,
            id
            |> error(
              :hotkeys,
              platform,
              :invalid_hotkey,
              "invalid hotkey for #{inspect(id)}: #{hotkey_error.message}"
            )
            |> Map.put(:hotkey_reason, hotkey_error.reason)}}
      end
    end)
  end

  # The first platform, in `Action.platforms/0` order, where the OS or a
  # screen reader owns the hotkey.
  defp check_system(id, per_platform) do
    Enum.find_value(per_platform, :ok, fn {platform, hotkey} ->
      case SystemShortcuts.match(hotkey, platform, action: id) do
        nil -> nil
        entry -> {:error, system_error(id, platform, hotkey, entry)}
      end
    end)
  end

  defp system_error(id, platform, hotkey, entry) do
    id
    |> error(
      :hotkeys,
      platform,
      :system_shortcut,
      "#{Hotkey.to_aria(hotkey)} on #{inspect(platform)} belongs to " <>
        "#{SystemShortcuts.owner_text(entry.owner)} (#{entry.note}); choose another hotkey " <>
        "for #{inspect(id)}"
    )
    |> Map.merge(%{owner: entry.owner, hotkey: hotkey})
  end

  # Resolves every `{id, platform, value}` entry of `apply_overrides/2` and
  # refuses reserved hotkeys, with the errors of `remap/4`.
  defp resolve_entries(entries) do
    Enum.reduce_while(entries, {:ok, []}, fn
      {id, platform, :disabled}, {:ok, acc} ->
        {:cont, {:ok, [{id, platform, :disabled} | acc]}}

      {id, platform, %Hotkey{} = hotkey}, {:ok, acc} ->
        with {:ok, [{^platform, resolved}]} <- resolve_all(id, hotkey, [platform]),
             :ok <- check_system(id, [{platform, resolved}]) do
          {:cont, {:ok, [{id, platform, resolved} | acc]}}
        else
          {:error, error} -> {:halt, {:error, error}}
        end
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      error -> error
    end
  end

  defp conflict_errors(keymap) do
    order = ids(keymap)

    Enum.flat_map(conflicts(keymap), fn %{platform: platform, hotkey: hotkey, actions: group} ->
      [first | rest] = Enum.sort_by(group, fn id -> Enum.find_index(order, &(&1 == id)) end)
      Enum.map(rest, &conflict_error(first, &1, platform, hotkey))
    end)
  end

  # The error remap/4 would give for the same entry: `action` is the first
  # action (in declaration order) whose override on that platform caused the
  # clash, `conflicts_with` the first other action holding the same hotkey.
  defp override_conflict_error(keymap, %{platform: platform, hotkey: hotkey, actions: group}) do
    order = Enum.filter(ids(keymap), &(&1 in group))

    id =
      Enum.find(order, hd(order), fn id ->
        keymap.overrides |> Map.get(id, %{}) |> Map.has_key?(platform)
      end)

    other = Enum.find(order, &(&1 != id))
    conflict_error(id, other, platform, hotkey)
  end

  defp conflict_error(id, other, platform, hotkey) do
    id
    |> error(
      :hotkeys,
      platform,
      :conflict,
      "#{Hotkey.to_aria(hotkey)} on #{inspect(platform)} is used by both #{inspect(id)} and " <>
        "#{inspect(other)}; choose another hotkey for one of them, or turn one off with " <>
        "disable/3 first"
    )
    |> Map.merge(%{conflicts_with: other, hotkey: hotkey})
  end

  ## Validation

  defp fetch_action(keymap, id) do
    case Map.fetch(keymap.actions, id) do
      {:ok, action} ->
        {:ok, action}

      :error ->
        {:error,
         error(
           nil,
           :id,
           nil,
           :unknown_action,
           "unknown action #{inspect(id)}, use one of #{inspect(ids(keymap))}"
         )}
    end
  end

  defp target_platforms(_id, :all), do: {:ok, @platforms}
  defp target_platforms(_id, platform) when platform in @platforms, do: {:ok, [platform]}

  defp target_platforms(id, platform) do
    {:error,
     error(
       id,
       :hotkeys,
       nil,
       :unknown_platform,
       "unknown platform #{inspect(platform)}, use :all or one of #{inspect(@platforms)}"
     )}
  end

  defp cast_hotkey(id, nil, platform) do
    {:error,
     id
     |> error(
       :hotkeys,
       error_platform(platform),
       :invalid_hotkey,
       "a hotkey is required, give a string such as \"Ctrl+S\"; to turn a hotkey off use disable/3"
     )
     |> Map.put(:hotkey_reason, :not_a_string)}
  end

  defp cast_hotkey(id, hotkey, platform) do
    case Hotkey.cast(hotkey) do
      {:ok, hotkey} ->
        {:ok, hotkey}

      {:error, hotkey_error} ->
        {:error,
         id
         |> error(
           :hotkeys,
           error_platform(platform),
           :invalid_hotkey,
           "invalid hotkey for #{inspect(id)}: #{hotkey_error.message}"
         )
         |> Map.put(:hotkey_reason, hotkey_error.reason)}
    end
  end

  defp error_platform(platform) when platform in @platforms, do: platform
  defp error_platform(_platform), do: nil

  # Returns the entries as {id, platform, value} with `:all` expanded first for
  # each action, or the first error. Known actions are checked in declaration
  # order, then unknown ids in term order.
  defp validate_overrides(keymap, overrides) do
    order = ids(keymap)

    overrides
    |> Enum.sort_by(fn {id, _} -> {Enum.find_index(order, &(&1 == id)) || length(order), id} end)
    |> Enum.reduce_while({:ok, []}, fn {id, per_platform}, {:ok, acc} ->
      case validate_action_overrides(keymap, id, per_platform) do
        {:ok, entries} -> {:cont, {:ok, acc ++ entries}}
        {:error, error} -> {:halt, {:error, error}}
      end
    end)
  end

  defp validate_action_overrides(keymap, id, per_platform) do
    with {:ok, _action} <- fetch_action(keymap, id) do
      if is_map(per_platform) and not is_struct(per_platform) do
        platforms = [:all | @platforms]

        unknown =
          per_platform |> Map.keys() |> Enum.reject(&(&1 in platforms)) |> Enum.sort()

        case unknown do
          [platform | _] ->
            target_platforms(id, platform)

          [] ->
            platforms
            |> Enum.filter(&Map.has_key?(per_platform, &1))
            |> Enum.reduce_while({:ok, []}, fn platform, {:ok, acc} ->
              case cast_value(id, Map.fetch!(per_platform, platform), platform) do
                {:ok, value} ->
                  {:ok, targets} = target_platforms(id, platform)
                  {:cont, {:ok, acc ++ Enum.map(targets, &{id, &1, value})}}

                {:error, error} ->
                  {:halt, {:error, error}}
              end
            end)
        end
      else
        {:error, invalid_overrides(id, per_platform)}
      end
    end
  end

  defp cast_value(_id, :disabled, _platform), do: {:ok, :disabled}
  defp cast_value(id, value, platform), do: cast_hotkey(id, value, platform)

  defp invalid_overrides(id, value) do
    error(
      id,
      nil,
      nil,
      :invalid_overrides,
      "overrides must be a map such as %{save: %{macos: \"Meta+Shift+S\", web: :disabled}}, " <>
        "got #{inspect(value)}"
    )
  end

  defp error(action, field, platform, reason, message) do
    %{action: action, field: field, platform: platform, reason: reason, message: message}
  end
end
