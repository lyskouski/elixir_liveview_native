defmodule LiveViewNative.UI.Project do
  @moduledoc """
  The app manifest: name, identifier, version, icon, start screen and
  permissions, declared once in the app's `mix.exs`.

  An app declares a `ui:` keyword list in `project/0`. This is the block of
  `examples/counter`:

      def project do
        [
          app: :counter,
          version: "0.1.0",
          # ...
          ui: [
            name: "Counter",
            id: "dev.phexalia.counter",
            icon: "assets/icon.svg",
            start: "/",
            router: CounterWeb.Router,
            permissions: []
          ]
        ]
      end

  Every platform reads the app's identity from here: the page title on the
  Web today, and the window title, desktop entry, Android label and iOS
  bundle name in later packaging items.

  ## Rules

  `load/1` checks every rule and returns all errors together. Each error has
  the `:field` it is about and a message that names the field and the rule.
  Messages never contain the value that was given, so they can be logged.

    * `:ui`: the project config is a keyword list, and its `:ui` value is a
      keyword list with no unknown and no repeated keys. A typo such as
      `permisions:` is an error, never silently ignored. `version:` inside
      `ui:` is an error too: the version is always the `mix.exs` `:version`.
    * `:app`: the project's `:app` is an atom.
    * `:name`: the display name, a string that is not blank.
    * `:id`: a reverse-DNS identifier matching
      `^[a-z][a-z0-9]*(\\.[a-z][a-z0-9_]*)+$`, such as `"dev.phexalia.counter"`.
      It is valid as an Android application id, an Apple bundle id and a
      Flatpak or snap style id.
    * `:version`: the project's `:version`, in `MAJOR.MINOR.PATCH` form.
    * `:icon`: a relative path, with no `..` segment, to an `.svg` file under
      the project root. Its `<svg>` tag has a `viewBox` of four numbers with
      equal width and height greater than 0. Later packaging items make each
      platform's raster sizes from it.
    * `:start`: the path of the start screen, starting with `/`, which
      matches a `GET` route of `router`.
    * `:router`: the app's Phoenix router module, loaded.
    * `:permissions`: a keyword list of `permission: "reason shown to the
      user"`, `[]` by default. Permissions come from `permissions/0`. A
      reason is required because iOS and Android show it to the user.

  Mapping `permissions` to Android manifest entries, iOS `Info.plist` keys or
  snap plugs belongs to each packaging item, not to this module.

  ## At run time

  `current/0` returns the manifest of the running app. `mix ui.run` and the
  `sys.config` written by `mix ui.package` put it in the application env, so
  it is there in a release, where `mix.exs` is not. When an app is started
  another way (`mix phx.server`, `iex -S mix`, `mix test`), `current/0` loads
  the manifest from the Mix project once and caches it.
  """

  @enforce_keys [:app, :name, :id, :version, :icon, :start, :router, :permissions]
  defstruct [:app, :name, :id, :version, :icon, :start, :router, permissions: []]

  @type permission :: :network | :camera | :microphone | :location | :notifications | :files

  @type t :: %__MODULE__{
          app: atom(),
          name: String.t(),
          id: String.t(),
          version: String.t(),
          icon: String.t(),
          start: String.t(),
          router: module(),
          permissions: [{permission(), String.t()}]
        }

  @type error :: %{
          field: :ui | :app | :name | :id | :version | :icon | :start | :router | :permissions,
          message: String.t()
        }

  @permissions [:network, :camera, :microphone, :location, :notifications, :files]
  @ui_keys [:name, :id, :icon, :start, :router, :permissions]
  @field_order [:ui, :app, :name, :id, :version, :icon, :start, :router, :permissions]
  @id_regex ~r/\A[a-z][a-z0-9]*(\.[a-z][a-z0-9_]*)+\z/
  @version_regex ~r/\A\d+\.\d+\.\d+\z/
  @icon_bytes 65_536

  @doc """
  Returns the fixed list of permissions an app may ask for.

      iex> LiveViewNative.UI.Project.permissions()
      [:network, :camera, :microphone, :location, :notifications, :files]
  """
  @spec permissions() :: [permission(), ...]
  def permissions, do: @permissions

  @doc """
  Loads and validates the manifest from a Mix project config, such as
  `Mix.Project.config()`. The same as `load(mix_config, [])`.
  """
  @spec load(term()) :: {:ok, t()} | {:error, [error(), ...]}
  def load(mix_config), do: load(mix_config, [])

  @doc """
  Loads and validates the manifest from a Mix project config.

  Returns `{:ok, %LiveViewNative.UI.Project{}}` or `{:error, errors}`, where
  `errors` lists every broken rule in the field order of the struct. It never
  raises, for any term, and creates no atoms.

  ## Options

    * `:root` - the directory `icon` is relative to. Defaults to the current
      working directory.
  """
  @spec load(term(), keyword()) :: {:ok, t()} | {:error, [error(), ...]}
  def load(mix_config, opts) do
    result =
      if Keyword.keyword?(mix_config) do
        validate(mix_config, root(opts))
      else
        [error(:ui, "the Mix project config must be a keyword list")]
      end

    case result do
      {:ok, project} -> {:ok, project}
      errors -> {:error, Enum.sort_by(errors, &field_index(&1.field))}
    end
  rescue
    _ -> {:error, [error(:ui, "the manifest could not be read")]}
  end

  @doc """
  Returns the manifest of the running app.

  It reads `Application.get_env(:live_view_native, :project)`, which
  `mix ui.run` and the `sys.config` of `mix ui.package` write. When that is
  unset and a Mix project is loaded, it loads that project's `ui:` once and
  caches it in the same env key.

  Raises `RuntimeError` when there is no manifest, or when the Mix project's
  manifest is invalid. The message lists the errors.
  """
  @spec current() :: t()
  def current do
    case Application.get_env(:live_view_native, :project) do
      %__MODULE__{} = project ->
        project

      env when is_list(env) and env != [] ->
        struct!(__MODULE__, env)

      _ ->
        from_mix_project()
    end
  end

  @doc false
  @spec to_env(t()) :: keyword()
  def to_env(%__MODULE__{} = project) do
    [
      app: project.app,
      name: project.name,
      id: project.id,
      version: project.version,
      icon: project.icon,
      start: project.start,
      router: project.router,
      permissions: project.permissions
    ]
  end

  # current/0

  defp from_mix_project do
    if Code.ensure_loaded?(Mix.Project) and Mix.Project.get() != nil do
      case load(Mix.Project.config()) do
        {:ok, project} ->
          Application.put_env(:live_view_native, :project, to_env(project))
          project

        {:error, errors} ->
          raise RuntimeError, missing_message(errors)
      end
    else
      raise RuntimeError, missing_message([])
    end
  end

  defp missing_message(errors) do
    base =
      "no app manifest found. Declare `ui:` in the project/0 of mix.exs and start " <>
        "the app with `mix ui.run`, or build it with `mix ui.package`"

    case errors do
      [] -> base
      errors -> base <> ". The manifest is invalid:\n" <> format_errors(errors)
    end
  end

  @doc false
  @spec format_errors([error()]) :: String.t()
  def format_errors(errors) do
    Enum.map_join(errors, "\n", fn %{field: field, message: message} ->
      "ui.#{field}: #{message}"
    end)
  end

  # load/2

  defp field_index(field), do: Enum.find_index(@field_order, &(&1 == field))

  defp root(opts) do
    case Keyword.keyword?(opts) && Keyword.get(opts, :root) do
      root when is_binary(root) -> root
      _ -> File.cwd!()
    end
  end

  defp validate(mix_config, root) do
    {ui, ui_errors} = ui(Keyword.get(mix_config, :ui))
    app = Keyword.get(mix_config, :app)
    version = Keyword.get(mix_config, :version)

    router_errors = check_router(Keyword.get(ui, :router, :__missing__))

    errors =
      ui_errors ++
        check_app(app) ++
        check_name(Keyword.get(ui, :name, :__missing__)) ++
        check_id(Keyword.get(ui, :id, :__missing__)) ++
        check_version(version) ++
        check_icon(Keyword.get(ui, :icon, :__missing__), root) ++
        check_start(Keyword.get(ui, :start, :__missing__), ui[:router], router_errors) ++
        router_errors ++
        check_permissions(Keyword.get(ui, :permissions, []))

    case errors do
      [] ->
        {:ok,
         %__MODULE__{
           app: app,
           name: ui[:name],
           id: ui[:id],
           version: version,
           icon: ui[:icon],
           start: ui[:start],
           router: ui[:router],
           permissions: ui[:permissions] || []
         }}

      errors ->
        errors
    end
  end

  defp ui(nil), do: {[], [error(:ui, "ui is missing; declare a ui: keyword list in project/0")]}

  defp ui(ui) do
    if Keyword.keyword?(ui) do
      keys = Keyword.keys(ui)

      errors =
        cond do
          :version in keys ->
            [
              error(
                :ui,
                "ui must not contain version; the version comes from the mix.exs :version"
              )
            ]

          Enum.any?(keys, &(&1 not in @ui_keys)) ->
            [
              error(
                :ui,
                "ui has an unknown key; the allowed keys are: " <>
                  Enum.map_join(@ui_keys, ", ", &Atom.to_string/1)
              )
            ]

          true ->
            []
        end

      errors =
        if length(Enum.uniq(keys)) != length(keys),
          do: errors ++ [error(:ui, "ui must not repeat a key")],
          else: errors

      {ui, errors}
    else
      {[], [error(:ui, "ui must be a keyword list")]}
    end
  end

  defp check_app(app) when is_atom(app) and app not in [nil, true, false], do: []
  defp check_app(_), do: [error(:app, "app must be the atom name of the OTP application")]

  defp check_name(name) when is_binary(name) do
    if String.valid?(name) and String.trim(name) != "",
      do: [],
      else: [error(:name, "name must be a non-blank string")]
  end

  defp check_name(:__missing__), do: [error(:name, "name is missing; it is the display name")]
  defp check_name(_), do: [error(:name, "name must be a non-blank string")]

  defp check_id(id) when is_binary(id) do
    if Regex.match?(@id_regex, id), do: [], else: id_error()
  end

  defp check_id(:__missing__), do: [error(:id, "id is missing; it is a reverse-DNS identifier")]
  defp check_id(_), do: id_error()

  defp id_error do
    [
      error(
        :id,
        "id must be a reverse-DNS identifier such as dev.example.app: lower-case " <>
          "segments separated by single dots, each starting with a letter"
      )
    ]
  end

  defp check_version(version) when is_binary(version) do
    if Regex.match?(@version_regex, version), do: [], else: version_error()
  end

  defp check_version(_), do: version_error()

  defp version_error do
    [error(:version, "version in mix.exs must be MAJOR.MINOR.PATCH, such as 1.0.0")]
  end

  defp check_icon(:__missing__, _root),
    do: [error(:icon, "icon is missing; it is the path of a square SVG file")]

  defp check_icon(icon, root) when is_binary(icon) do
    cond do
      not String.valid?(icon) or icon == "" or Path.type(icon) != :relative or
          ".." in Path.split(icon) ->
        [error(:icon, "icon must be a relative path inside the project, with no .. segment")]

      String.downcase(Path.extname(icon)) != ".svg" ->
        [error(:icon, "icon is not an SVG file; it must have the .svg extension")]

      not File.regular?(Path.join(root, icon)) ->
        [error(:icon, "icon file not found under the project root")]

      true ->
        check_svg(Path.join(root, icon))
    end
  end

  defp check_icon(_, _root), do: [error(:icon, "icon must be a path string")]

  defp check_svg(path) do
    with {:ok, head} <- read_head(path),
         [tag] <- Regex.run(~r/<svg\b[^>]*>/, head) || :not_svg,
         [_, _, box] <-
           Regex.run(~r/\sviewBox\s*=\s*(["'])([^"']*)\1/, tag) || :no_view_box do
      if square_view_box?(box),
        do: [],
        else: [error(:icon, "icon is not square; its viewBox width and height must be equal")]
    else
      :not_svg -> [error(:icon, "icon is not an SVG; no <svg> tag found")]
      :no_view_box -> [error(:icon, "icon has no viewBox; a square viewBox is required")]
      _ -> [error(:icon, "icon file could not be read")]
    end
  end

  defp read_head(path) do
    case File.open(path, [:read, :binary], &IO.binread(&1, @icon_bytes)) do
      {:ok, data} when is_binary(data) -> {:ok, data}
      _ -> :error
    end
  end

  defp square_view_box?(box) do
    numbers =
      box
      |> String.split(~r/[\s,]+/, trim: true)
      |> Enum.map(&parse_number/1)

    case numbers do
      [x, y, w, h] when is_number(x) and is_number(y) and is_number(w) and is_number(h) ->
        w > 0 and w == h

      _ ->
        false
    end
  end

  defp parse_number(string) do
    case Float.parse(string) do
      {number, ""} -> number
      _ -> nil
    end
  end

  defp check_router(:__missing__),
    do: [error(:router, "router is missing; it is the app's Phoenix router module")]

  defp check_router(router) when is_atom(router) do
    if Code.ensure_loaded?(router) and function_exported?(router, :__routes__, 0),
      do: [],
      else: [error(:router, "router must be a compiled Phoenix router module")]
  end

  defp check_router(_), do: [error(:router, "router must be a Phoenix router module")]

  defp check_start(:__missing__, _router, _router_errors),
    do: [error(:start, "start is missing; it is the path of the start screen, such as /")]

  defp check_start(start, router, router_errors) when is_binary(start) do
    cond do
      not String.valid?(start) or not String.starts_with?(start, "/") ->
        [error(:start, "start must be a path starting with /")]

      router_errors != [] ->
        [error(:start, "start could not be checked because router is invalid")]

      route?(router, start) ->
        []

      true ->
        [error(:start, "start must match a GET route of router")]
    end
  end

  defp check_start(_, _router, _router_errors),
    do: [error(:start, "start must be a path starting with /")]

  defp route?(router, path) do
    Phoenix.Router.route_info(router, "GET", path, "localhost") != :error
  rescue
    _ -> false
  catch
    _, _ -> false
  end

  defp check_permissions(permissions) do
    if Keyword.keyword?(permissions) do
      keys = Keyword.keys(permissions)

      unknown =
        if Enum.any?(keys, &(&1 not in @permissions)),
          do: [
            error(
              :permissions,
              "permissions has an unknown permission; the allowed permissions are: " <>
                Enum.map_join(@permissions, ", ", &Atom.to_string/1)
            )
          ],
          else: []

      repeated =
        if length(Enum.uniq(keys)) != length(keys),
          do: [error(:permissions, "permissions must not repeat a permission")],
          else: []

      reasons =
        if Enum.all?(permissions, fn {_, reason} -> reason?(reason) end),
          do: [],
          else: [
            error(
              :permissions,
              "every permission needs a reason: a non-blank string shown to the user"
            )
          ]

      unknown ++ repeated ++ reasons
    else
      [
        error(
          :permissions,
          "permissions must be a keyword list of permission: \"reason shown to the user\""
        )
      ]
    end
  end

  defp reason?(reason) when is_binary(reason),
    do: String.valid?(reason) and String.trim(reason) != ""

  defp reason?(_), do: false

  defp error(field, message), do: %{field: field, message: message}
end
