defmodule LiveViewNative.UI.Command do
  @moduledoc """
  A request for a native service, built by server code and run by the host
  after the callback that queued it has returned (`docs/adr/R-040.md`).

  A command is plain data, like `LiveViewNative.UI.Action`. A screen queues
  it with `LiveViewNative.UI.Screen.command/2`, and an App that is a single
  LiveView with `LiveViewNative.UI.App.command/2`. The host runs it through
  `LiveViewNative.UI.Services`, which picks the implementation for the
  running platform. A screen never names a platform: every target accepts
  every command, and a target without the service answers
  `{:error, :unsupported}`.

      alias LiveViewNative.UI.{Command, Screen}

      {:ok, open} =
        Command.open_file(
          id: "import",
          reply: "imported",
          title: "Import notes",
          filters: [%{label: "Text", extensions: ["txt", "md"]}]
        )

      screen = Screen.command(screen, open)

  The result reaches `handle_event/3` of the screen or App that queued the
  command, under the `reply` handler name, as
  `%LiveViewNative.UI.Event{event: :on_result, widget_id: id, widget_type:
  "Service", value: value}`. Menu and tray selections arrive as
  `%LiveViewNative.UI.Event{event: :on_select, widget_id: "<action id>",
  widget_type: "MenuItem" | "TrayItem"}`. See `LiveViewNative.UI.Services`
  for every value.

  ## Constructors

  Each constructor takes a keyword list and returns `{:ok, command}` or
  `{:error, errors}` with every problem at once. It never raises, also not
  for input that is not a keyword list.

  | Constructor | Fields (required in **bold**) | Defaults |
  |---|---|---|
  | `open_file/1` | **`id`**, **`reply`**, **`title`**, `filters`, `multiple` | `filters: []`, `multiple: false` |
  | `save_file/1` | **`id`**, **`reply`**, **`title`**, `suggested_name`, `filters` | `suggested_name: nil`, `filters: []` |
  | `notify/1` | **`id`**, **`title`**, `body`, `reply` | `body: nil`, `reply: nil` |
  | `set_menu/1` | **`reply`**, **`menus`**, `keymap`, `id` | `keymap: nil`, `id: "menu"` |
  | `clear_menu/1` | `reply`, `id` | `reply: nil`, `id: "menu"` |
  | `set_tray/1` | **`reply`**, **`icon`**, **`tooltip`**, **`items`**, `id` | `id: "tray"` |
  | `clear_tray/1` | `reply`, `id` | `reply: nil`, `id: "tray"` |

  Rules:

    * `id`, `title`, `tooltip` and a menu's `label` are non-blank strings.
    * `reply` is a non-blank string, the handler name, as in
      `events: [on_press: "inc"]`.
    * A filter is `%{label: "Text", extensions: ["txt", "md"]}`. The label
      is non-blank and has no `|`. Each extension is like `"txt"` or
      `"tar.gz"`: no dot at the start, no `*`, `|` or `/`.
    * `suggested_name` is a plain file name, with no `/`, `\\` or NUL byte.
    * `menus` is a non-empty list of `%{label: ..., items: [...]}`, and a
      menu's `items`, like a tray's `items`, is a non-empty list of
      `%LiveViewNative.UI.Action{}` and `:separator`. An action id is used
      once across all menus.
    * `icon` is a path to an existing file: absolute, or relative to the
      app's `priv/static`. It is checked when the command is built.
    * `keymap` is a `LiveViewNative.UI.Action.Keymap` or `nil`
      (`:invalid_keymap`). With a keymap, every menu action must be in it
      (`:not_in_keymap`, field `{:menus, index}`).

  Errors are `%{field: field, reason: reason, message: message}`. `field`
  is an atom, or `{:filters | :menus | :items, index}` for an entry of a
  list. Messages name the rule, never the value.

  `clear_menu/1`, `clear_tray/1`, `set_menu/1` and `set_tray/1` deliver no
  result on success. Pass `reply:` to `clear_menu/1` or `clear_tray/1` to
  hear about a failure.

  ## Menus and the tray belong to the app

  One menu bar and one tray icon exist per window; the latest `set_menu` or
  `set_tray` wins. A screen that leaves does not remove its menu: send
  `clear_menu/0` or `clear_tray/0` from its `on_leave/1`.

  ## Accessibility

    * **Every menu and tray action is also on the screen (2.1.1).** Native
      menus do not exist on the Web or on mobile, and some Linux desktops
      have no tray. Put each action of a menu or tray on the screen too,
      normally as a `Button` bound to the same `LiveViewNative.UI.Action`,
      so it can be reached with Tab and with the action's hotkey. The
      framework cannot check this; `mix ui.check` (R-094) may.
    * **Names (1.1.1, 4.1.2).** Menu items and tray items are named by
      `Action.label` and disabled by `Action.enabled: false`. A tray icon
      needs a non-blank `tooltip`, which is its accessible name, so
      `set_tray/1` rejects a missing or blank one. A file dialog's `title`
      is its accessible name and cannot be blank.
    * **Contrast (1.4.11).** Use a tray icon with at least 3:1 contrast
      against both light and dark panels. The framework sets no colors or
      fonts on native menus, dialogs, tray icons or notifications.
    * **Menu shortcuts (2.1.1, 2.1.4, 4.1.2).** `set_menu/1` with `keymap:`
      gives each menu item its action's effective hotkey on the running
      platform as a native shortcut, which the platform shows next to the
      label and exposes to screen readers apart from the name. The hotkey
      is the one the `<kbd>` hint and `aria-keyshortcuts` of a `Button`
      with the same action show. A hotkey that is turned off, reserved by
      the OS or a screen reader, or a single character gets no native
      shortcut, because a native accelerator would fire while the user
      types in the page. Tray items never get one. Menus do not follow the
      keymap by themselves: send `set_menu` again after a change
      (`docs/adr/R-064.md`).
  """

  alias LiveViewNative.UI.Action
  alias LiveViewNative.UI.Action.Keymap

  defstruct [:kind, :id, :reply, params: %{}]

  @typedoc "What the command asks for."
  @type kind ::
          :open_file | :save_file | :notify | :set_menu | :clear_menu | :set_tray | :clear_tray

  @typedoc """
  A validated command. `params` holds the fields that the service needs,
  with defaults filled in. For `set_tray` the `icon` is an absolute path.
  """
  @type t :: %__MODULE__{kind: kind(), id: String.t(), reply: String.t() | nil, params: map()}

  @typedoc "One problem found by a constructor."
  @type error :: %{
          field: atom() | {atom(), non_neg_integer()},
          reason: atom(),
          message: String.t()
        }

  @extension ~r/\A[A-Za-z0-9_+-]+(\.[A-Za-z0-9_+-]+)*\z/

  @doc """
  An open-file dialog. The result is `{:ok, [path]}` (a list, also with
  `multiple: false`) or `:cancel`.

      iex> {:ok, command} = LiveViewNative.UI.Command.open_file(id: "import", reply: "imported", title: "Import")
      iex> {command.kind, command.params}
      {:open_file, %{title: "Import", filters: [], multiple: false}}
  """
  @spec open_file(keyword()) :: {:ok, t()} | {:error, [error(), ...]}
  def open_file(opts) do
    build(:open_file, opts, [
      {:id, :required, &check_text(:id, &1)},
      {:reply, :required, &check_reply/1},
      {:title, :required, &check_text(:title, &1)},
      {:filters, {:default, []}, &check_filters/1},
      {:multiple, {:default, false}, &check_boolean(:multiple, &1)}
    ])
  end

  @doc """
  A save-file dialog. The result is `{:ok, path}` or `:cancel`.

      iex> {:ok, command} = LiveViewNative.UI.Command.save_file(id: "export", reply: "exported", title: "Export", suggested_name: "notes.txt")
      iex> command.params.suggested_name
      "notes.txt"
  """
  @spec save_file(keyword()) :: {:ok, t()} | {:error, [error(), ...]}
  def save_file(opts) do
    build(:save_file, opts, [
      {:id, :required, &check_text(:id, &1)},
      {:reply, :required, &check_reply/1},
      {:title, :required, &check_text(:title, &1)},
      {:suggested_name, {:default, nil}, &check_suggested_name/1},
      {:filters, {:default, []}, &check_filters/1}
    ])
  end

  @doc """
  A system notification. With `reply:`, the handler gets `:shown`, then
  `:activated` or `:dismissed`, or an error. Without it nothing is
  delivered.

      iex> {:ok, command} = LiveViewNative.UI.Command.notify(id: "saved", title: "Saved")
      iex> {command.reply, command.params}
      {nil, %{title: "Saved", body: nil}}
  """
  @spec notify(keyword()) :: {:ok, t()} | {:error, [error(), ...]}
  def notify(opts) do
    build(:notify, opts, [
      {:id, :required, &check_text(:id, &1)},
      {:title, :required, &check_text(:title, &1)},
      {:body, {:default, nil}, &check_body/1},
      {:reply, {:default, nil}, &check_optional_reply/1}
    ])
  end

  @doc """
  Sets the window's menu bar. Selections reach the `reply` handler as
  `:on_select` events whose `widget_id` is the action id as a string.

  With `keymap:` (a `LiveViewNative.UI.Action.Keymap`), each menu item
  shows its action's effective hotkey on the running platform as a native
  shortcut. Every menu action must then be in the keymap (`:not_in_keymap`),
  so each shortcut can be remapped and turned off (WCAG 2.1.4). The label
  and enabled state still come from the actions in `menus`. After
  `Keymap.remap/4`, `disable/3` or `set_enabled/3`, send `set_menu` again
  with the new keymap and actions. The command never reads the platform.

      iex> alias LiveViewNative.UI.{Action, Command}
      iex> alias LiveViewNative.UI.Action.Keymap
      iex> open = Action.new!(id: :open, label: "Open", hotkeys: %{default: "Mod+O"})
      iex> {:ok, keymap} = Keymap.new([open])
      iex> {:ok, command} = Command.set_menu(reply: "menu", keymap: keymap, menus: [%{label: "File", items: [open]}])
      iex> command.params.keymap == keymap
      true
  """
  @spec set_menu(keyword()) :: {:ok, t()} | {:error, [error(), ...]}
  def set_menu(opts) do
    with {:ok, command} <-
           build(:set_menu, opts, [
             {:reply, :required, &check_reply/1},
             {:menus, :required, &check_menus/1},
             {:keymap, {:default, nil}, &check_keymap/1},
             {:id, {:default, "menu"}, &check_text(:id, &1)}
           ]),
         {:ok, command} <-
           check_duplicates(command, :menus, Enum.flat_map(command.params.menus, & &1.items)) do
      check_in_keymap(command)
    end
  end

  @doc """
  Removes the menu bar. Delivers nothing, unless `reply:` is given and the
  removal fails.

      iex> {:ok, command} = LiveViewNative.UI.Command.clear_menu()
      iex> {command.kind, command.id, command.reply}
      {:clear_menu, "menu", nil}
  """
  @spec clear_menu(keyword()) :: {:ok, t()} | {:error, [error(), ...]}
  def clear_menu(opts \\ []) do
    build(:clear_menu, opts, [
      {:reply, {:default, nil}, &check_optional_reply/1},
      {:id, {:default, "menu"}, &check_text(:id, &1)}
    ])
  end

  @doc """
  Shows a tray icon with a menu. `tooltip` is required and is the icon's
  accessible name. Selections reach the `reply` handler as `:on_select`
  events.
  """
  @spec set_tray(keyword()) :: {:ok, t()} | {:error, [error(), ...]}
  def set_tray(opts) do
    with {:ok, command} <-
           build(:set_tray, opts, [
             {:reply, :required, &check_reply/1},
             {:icon, :required, &check_icon/1},
             {:tooltip, :required, &check_text(:tooltip, &1)},
             {:items, :required, &check_items(:items, &1)},
             {:id, {:default, "tray"}, &check_text(:id, &1)}
           ]) do
      check_duplicates(command, :items, command.params.items)
    end
  end

  @doc """
  Removes the tray icon. Delivers nothing, unless `reply:` is given and the
  removal fails.
  """
  @spec clear_tray(keyword()) :: {:ok, t()} | {:error, [error(), ...]}
  def clear_tray(opts \\ []) do
    build(:clear_tray, opts, [
      {:reply, {:default, nil}, &check_optional_reply/1},
      {:id, {:default, "tray"}, &check_text(:id, &1)}
    ])
  end

  # -- building ----------------------------------------------------------------------

  defp build(kind, opts, specs) do
    if is_list(opts) and Keyword.keyword?(opts) do
      known = Enum.map(specs, &elem(&1, 0))

      {values, errors} =
        Enum.reduce(specs, {%{}, []}, fn {key, presence, check}, {values, errors} ->
          case {Keyword.fetch(opts, key), presence} do
            {:error, :required} ->
              {values, errors ++ [error(key, :required, "is required")]}

            {:error, {:default, default}} ->
              {Map.put(values, key, default), errors}

            {{:ok, value}, _} ->
              case check.(value) do
                {:ok, value} -> {Map.put(values, key, value), errors}
                {:error, new} -> {values, errors ++ new}
              end
          end
        end)

      unknown =
        for {key, _} <- opts,
            key not in known,
            uniq: true,
            do: error(key, :unknown_option, "is not an option of #{kind}/1")

      case errors ++ unknown do
        [] ->
          {id, values} = Map.pop(values, :id)
          {reply, params} = Map.pop(values, :reply)
          {:ok, %__MODULE__{kind: kind, id: id, reply: reply, params: params}}

        errors ->
          {:error, errors}
      end
    else
      {:error, [error(:opts, :invalid_opts, "options must be a keyword list")]}
    end
  end

  defp error(field, reason, message), do: %{field: field, reason: reason, message: message}

  # -- field checks ------------------------------------------------------------------

  defp check_text(field, value) when is_binary(value) do
    if blank?(value),
      do: {:error, [error(field, :blank, "must not be blank")]},
      else: {:ok, value}
  end

  defp check_text(field, _value),
    do: {:error, [error(field, :invalid, "must be a non-blank string")]}

  defp blank?(value), do: String.trim(value) == ""

  defp check_reply(value) when is_binary(value) do
    if blank?(value),
      do: {:error, [reply_error()]},
      else: {:ok, value}
  end

  defp check_reply(_value), do: {:error, [reply_error()]}

  defp check_optional_reply(nil), do: {:ok, nil}
  defp check_optional_reply(value), do: check_reply(value)

  defp reply_error,
    do: error(:reply, :invalid_reply, "must be a non-blank string naming a handler")

  defp check_boolean(_field, value) when is_boolean(value), do: {:ok, value}
  defp check_boolean(field, _value), do: {:error, [error(field, :invalid, "must be a boolean")]}

  defp check_body(nil), do: {:ok, nil}
  defp check_body(value) when is_binary(value), do: {:ok, value}
  defp check_body(_value), do: {:error, [error(:body, :invalid, "must be a string or nil")]}

  defp check_suggested_name(nil), do: {:ok, nil}

  defp check_suggested_name(value) when is_binary(value) do
    if blank?(value) or String.contains?(value, ["/", "\\", <<0>>]) do
      {:error,
       [error(:suggested_name, :invalid, "must be a non-blank file name without / or \\")]}
    else
      {:ok, value}
    end
  end

  defp check_suggested_name(_value),
    do: {:error, [error(:suggested_name, :invalid, "must be a file name or nil")]}

  defp check_filters(filters) when is_list(filters) do
    {checked, errors} =
      filters
      |> Enum.with_index()
      |> Enum.reduce({[], []}, fn {filter, index}, {checked, errors} ->
        case check_filter(filter, {:filters, index}) do
          {:ok, filter} -> {checked ++ [filter], errors}
          {:error, new} -> {checked, errors ++ new}
        end
      end)

    if errors == [], do: {:ok, checked}, else: {:error, errors}
  end

  defp check_filters(_filters),
    do: {:error, [error(:filters, :invalid, "must be a list of filters")]}

  defp check_filter(filter, field) when is_map(filter) do
    label = Map.get(filter, :label)
    extensions = Map.get(filter, :extensions)

    label_errors =
      cond do
        not is_binary(label) or blank?(label) ->
          [error(field, :missing_label, "needs a non-blank :label")]

        String.contains?(label, "|") ->
          [error(field, :invalid_label, "must have a :label without |")]

        true ->
          []
      end

    extension_errors =
      cond do
        not is_list(extensions) or extensions == [] ->
          [error(field, :empty_extensions, "needs a non-empty list of :extensions")]

        Enum.all?(extensions, &(is_binary(&1) and Regex.match?(@extension, &1))) ->
          []

        true ->
          [
            error(
              field,
              :invalid_extension,
              "has an extension that is not like \"txt\" or \"tar.gz\""
            )
          ]
      end

    case label_errors ++ extension_errors do
      [] -> {:ok, %{label: label, extensions: extensions}}
      errors -> {:error, errors}
    end
  end

  defp check_filter(_filter, field),
    do: {:error, [error(field, :missing_label, "must be a map with :label and :extensions")]}

  defp check_menus([_ | _] = menus) do
    {checked, errors} =
      menus
      |> Enum.with_index()
      |> Enum.reduce({[], []}, fn {menu, index}, {checked, errors} ->
        case check_menu(menu, {:menus, index}) do
          {:ok, menu} -> {checked ++ [menu], errors}
          {:error, new} -> {checked, errors ++ new}
        end
      end)

    if errors == [], do: {:ok, checked}, else: {:error, errors}
  end

  defp check_menus(_menus),
    do: {:error, [error(:menus, :invalid, "must be a non-empty list of menus")]}

  defp check_menu(%{} = menu, field) when not is_struct(menu) do
    label = Map.get(menu, :label)

    label_errors =
      if is_binary(label) and not blank?(label),
        do: [],
        else: [error(field, :blank, "needs a non-blank :label")]

    item_errors =
      case check_items(field, Map.get(menu, :items)) do
        {:ok, _} -> []
        {:error, errors} -> errors
      end

    case label_errors ++ item_errors do
      [] -> {:ok, %{label: label, items: menu.items}}
      errors -> {:error, errors}
    end
  end

  defp check_menu(_menu, field),
    do: {:error, [error(field, :invalid, "must be a map with :label and :items")]}

  # `field` is `:items` for a tray, or `{:menus, index}` for a menu's items.
  defp check_items(field, [_ | _] = items) do
    items
    |> Enum.with_index()
    |> Enum.flat_map(fn
      {%Action{}, _index} ->
        []

      {:separator, _index} ->
        []

      {_other, index} ->
        [
          error(
            item_field(field, index),
            :invalid_item,
            "must be a LiveViewNative.UI.Action or :separator"
          )
        ]
    end)
    |> case do
      [] -> {:ok, items}
      errors -> {:error, errors}
    end
  end

  defp check_items(field, _items),
    do: {:error, [error(field, :invalid_item, "needs a non-empty list of :items")]}

  defp item_field(:items, index), do: {:items, index}
  defp item_field(field, _index), do: field

  defp check_keymap(nil), do: {:ok, nil}
  defp check_keymap(%Keymap{} = keymap), do: {:ok, keymap}

  defp check_keymap(_other),
    do:
      {:error,
       [error(:keymap, :invalid_keymap, "must be a LiveViewNative.UI.Action.Keymap or nil")]}

  # With a keymap, a menu shortcut must be one the user can remap and turn
  # off, so every menu action must be in it (docs/adr/R-064.md, D4).
  defp check_in_keymap(%__MODULE__{params: %{keymap: nil}} = command), do: {:ok, command}

  defp check_in_keymap(%__MODULE__{params: %{keymap: keymap, menus: menus}} = command) do
    errors =
      menus
      |> Enum.with_index()
      |> Enum.flat_map(fn {menu, index} ->
        missing = for %Action{id: id} <- menu.items, Keymap.action(keymap, id) == :error, do: id

        if missing == [],
          do: [],
          else: [
            error(
              {:menus, index},
              :not_in_keymap,
              "has an action that is not in the keymap; add it to the keymap, so its " <>
                "shortcut can be remapped and turned off"
            )
          ]
      end)

    if errors == [], do: {:ok, command}, else: {:error, errors}
  end

  # A selection is reported by action id, so an id must be used once.
  defp check_duplicates(command, field, items) do
    ids = for %Action{id: id} <- items, do: id

    case ids -- Enum.uniq(ids) do
      [] ->
        {:ok, command}

      _repeated ->
        {:error, [error(field, :duplicate_action, "uses the same action id more than once")]}
    end
  end

  defp check_icon(path) when is_binary(path) do
    cond do
      blank?(path) or ".." in Path.split(path) ->
        {:error, [icon_error()]}

      Path.type(path) == :absolute ->
        if File.regular?(path), do: {:ok, path}, else: {:error, [icon_error()]}

      true ->
        case static_dir() do
          {:ok, dir} ->
            full = Path.join(dir, path)
            if File.regular?(full), do: {:ok, full}, else: {:error, [icon_error()]}

          :no_app ->
            {:error, [icon_error()]}

          :error ->
            {:error,
             [
               error(
                 :icon,
                 :no_manifest,
                 "is relative, but no app manifest names the app whose priv/static holds it"
               )
             ]}
        end
    end
  end

  defp check_icon(_path), do: {:error, [icon_error()]}

  defp icon_error,
    do:
      error(
        :icon,
        :icon_not_found,
        "must name an existing file, absolute or relative to the app's priv/static"
      )

  # `:error` when there is no manifest, `:no_app` when the manifest's app is
  # not loaded, so it has no `priv/static`.
  defp static_dir do
    app =
      try do
        LiveViewNative.UI.Project.current().app
      rescue
        _ -> nil
      end

    if is_atom(app) and not is_nil(app) do
      try do
        {:ok, Application.app_dir(app, "priv/static")}
      rescue
        _ -> :no_app
      end
    else
      :error
    end
  end
end
