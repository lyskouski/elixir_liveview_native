defmodule LiveViewNative.UI.Package.LinuxTest do
  # R-042 (docs/adr/R-042.md, D7 and D8): the pure parts of the Linux
  # package, and the file and tarball writers on temporary directories.
  use ExUnit.Case, async: true

  import Bitwise

  alias LiveViewNative.UI.Package.Linux
  alias LiveViewNative.UI.Project

  doctest Linux

  @fixture_icon Path.expand("../../../fixtures/ui_project/assets/icon.svg", __DIR__)

  @project %Project{
    app: :counter,
    name: "Counter",
    id: "dev.phexalia.counter",
    version: "0.1.0",
    icon: "assets/icon.svg",
    start: "/",
    router: LiveViewNativeTest.UIProject.CounterRouter,
    permissions: []
  }

  @counter_lines [
    "[Desktop Entry]",
    "Type=Application",
    "Version=1.5",
    "Name=Counter",
    "Exec=counter-desktop",
    "Icon=dev.phexalia.counter",
    "Terminal=false",
    "Categories=Utility;",
    "StartupNotify=true"
  ]

  defp tmp_dir do
    dir = Path.join(System.tmp_dir!(), "lvn_r042_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf(dir) end)
    dir
  end

  defp mode(path), do: File.stat!(path).mode &&& 0o777

  describe "desktop_entry/1" do
    test "the counter manifest gives exactly the nine lines, ending with a newline" do
      content = Linux.desktop_entry(@project)
      assert String.split(content, "\n", trim: true) == @counter_lines
      assert String.ends_with?(content, "\n")
      refute String.ends_with?(content, "\n\n")
    end

    test "a backslash, tab, newline and carriage return in the name are escaped" do
      content = Linux.desktop_entry(%{@project | name: "A\\B\tC\nD\rE"})
      lines = String.split(content, "\n", trim: true)

      assert Enum.at(lines, 3) == ~S(Name=A\\B\tC\nD\rE)
      assert length(lines) == 9
      assert List.delete_at(lines, 3) == List.delete_at(@counter_lines, 3)
    end

    test "a name cannot add a key or a group" do
      content = Linux.desktop_entry(%{@project | name: "X\nExec=rm -rf /\n[Other]"})
      assert content |> String.split("\n", trim: true) |> length() == 9
      assert Enum.count(String.split(content, "\n"), &String.starts_with?(&1, "Exec=")) == 1
    end
  end

  describe "arch/1" do
    test "maps the system architecture to x86_64 or aarch64" do
      assert Linux.arch("x86_64-pc-linux-gnu") == {:ok, "x86_64"}
      assert Linux.arch("aarch64-unknown-linux-gnu") == {:ok, "aarch64"}
      assert Linux.arch("amd64-portbld-freebsd13.2") == {:ok, "x86_64"}
      assert Linux.arch("arm64-apple-darwin23.0.0") == {:ok, "aarch64"}
    end

    test "any other architecture is an error naming both supported ones" do
      assert {:error, message} = Linux.arch("riscv64-unknown-linux-gnu")
      assert message =~ "x86_64"
      assert message =~ "aarch64"
      assert message =~ "riscv64-unknown-linux-gnu"
    end

    test "this machine's architecture maps" do
      assert {:ok, _} = Linux.arch(to_string(:erlang.system_info(:system_architecture)))
    end
  end

  describe "paths/3" do
    test "returns the package paths under the build path" do
      assert Linux.paths("/b", @project, "x86_64") == %{
               dir: "/b/ui/linux/counter-0.1.0",
               top: "counter-0.1.0",
               desktop_file:
                 "/b/ui/linux/counter-0.1.0/share/applications/dev.phexalia.counter.desktop",
               icon:
                 "/b/ui/linux/counter-0.1.0/share/icons/hicolor/scalable/apps/dev.phexalia.counter.svg",
               script: "/b/ui/linux/counter-0.1.0/bin/counter-desktop",
               tarball: "/b/ui/linux/counter-0.1.0-linux-x86_64.tar.gz"
             }
    end

    test "with {app, version} the manifest paths are nil" do
      paths = Linux.paths("/b", {:counter, "0.1.0"}, "aarch64")
      assert paths.tarball == "/b/ui/linux/counter-0.1.0-linux-aarch64.tar.gz"
      assert paths.desktop_file == nil
      assert paths.icon == nil
    end
  end

  describe "launcher_script/1" do
    test "is a POSIX sh script that execs the release's eval of the launcher" do
      script = Linux.launcher_script(:counter)

      assert String.starts_with?(script, "#!/bin/sh\n")
      assert script =~ "RELEASE_DISTRIBUTION=none\n"
      assert script =~ "export RELEASE_DISTRIBUTION\n"
      assert script =~ ~s(readlink "$self")

      assert String.ends_with?(
               script,
               ~s|exec "$bin/counter" eval "LiveViewNative.UI.Desktop.Launcher.run(:counter)"\n|
             )
    end

    test "refuses an app name that is not a plain lower-case atom name" do
      for name <- ["bad name", "a;b", "Counter", "a$(x)", "1app", "a\nb"] do
        assert_raise ArgumentError, fn -> Linux.launcher_script(String.to_atom(name)) end
      end
    end

    test "sh -n accepts the script" do
      case System.find_executable("sh") do
        nil ->
          flunk("sh is not on PATH")

        sh ->
          path = Path.join(tmp_dir(), "counter-desktop")
          File.write!(path, Linux.launcher_script(:counter))
          assert {_, 0} = System.cmd(sh, ["-n", path], stderr_to_stdout: true)
      end
    end
  end

  describe "write_files/3" do
    test "writes the script, the .desktop file and a byte-identical icon with their modes" do
      dir = tmp_dir()
      root = Path.dirname(Path.dirname(@fixture_icon))

      assert Linux.write_files(@project, dir, root) == :ok

      paths = Linux.paths("/unused", @project, "x86_64")
      rel = fn path -> Path.join(dir, Path.relative_to(path, paths.dir)) end

      script = rel.(paths.script)
      desktop = rel.(paths.desktop_file)
      icon = rel.(paths.icon)

      assert File.read!(script) == Linux.launcher_script(:counter)
      assert mode(script) == 0o755
      assert File.read!(desktop) == Linux.desktop_entry(@project)
      assert mode(desktop) == 0o644
      assert File.read!(icon) == File.read!(@fixture_icon)
    end

    test "a missing icon is one line naming it" do
      dir = tmp_dir()
      assert {:error, message} = Linux.write_files(@project, dir, dir)
      assert message =~ "cannot copy"
      assert message =~ "assets/icon.svg"
      refute message =~ "\n"
    end
  end

  describe "write_tarball/3" do
    test "every path is under the top directory and file modes are kept" do
      dir = Path.join(tmp_dir(), "src")
      File.mkdir_p!(Path.join(dir, "bin"))
      File.write!(Path.join(dir, "bin/run"), "#!/bin/sh\n")
      File.chmod!(Path.join(dir, "bin/run"), 0o755)
      File.write!(Path.join(dir, "data.txt"), "data")
      File.chmod!(Path.join(dir, "data.txt"), 0o644)

      tarball = Path.join(tmp_dir(), "out/app-1.0.0-linux-x86_64.tar.gz")
      assert Linux.write_tarball(dir, "app-1.0.0", tarball) == :ok

      assert {:ok, entries} =
               :erl_tar.table(String.to_charlist(tarball), [:compressed, :verbose])

      names = for entry <- entries, do: to_string(elem(entry, 0))
      assert names != []
      assert Enum.all?(names, &(&1 == "app-1.0.0" or String.starts_with?(&1, "app-1.0.0/")))

      # {Name, Type, Size, MTime, Mode, Uid, Gid}
      modes = Map.new(entries, fn entry -> {to_string(elem(entry, 0)), elem(entry, 4)} end)
      assert (modes["app-1.0.0/bin/run"] &&& 0o777) == 0o755
      assert (modes["app-1.0.0/data.txt"] &&& 0o777) == 0o644
    end
  end
end
