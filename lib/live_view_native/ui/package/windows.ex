defmodule LiveViewNative.UI.Package.Windows do
  @moduledoc """
  The Windows parts of `mix ui.package windows` (`docs/adr/R-043.md`, D6
  and D7).

  The package is a zip with one top-level folder `<app>-<version>/` that
  holds the self-contained Mix release (`bin\\<app>.bat`, `erts-*\\`,
  `lib\\`, `releases\\`) and these extra files:

    * `bin\\<app>-desktop.cmd` - a `cmd` script that starts the app in its
      desktop window (`launcher_script/1`). It works from any folder and
      after the folder is moved.
    * `share\\icons\\<id>.svg` - the manifest icon, copied unchanged.

  `launcher_script/1`, `script_name/1`, `arch/1` and `paths/3` are pure.
  `locate_loader/2` only lists folders. `write_files/3` and `write_zip/3`
  write to disk. Nothing in this
  module calls Mix, so the Microsoft Store package (R-100) can reuse it.
  """

  alias LiveViewNative.UI.Project

  @app_name ~r/\A[a-z][a-z0-9_]*\z/
  # Characters that cmd treats as special inside a `set "..."` line or a
  # quoted argument. `!` matters only under delayed expansion.
  @cmd_special ["%", "^", "&", "|", "<", ">", "\"", "!"]
  @loader "webview2loader.dll"

  @typedoc "The paths of a Windows package, as returned by `paths/3`."
  @type paths :: %{
          dir: Path.t(),
          top: String.t(),
          script: Path.t(),
          icon: Path.t() | nil,
          zip: Path.t()
        }

  @typedoc "The inputs of `arch/1`."
  @type arch_input :: %{
          system_architecture: String.t(),
          wordsize: pos_integer(),
          processor_architecture: String.t()
        }

  @doc """
  Returns the file name of the launcher script of `app`:
  `<app>-desktop.cmd`.

      iex> LiveViewNative.UI.Package.Windows.script_name(:counter)
      "counter-desktop.cmd"
  """
  @spec script_name(atom()) :: String.t()
  def script_name(app) when is_atom(app), do: "#{valid_app!(app)}-desktop.cmd"

  @doc """
  Returns the `cmd` script `bin\\<app>-desktop.cmd` of `project`, with CRLF
  line endings.

  The script:

    * finds its own folder with `%~dp0`, so it works from any current
      folder and after the package folder is moved;
    * sets `RELEASE_DISTRIBUTION=none`, so the VM stays off the network;
    * sets `WEBVIEW2_USER_DATA_FOLDER` to `%LOCALAPPDATA%\\<id>\\WebView2`
      when that variable is unset and `LOCALAPPDATA` is set, so WebView2
      never writes into the package folder;
    * runs `LiveViewNative.UI.Desktop.Launcher.run/1` under
      `bin\\<app>.bat eval` and passes its exit code on with `exit /b`.

  Raises `ArgumentError` when `app` is not a lower-case Erlang atom name, or
  when `id` holds a character that `cmd` treats as special (`%`, `^`, `&`,
  `|`, `<`, `>`, `"` or `!`), because both are put into generated code.
  """
  @spec launcher_script(Project.t()) :: String.t()
  def launcher_script(%Project{app: app, id: id}) do
    app = valid_app!(app)
    id = valid_id!(id)

    [
      "@echo off",
      "rem Starts #{app} in its desktop window (docs/adr/R-043.md).",
      "setlocal",
      "set \"RELEASE_DISTRIBUTION=none\"",
      "if not defined WEBVIEW2_USER_DATA_FOLDER if defined LOCALAPPDATA " <>
        "set \"WEBVIEW2_USER_DATA_FOLDER=%LOCALAPPDATA%\\#{id}\\WebView2\"",
      "call \"%~dp0#{app}.bat\" eval \"LiveViewNative.UI.Desktop.Launcher.run(:#{app})\"",
      "exit /b %ERRORLEVEL%"
    ]
    |> Enum.map_join(&(&1 <> "\r\n"))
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

  defp valid_id!(id) when is_binary(id) and id != "" do
    if String.contains?(id, @cmd_special) or String.contains?(id, ["\r", "\n"]) do
      raise ArgumentError,
            "the id #{inspect(id)} cannot be used in a launcher script; " <>
              "it holds a character that cmd treats as special (% ^ & | < > \" !)"
    else
      id
    end
  end

  defp valid_id!(id) do
    raise ArgumentError, "the id #{inspect(id)} cannot be used in a launcher script"
  end

  @doc """
  Returns the architecture name of the zip, from the VM that builds it.

  On Windows `:erlang.system_info(:system_architecture)` is only `"win32"`,
  so the word size and `PROCESSOR_ARCHITECTURE` (as the VM process sees it)
  decide. A `system_architecture` that starts with a CPU name, as a future
  OTP may report, is used first.

      iex> LiveViewNative.UI.Package.Windows.arch(%{
      ...>   system_architecture: "win32", wordsize: 8, processor_architecture: "AMD64"
      ...> })
      {:ok, "x86_64"}
      iex> LiveViewNative.UI.Package.Windows.arch(%{
      ...>   system_architecture: "win32", wordsize: 8, processor_architecture: "ARM64"
      ...> })
      {:ok, "aarch64"}
  """
  @spec arch(arch_input()) :: {:ok, String.t()} | {:error, String.t()}
  def arch(%{
        system_architecture: system_architecture,
        wordsize: wordsize,
        processor_architecture: processor_architecture
      })
      when is_binary(system_architecture) and is_integer(wordsize) and
             is_binary(processor_architecture) do
    cpu = system_architecture |> String.split("-", parts: 2) |> hd() |> String.downcase()

    case cpu_arch(cpu) || processor_arch(wordsize, String.upcase(processor_architecture)) do
      nil ->
        {:error,
         "mix ui.package windows supports x86_64 and aarch64; this machine is " <>
           "#{system_architecture}, #{wordsize * 8}-bit, " <>
           "PROCESSOR_ARCHITECTURE=#{processor_architecture}"}

      arch ->
        {:ok, arch}
    end
  end

  # The CPU part of a system architecture triple, as a future OTP may report.
  defp cpu_arch(cpu) when cpu in ["x86_64", "amd64"], do: "x86_64"
  defp cpu_arch(cpu) when cpu in ["aarch64", "arm64"], do: "aarch64"
  defp cpu_arch(_cpu), do: nil

  # PROCESSOR_ARCHITECTURE of a 64-bit VM, as the VM process sees it.
  defp processor_arch(8, "AMD64"), do: "x86_64"
  defp processor_arch(8, "ARM64"), do: "aarch64"
  defp processor_arch(_wordsize, _processor_architecture), do: nil

  @doc """
  Returns the paths of the package of `project` (or `{app, version}`) under
  `build_path`, for the architecture `arch`. Pure.

      iex> LiveViewNative.UI.Package.Windows.paths("/b", {:counter, "0.1.0"}, "x86_64").zip
      "/b/ui/windows/counter-0.1.0-windows-x86_64.zip"

  With `{app, version}` the `:icon` key is `nil`, because it needs the
  manifest `id`.
  """
  @spec paths(Path.t(), Project.t() | {atom(), String.t()}, String.t()) :: paths()
  def paths(build_path, %Project{app: app, version: version, id: id}, arch) do
    paths = paths(build_path, {app, version}, arch)
    %{paths | icon: Path.join([paths.dir, "share", "icons", "#{id}.svg"])}
  end

  def paths(build_path, {app, version}, arch) when is_atom(app) and is_binary(version) do
    top = "#{app}-#{version}"
    parent = Path.join([build_path, "ui", "windows"])
    dir = Path.join(parent, top)

    %{
      dir: dir,
      top: top,
      script: Path.join([dir, "bin", script_name(app)]),
      icon: nil,
      zip: Path.join(parent, "#{top}-windows-#{arch}.zip")
    }
  end

  @doc """
  Finds `WebView2Loader.dll`, with any case, for the release in
  `release_dir` built by the Erlang/OTP installation at `otp_root`.

  Returns `{:in_release, path}` when the release has it anywhere,
  `{:copy_from, path}` when only the installation has it (under
  `lib/wx-*/priv`, `bin` or `erts-*/bin`), and `:missing` otherwise. It
  only lists folders and changes nothing.
  """
  @spec locate_loader(Path.t(), Path.t()) ::
          {:in_release, Path.t()} | {:copy_from, Path.t()} | :missing
  def locate_loader(release_dir, otp_root) do
    in_release = find_loader(release_dir, :deep)

    in_otp =
      Enum.find_value(
        Enum.map(subdirs(Path.join(otp_root, "lib"), "wx-"), &{Path.join(&1, "priv"), :deep}) ++
          [{Path.join(otp_root, "bin"), :flat}] ++
          Enum.map(subdirs(otp_root, "erts-"), &{Path.join(&1, "bin"), :flat}),
        fn {dir, depth} -> find_loader(dir, depth) end
      )

    cond do
      in_release -> {:in_release, in_release}
      in_otp -> {:copy_from, in_otp}
      true -> :missing
    end
  end

  # The folders are listed with File.ls/1, never with Path.wildcard/2: on
  # Windows the paths hold backslashes (for example from System.tmp_dir!/0
  # or %TEMP%), which a wildcard pattern reads as escape characters.
  defp find_loader(dir, depth) do
    entries = dir |> list() |> Enum.map(&Path.join(dir, &1))

    found =
      Enum.find(entries, &(String.downcase(Path.basename(&1)) == @loader and File.regular?(&1)))

    cond do
      found -> found
      depth == :deep -> Enum.find_value(entries, &(File.dir?(&1) && find_loader(&1, :deep)))
      true -> nil
    end
  end

  defp subdirs(dir, prefix) do
    for name <- list(dir),
        String.starts_with?(name, prefix),
        path = Path.join(dir, name),
        File.dir?(path),
        do: path
  end

  defp list(dir) do
    case File.ls(dir) do
      {:ok, names} -> Enum.sort(names)
      {:error, _} -> []
    end
  end

  @doc """
  Writes `bin\\<app>-desktop.cmd` and a byte-identical copy of the manifest
  icon, `share\\icons\\<id>.svg`, into the release folder `dir`. The icon
  is read from `project.icon`, relative to `root` (the project folder, by
  default the current folder). The script is written as bytes, so its CRLF
  line endings are kept.

  Returns `:ok` or `{:error, line}`.
  """
  @spec write_files(Project.t(), Path.t(), Path.t()) :: :ok | {:error, String.t()}
  def write_files(%Project{} = project, dir, root \\ File.cwd!()) do
    script = Path.join([dir, "bin", script_name(project.app)])
    icon = Path.join([dir, "share", "icons", "#{project.id}.svg"])
    source_icon = Path.expand(project.icon, root)

    with :ok <- mkdir(Path.dirname(script)),
         :ok <- wrap(File.write(script, launcher_script(project)), script),
         :ok <- mkdir(Path.dirname(icon)) do
      case File.cp(source_icon, icon) do
        :ok -> :ok
        {:error, reason} -> {:error, "cannot copy #{source_icon}: #{:file.format_error(reason)}"}
      end
    end
  end

  @doc """
  Writes the folder `dir` into the zip `zip` with OTP's `:zip`, so every
  entry starts with `top/`. `top` must be the last part of `dir`, as
  `paths/3` returns it. An earlier zip at that path is replaced.

  Returns `:ok` or `{:error, line}`.
  """
  @spec write_zip(Path.t(), String.t(), Path.t()) :: :ok | {:error, String.t()}
  def write_zip(dir, top, zip) do
    if Path.basename(dir) == top do
      _ = File.rm(zip)

      with :ok <- mkdir(Path.dirname(zip)) do
        create_zip(Path.dirname(dir), top, zip)
      end
    else
      {:error, "cannot write #{zip}: #{dir} is not named #{top}"}
    end
  end

  defp create_zip(parent, top, zip) do
    case :zip.create(String.to_charlist(zip), [String.to_charlist(top)],
           cwd: String.to_charlist(parent)
         ) do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, "cannot write #{zip}: #{inspect(reason)}"}
    end
  end

  defp mkdir(dir), do: wrap(File.mkdir_p(dir), dir)

  defp wrap(:ok, _path), do: :ok

  defp wrap({:error, reason}, path),
    do: {:error, "cannot write #{path}: #{:file.format_error(reason)}"}
end
