defmodule LiveViewNative.UI.Package.WindowsTest do
  # R-043 (docs/adr/R-043.md, D3, D6 and D7): the pure parts of the Windows
  # package, and the file and zip writers on temporary folders. Runs on any
  # system; ci/platform/windows/R-043.sh also runs it on Windows.
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.Package.Windows
  alias LiveViewNative.UI.Project

  doctest Windows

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

  @call ~s|call "%~dp0counter.bat" eval "LiveViewNative.UI.Desktop.Launcher.run(:counter)"|

  defp tmp_dir do
    dir = Path.join(System.tmp_dir!(), "lvn_r043_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf(dir) end)
    dir
  end

  describe "launcher_script/1" do
    test "R-043 uses only CRLF line endings and ends with one" do
      script = Windows.launcher_script(@project)

      assert String.ends_with?(script, "\r\n")
      lines = String.split(script, "\r\n")
      assert List.last(lines) == ""
      for line <- lines, do: refute(line =~ "\n" or line =~ "\r", inspect(line))
      # Every newline is part of a CRLF.
      assert length(String.split(script, "\n")) == length(lines)
    end

    test "R-043 turns distribution off and puts the WebView2 data under LOCALAPPDATA" do
      script = Windows.launcher_script(@project)

      assert script =~ ~s(set "RELEASE_DISTRIBUTION=none")
      assert script =~ "%~dp0"
      assert script =~ "WEBVIEW2_USER_DATA_FOLDER"
      assert script =~ "%LOCALAPPDATA%\\dev.phexalia.counter\\WebView2"
      # Only when unset, and only when LOCALAPPDATA exists.
      assert script =~ "if not defined WEBVIEW2_USER_DATA_FOLDER if defined LOCALAPPDATA set"
      assert script =~ "setlocal"
    end

    test "R-043 ends with the Launcher.run eval call followed by exit /b" do
      lines =
        @project |> Windows.launcher_script() |> String.split("\r\n", trim: true)

      assert Enum.take(lines, -2) == [@call, "exit /b %ERRORLEVEL%"]
      assert hd(lines) == "@echo off"
    end

    test "R-043 raises ArgumentError for a bad app name or an id with cmd characters" do
      assert_raise ArgumentError, ~r/app name/, fn ->
        Windows.launcher_script(%{@project | app: :"bad name"})
      end

      for char <- ["&", "%", "^", "|", "<", ">", "\"", "!"] do
        assert_raise ArgumentError, ~r/cmd treats as special/, fn ->
          Windows.launcher_script(%{@project | id: "a#{char}b.c"})
        end
      end
    end

    test "script_name/1 is <app>-desktop.cmd and checks the name" do
      assert Windows.script_name(:counter) == "counter-desktop.cmd"
      assert_raise ArgumentError, fn -> Windows.script_name(:Bad) end
    end
  end

  describe "arch/1" do
    defp arch(sys, word, proc),
      do: Windows.arch(%{system_architecture: sys, wordsize: word, processor_architecture: proc})

    test "R-043 maps the Windows inputs to x86_64 or aarch64" do
      assert arch("win32", 8, "AMD64") == {:ok, "x86_64"}
      assert arch("win32", 8, "amd64") == {:ok, "x86_64"}
      assert arch("win32", 8, "ARM64") == {:ok, "aarch64"}
      assert arch("x86_64-pc-windows", 8, "") == {:ok, "x86_64"}
      assert arch("aarch64-pc-windows", 8, "") == {:ok, "aarch64"}
    end

    test "R-043 returns one line naming both architectures for anything else" do
      for {sys, word, proc} <- [{"win32", 4, "x86"}, {"win32", 8, ""}, {"win32", 4, "AMD64"}] do
        assert {:error, line} = arch(sys, word, proc)
        assert line =~ "x86_64"
        assert line =~ "aarch64"
        assert line =~ "mix ui.package windows"
        refute line =~ "\n"
      end
    end
  end

  describe "paths/3" do
    test "R-043 returns the folder, top, script and zip for {app, version}" do
      assert Windows.paths("/b", {:counter, "0.1.0"}, "x86_64") == %{
               dir: "/b/ui/windows/counter-0.1.0",
               top: "counter-0.1.0",
               script: "/b/ui/windows/counter-0.1.0/bin/counter-desktop.cmd",
               icon: nil,
               zip: "/b/ui/windows/counter-0.1.0-windows-x86_64.zip"
             }

      assert Windows.paths("/b", {:counter, "0.1.0"}, "x86_64").zip ==
               "/b/ui/windows/counter-0.1.0-windows-x86_64.zip"
    end

    test "with the project, :icon is share/icons/<id>.svg" do
      paths = Windows.paths("/b", @project, "aarch64")
      assert paths.icon == "/b/ui/windows/counter-0.1.0/share/icons/dev.phexalia.counter.svg"
      assert paths.zip == "/b/ui/windows/counter-0.1.0-windows-aarch64.zip"
      assert paths.dir == "/b/ui/windows/counter-0.1.0"
    end
  end

  describe "locate_loader/2" do
    defp touch(path) do
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, "dll")
      path
    end

    test "R-043 finds the DLL in the release, in the OTP installation, in any case, or not at all" do
      root = tmp_dir()
      release = Path.join(root, "rel")
      otp = Path.join(root, "otp")
      File.mkdir_p!(release)
      File.mkdir_p!(otp)

      assert Windows.locate_loader(release, otp) == :missing

      from_otp = touch(Path.join([otp, "lib", "wx-2.4", "priv", "WebView2Loader.dll"]))
      assert Windows.locate_loader(release, otp) == {:copy_from, from_otp}

      in_release = touch(Path.join([release, "lib", "wx-2.4", "priv", "webview2loader.dll"]))
      assert Windows.locate_loader(release, otp) == {:in_release, in_release}
    end

    test "R-043 paths with backslashes, as Windows gives them, are searched literally" do
      # On Windows System.tmp_dir!/0 and %TEMP% hold backslashes. A wildcard
      # pattern would read them as escapes and find nothing. A backslash is
      # a plain name character on Unix, so this fails there too if the
      # search goes through Path.wildcard/2 again.
      root = Path.join(tmp_dir(), "a\\b [c]")
      release = Path.join(root, "rel")
      otp = Path.join(root, "otp")
      File.mkdir_p!(release)

      from_otp = touch(Path.join([otp, "lib", "wx-2.4", "priv", "WebView2Loader.dll"]))
      assert Windows.locate_loader(release, otp) == {:copy_from, from_otp}

      in_release =
        touch(Path.join([release, "lib", "wx-2.4", "priv", "x64", "WebView2Loader.dll"]))

      assert Windows.locate_loader(release, otp) == {:in_release, in_release}
    end

    test "the OTP bin and erts bin folders are searched too" do
      root = tmp_dir()
      release = Path.join(root, "rel")
      File.mkdir_p!(release)

      in_bin = touch(Path.join([root, "otp1", "bin", "WEBVIEW2LOADER.DLL"]))
      assert Windows.locate_loader(release, Path.join(root, "otp1")) == {:copy_from, in_bin}

      in_erts = touch(Path.join([root, "otp2", "erts-15.0", "bin", "WebView2Loader.dll"]))
      assert Windows.locate_loader(release, Path.join(root, "otp2")) == {:copy_from, in_erts}
    end
  end

  describe "write_files/3" do
    test "R-043 writes the script with CRLF kept and a byte-identical icon" do
      dir = Path.join(tmp_dir(), "counter-0.1.0")
      root = Path.dirname(Path.dirname(@fixture_icon))

      assert Windows.write_files(@project, dir, root) == :ok

      script = Path.join([dir, "bin", "counter-desktop.cmd"])
      assert File.read!(script) == Windows.launcher_script(@project)

      icon = Path.join([dir, "share", "icons", "dev.phexalia.counter.svg"])
      assert File.read!(icon) == File.read!(@fixture_icon)
    end

    test "a missing icon is one line naming it" do
      dir = tmp_dir()
      assert {:error, line} = Windows.write_files(@project, dir, Path.join(dir, "nowhere"))
      assert line =~ "cannot copy"
      assert line =~ "icon.svg"
      refute line =~ "\n"
    end
  end

  describe "write_zip/3" do
    test "R-043 writes every entry under top/ and extracts to the same contents" do
      root = tmp_dir()
      dir = Path.join(root, "top")
      File.mkdir_p!(Path.join(dir, "sub"))
      File.write!(Path.join(dir, "a.txt"), "hello\r\n")
      bin = :crypto.strong_rand_bytes(4096)
      File.write!(Path.join([dir, "sub", "b.bin"]), bin)
      zip = Path.join([root, "out", "top-windows-x86_64.zip"])

      assert Windows.write_zip(dir, "top", zip) == :ok
      assert File.regular?(zip)

      assert {:ok, entries} = :zip.list_dir(String.to_charlist(zip))

      names =
        for {:zip_file, name, _info, _comment, _offset, _size} <- entries, do: to_string(name)

      assert names != []
      assert Enum.all?(names, &String.starts_with?(&1, "top/")), inspect(names)
      assert "top/a.txt" in names
      assert "top/sub/b.bin" in names

      out = Path.join(root, "extracted")
      File.mkdir_p!(out)
      assert {:ok, _} = :zip.extract(String.to_charlist(zip), cwd: String.to_charlist(out))
      assert File.read!(Path.join([out, "top", "a.txt"])) == "hello\r\n"
      assert File.read!(Path.join([out, "top", "sub", "b.bin"])) == bin
    end

    test "an earlier zip is replaced" do
      root = tmp_dir()
      dir = Path.join(root, "top")
      File.mkdir_p!(dir)
      File.write!(Path.join(dir, "new.txt"), "new")
      zip = Path.join(root, "t.zip")
      File.write!(zip, "not a zip")

      assert Windows.write_zip(dir, "top", zip) == :ok
      assert {:ok, entries} = :zip.list_dir(String.to_charlist(zip))
      assert Enum.any?(entries, &match?({:zip_file, ~c"top/new.txt", _, _, _, _}, &1))
    end

    test "a top that is not the folder's name is an error" do
      root = tmp_dir()
      dir = Path.join(root, "top")
      File.mkdir_p!(dir)

      assert {:error, line} = Windows.write_zip(dir, "other", Path.join(root, "t.zip"))
      assert line =~ "cannot write"
      refute File.exists?(Path.join(root, "t.zip"))
    end
  end
end
