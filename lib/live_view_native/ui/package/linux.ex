defmodule LiveViewNative.UI.Package.Linux do
  @moduledoc """
  The Linux parts of `mix ui.package linux` (`docs/adr/R-042.md`, D8).

  The package is a tarball with one top-level directory `<app>-<version>/`
  that holds the self-contained Mix release (`bin/`, `erts-*/`, `lib/`,
  `releases/`) and these extra files:

    * `bin/<app>-desktop` - a POSIX `sh` script that starts the app in its
      desktop window (`launcher_script/1`). It works from any directory,
      after the directory is moved, and through a symlink.
    * `share/applications/<id>.desktop` - the menu entry
      (`desktop_entry/1`).
    * `share/icons/hicolor/scalable/apps/<id>.svg` - the manifest icon,
      copied unchanged.

  `desktop_entry/1`, `launcher_script/1`, `arch/1` and `paths/3` are pure.
  `write_files/2` and `write_tarball/3` write to disk. Nothing in this
  module calls Mix, so Snap and Flatpak packaging (R-097 to R-099) can reuse
  it.
  """

  alias LiveViewNative.UI.Project

  @app_name ~r/\A[a-z][a-z0-9_]*\z/

  @typedoc "The paths of a Linux package, as returned by `paths/3`."
  @type paths :: %{
          dir: Path.t(),
          top: String.t(),
          desktop_file: Path.t(),
          icon: Path.t(),
          script: Path.t(),
          tarball: Path.t()
        }

  @doc """
  Returns the content of the `.desktop` file of `project`.

  The keys follow the Desktop Entry Specification 1.5. `Name` is the
  manifest `name`, which is also the accessible name of the menu entry,
  with `\\`, newline, tab and carriage return escaped as `\\\\`, `\\n`,
  `\\t` and `\\r`. `Exec` is the bare name of `bin/<app>-desktop`, because
  the package can be unpacked anywhere. `Icon` is the manifest `id`.

      iex> project = %LiveViewNative.UI.Project{
      ...>   app: :counter, name: "Counter", id: "dev.livien.counter", version: "0.1.0",
      ...>   icon: "assets/icon.svg", start: "/", router: nil, permissions: []
      ...> }
      iex> LiveViewNative.UI.Package.Linux.desktop_entry(project) |> String.split("\\n", trim: true)
      ["[Desktop Entry]", "Type=Application", "Version=1.5", "Name=Counter",
       "Exec=counter-desktop", "Icon=dev.livien.counter", "Terminal=false",
       "Categories=Utility;", "StartupNotify=true"]
  """
  @spec desktop_entry(Project.t()) :: String.t()
  def desktop_entry(%Project{app: app, name: name, id: id}) do
    Enum.map_join(
      [
        "[Desktop Entry]",
        "Type=Application",
        "Version=1.5",
        "Name=" <> escape_value(name),
        "Exec=" <> script_name(app),
        "Icon=" <> escape_value(id),
        "Terminal=false",
        "Categories=Utility;",
        "StartupNotify=true"
      ],
      &(&1 <> "\n")
    )
  end

  # The escapes of the specification's "string" value type. The backslash
  # is replaced first, so the other escapes are not escaped again.
  defp escape_value(value) do
    value
    |> String.replace("\\", "\\\\")
    |> String.replace("\n", "\\n")
    |> String.replace("\t", "\\t")
    |> String.replace("\r", "\\r")
  end

  @doc """
  Returns the file name of the launcher script of `app`: `<app>-desktop`.
  """
  @spec script_name(atom()) :: String.t()
  def script_name(app) when is_atom(app), do: "#{valid_app!(app)}-desktop"

  @doc """
  Returns the POSIX `sh` script `bin/<app>-desktop`.

  It resolves its own directory through any chain of symlinks, turns the
  Erlang distribution off (`RELEASE_DISTRIBUTION=none`) and replaces itself
  with the release started by `bin/<app> eval`, which runs
  `LiveViewNative.UI.Desktop.Launcher.run/1`. `eval` boots only Kernel,
  STDLIB and Elixir, so the app starts after the desktop runtime.

  Raises `ArgumentError` when `app` is not a lower-case Erlang atom name
  (letters, digits and `_`), because the name is put into generated code.
  """
  @spec launcher_script(atom()) :: String.t()
  def launcher_script(app) when is_atom(app) do
    app = valid_app!(app)

    """
    #!/bin/sh
    # Starts #{app} in its desktop window (docs/adr/R-042.md).
    set -e
    self=$0
    while [ -h "$self" ]; do
      link=$(readlink "$self")
      case $link in
        /*) self=$link ;;
        *) self=$(dirname "$self")/$link ;;
      esac
    done
    bin=$(CDPATH= cd -- "$(dirname -- "$self")" && pwd -P)
    RELEASE_DISTRIBUTION=none
    export RELEASE_DISTRIBUTION
    exec "$bin/#{app}" eval "LiveViewNative.UI.Desktop.Launcher.run(:#{app})"
    """
  end

  defp valid_app!(app) do
    name = Atom.to_string(app)

    if Regex.match?(@app_name, name) do
      name
    else
      raise ArgumentError,
            "the app name #{inspect(app)} cannot be used in a launcher script; " <>
              "expected lower-case letters, digits and _"
    end
  end

  @doc """
  Maps `:erlang.system_info(:system_architecture)`, as a string, to the
  architecture name of the tarball.

      iex> LiveViewNative.UI.Package.Linux.arch("x86_64-pc-linux-gnu")
      {:ok, "x86_64"}
      iex> LiveViewNative.UI.Package.Linux.arch("aarch64-unknown-linux-gnu")
      {:ok, "aarch64"}
  """
  @spec arch(String.t()) :: {:ok, String.t()} | {:error, String.t()}
  def arch(system_architecture) when is_binary(system_architecture) do
    case system_architecture |> String.split("-", parts: 2) |> hd() do
      cpu when cpu in ["x86_64", "amd64"] ->
        {:ok, "x86_64"}

      cpu when cpu in ["aarch64", "arm64"] ->
        {:ok, "aarch64"}

      _ ->
        {:error,
         "mix ui.package linux supports x86_64 and aarch64; this machine is #{system_architecture}"}
    end
  end

  @doc """
  Returns the paths of the package of `project` (or `{app, version}`) under
  `build_path`, for the architecture `arch`. Pure.

      iex> LiveViewNative.UI.Package.Linux.paths("/b", {:counter, "0.1.0"}, "x86_64").tarball
      "/b/ui/linux/counter-0.1.0-linux-x86_64.tar.gz"

  With `{app, version}` the `:desktop_file` and `:icon` keys are `nil`,
  because they need the manifest `id`.
  """
  @spec paths(Path.t(), Project.t() | {atom(), String.t()}, String.t()) :: paths()
  def paths(build_path, %Project{app: app, version: version, id: id}, arch) do
    dir = Path.join([build_path, "ui", "linux", "#{app}-#{version}"])

    %{
      paths(build_path, {app, version}, arch)
      | desktop_file: Path.join([dir, "share", "applications", "#{id}.desktop"]),
        icon: Path.join([dir, "share", "icons", "hicolor", "scalable", "apps", "#{id}.svg"])
    }
  end

  def paths(build_path, {app, version}, arch) when is_atom(app) and is_binary(version) do
    top = "#{app}-#{version}"
    parent = Path.join([build_path, "ui", "linux"])
    dir = Path.join(parent, top)

    %{
      dir: dir,
      top: top,
      desktop_file: nil,
      icon: nil,
      script: Path.join([dir, "bin", script_name(app)]),
      tarball: Path.join(parent, "#{top}-linux-#{arch}.tar.gz")
    }
  end

  @doc """
  Writes `bin/<app>-desktop` (mode `0o755`), the `.desktop` file (mode
  `0o644`) and a byte-identical copy of the manifest icon into the release
  directory `dir`. The icon is read from `project.icon`, relative to
  `root` (the project directory, by default the current directory).

  Returns `:ok` or `{:error, line}`.
  """
  @spec write_files(Project.t(), Path.t(), Path.t()) :: :ok | {:error, String.t()}
  def write_files(%Project{} = project, dir, root \\ File.cwd!()) do
    script = Path.join([dir, "bin", script_name(project.app)])
    desktop_file = Path.join([dir, "share", "applications", "#{project.id}.desktop"])
    icon = Path.join([dir, "share", "icons", "hicolor", "scalable", "apps", "#{project.id}.svg"])
    source_icon = Path.expand(project.icon, root)

    with :ok <- write(script, launcher_script(project.app), 0o755),
         :ok <- write(desktop_file, desktop_entry(project), 0o644),
         :ok <- mkdir(Path.dirname(icon)),
         :ok <- copy(source_icon, icon) do
      :ok
    end
  end

  defp write(path, content, mode) do
    with :ok <- mkdir(Path.dirname(path)),
         :ok <- wrap(File.write(path, content), path),
         :ok <- wrap(File.chmod(path, mode), path) do
      :ok
    end
  end

  defp mkdir(dir), do: wrap(File.mkdir_p(dir), dir)

  defp copy(source, target) do
    case File.cp(source, target) do
      :ok -> :ok
      {:error, reason} -> {:error, "cannot copy #{source}: #{:file.format_error(reason)}"}
    end
  end

  defp wrap(:ok, _path), do: :ok

  defp wrap({:error, reason}, path),
    do: {:error, "cannot write #{path}: #{:file.format_error(reason)}"}

  @doc """
  Writes the directory `dir` into the gzip-compressed tarball `tarball`,
  under the top-level name `top`. File modes are kept, so the scripts and
  the ERTS binaries stay executable.

  Returns `:ok` or `{:error, line}`.
  """
  @spec write_tarball(Path.t(), String.t(), Path.t()) :: :ok | {:error, String.t()}
  def write_tarball(dir, top, tarball) do
    _ = File.rm(tarball)

    with :ok <- mkdir(Path.dirname(tarball)),
         {:ok, tar} <- open_tar(tarball) do
      result = :erl_tar.add(tar, String.to_charlist(dir), String.to_charlist(top), [])
      closed = :erl_tar.close(tar)

      case {result, closed} do
        {:ok, :ok} ->
          :ok

        {{:error, reason}, _} ->
          {:error, "cannot write #{tarball}: #{:erl_tar.format_error(reason)}"}

        {_, {:error, reason}} ->
          {:error, "cannot write #{tarball}: #{:erl_tar.format_error(reason)}"}
      end
    end
  end

  defp open_tar(tarball) do
    case :erl_tar.open(String.to_charlist(tarball), [:write, :compressed]) do
      {:ok, tar} -> {:ok, tar}
      {:error, reason} -> {:error, "cannot write #{tarball}: #{:erl_tar.format_error(reason)}"}
    end
  end
end
