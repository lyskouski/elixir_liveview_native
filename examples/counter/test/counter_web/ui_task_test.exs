defmodule CounterWeb.UiTaskTest do
  # End-to-end checks of `mix ui.run web` and `mix ui.package web` for this
  # example (docs/adr/R-092.md D8). They start a real server and build a real
  # release, so they are excluded by default. Run them with:
  #
  #     mix test --only ui_task
  use ExUnit.Case, async: false

  @moduletag :ui_task
  @root Path.expand("../..", __DIR__)
  @app "counter"
  @name "Counter"
  @start "/"

  defp mix!, do: System.find_executable("mix") || flunk("mix is not on PATH")

  defp free_port do
    {:ok, socket} = :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true])
    {:ok, port} = :inet.port(socket)
    :ok = :gen_tcp.close(socket)
    port
  end

  # A plain HTTP/1.1 GET over :gen_tcp. :httpc is not used because :inets
  # is not a dependency of this project, so Mix leaves it off the code path.
  defp get(port, path) do
    with {:ok, socket} <- :gen_tcp.connect(~c"127.0.0.1", port, [:binary, active: false], 2_000),
         :ok <-
           :gen_tcp.send(
             socket,
             "GET #{path} HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n"
           ),
         {:ok, response} <- recv_all(socket, "") do
      [head, body] = String.split(response, "\r\n\r\n", parts: 2)
      ["HTTP/1.1", status | _] = String.split(head, " ")
      {:ok, String.to_integer(status), body}
    end
  end

  defp recv_all(socket, acc) do
    case :gen_tcp.recv(socket, 0, 10_000) do
      {:ok, data} -> recv_all(socket, acc <> data)
      {:error, :closed} -> {:ok, acc}
      {:error, _} = error -> error
    end
  end

  defp poll(port, path, deadline) do
    case get(port, path) do
      {:ok, status, body} ->
        {status, body}

      _ ->
        if System.monotonic_time(:millisecond) > deadline do
          flunk("no answer from port #{port}")
        else
          Process.sleep(250)
          poll(port, path, deadline)
        end
    end
  end

  defp output(server, acc) do
    receive do
      {^server, {:data, data}} -> output(server, acc <> data)
    after
      200 -> acc
    end
  end

  @tag timeout: 300_000
  test "mix ui.run web starts the endpoint and serves the start path" do
    port = free_port()

    server =
      Port.open({:spawn_executable, mix!()}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        args: ["ui.run", "web"],
        env: [{~c"PORT", ~c"#{port}"}, {~c"MIX_ENV", ~c"dev"}],
        cd: @root
      ])

    {:os_pid, os_pid} = Port.info(server, :os_pid)

    try do
      deadline = System.monotonic_time(:millisecond) + 240_000
      {status, body} = poll(port, @start, deadline)

      assert status == 200
      assert [title] = body |> Floki.parse_document!() |> Floki.find("title")
      assert title |> Floki.text() |> String.trim() =~ @name
      assert output(server, "") =~ "Running at http://localhost:#{port}#{@start}"
    after
      System.cmd("kill", ["-TERM", Integer.to_string(os_pid)])
      if Port.info(server), do: Port.close(server)
    end
  end

  @tag timeout: 600_000
  test "MIX_ENV=prod mix ui.package web builds a release with the target and manifest" do
    {output, status} =
      System.cmd(mix!(), ["ui.package", "web"],
        env: [{"MIX_ENV", "prod"}],
        cd: @root,
        stderr_to_stdout: true
      )

    assert status == 0, output

    bin = Path.join([@root, "_build/prod/rel", @app, "bin", @app])
    assert File.regular?(bin), bin

    sys_config = Path.join([@root, "_build/prod/rel", @app, "releases/0.1.0/sys.config"])
    assert {:ok, [config]} = :file.consult(String.to_charlist(sys_config))
    assert lvn = config[:live_view_native]
    assert lvn[:target] == :web
    assert lvn[:project][:name] == @name
    assert lvn[:project][:start] == @start
  end

  # R-042 (docs/adr/R-042.md): the Linux desktop package. The tarball's
  # contents, the .desktop file and the headless start are checked by
  # ci/platform/linux/R-042.sh.
  if :os.type() != {:unix, :linux} do
    @tag skip: "mix ui.package linux runs only on Linux"
  end

  @tag timeout: 900_000
  test "MIX_ENV=prod mix ui.package linux writes the tarball" do
    {output, status} =
      System.cmd(mix!(), ["ui.package", "linux"],
        env: [{"MIX_ENV", "prod"}],
        cd: @root,
        stderr_to_stdout: true
      )

    assert status == 0, output

    {:ok, arch} =
      LiveViewNative.UI.Package.Linux.arch(to_string(:erlang.system_info(:system_architecture)))

    expected = "_build/prod/ui/linux/#{@app}-0.1.0-linux-#{arch}.tar.gz"
    last = output |> String.split("\n", trim: true) |> List.last() |> String.trim()
    assert last == expected, output

    tarball = Path.join(@root, expected)
    assert File.regular?(tarball)

    assert {:ok, names} = :erl_tar.table(String.to_charlist(tarball), [:compressed])
    names = Enum.map(names, &to_string/1)

    assert Enum.all?(names, &String.starts_with?(&1, "#{@app}-0.1.0/"))
    assert "#{@app}-0.1.0/bin/#{@app}-desktop" in names
    assert "#{@app}-0.1.0/bin/#{@app}" in names
    assert "#{@app}-0.1.0/share/applications/dev.phexalia.counter.desktop" in names
    assert "#{@app}-0.1.0/share/icons/hicolor/scalable/apps/dev.phexalia.counter.svg" in names
    assert Enum.any?(names, &(&1 =~ ~r"\A#{@app}-0\.1\.0/erts-[^/]+/bin/beam\.smp\z"))
    assert Enum.any?(names, &(&1 =~ ~r"\A#{@app}-0\.1\.0/lib/wx-[^/]+/"))
  end

  # R-043 (docs/adr/R-043.md): the Windows desktop package. The unpacked
  # start, WebView2, UI Automation and the keyboard are checked by
  # ci/platform/windows/R-043.sh, which runs this test with
  # `mix test --only ui_task:windows`.
  #
  # The test is defined only on Windows. A test skipped elsewhere would show
  # up as "1 skipped" in the Linux run of `mix test --only ui_task`
  # (ci/platform/linux/R-042.sh), which fails on any skipped test. The tag
  # value "windows" keeps the web and Linux tests out of the Windows run.
  if match?({:win32, _}, :os.type()) do
    @tag ui_task: "windows"
    @tag timeout: 1_200_000
    test "MIX_ENV=prod mix ui.package windows writes the zip" do
      {output, status} =
        System.cmd(mix!(), ["ui.package", "windows"],
          env: [{"MIX_ENV", "prod"}],
          cd: @root,
          stderr_to_stdout: true
        )

      assert status == 0, output

      {:ok, arch} =
        LiveViewNative.UI.Package.Windows.arch(%{
          system_architecture: to_string(:erlang.system_info(:system_architecture)),
          wordsize: :erlang.system_info(:wordsize),
          processor_architecture: System.get_env("PROCESSOR_ARCHITECTURE", "")
        })

      expected = "_build/prod/ui/windows/#{@app}-0.1.0-windows-#{arch}.zip"
      last = output |> String.split(["\r\n", "\n"], trim: true) |> List.last() |> String.trim()
      assert last == expected, output

      zip = Path.join(@root, expected)
      assert File.regular?(zip)

      assert {:ok, entries} = :zip.list_dir(String.to_charlist(zip))
      names = for {:zip_file, name, _, _, _, _} <- entries, do: to_string(name)
      top = "#{@app}-0.1.0/"

      assert Enum.all?(names, &String.starts_with?(&1, top)), inspect(Enum.take(names, 5))
      assert (top <> "bin/#{@app}.bat") in names
      assert (top <> "bin/#{@app}-desktop.cmd") in names
      assert (top <> "share/icons/dev.phexalia.counter.svg") in names

      assert [_] = Enum.filter(names, &(&1 =~ ~r"\A#{@app}-0\.1\.0/erts-[^/]+/bin/erl\.exe\z"))
      assert Enum.any?(names, &(&1 =~ ~r"\A#{@app}-0\.1\.0/lib/wx-[^/]+/priv/wxe_driver\.dll\z"))
      assert Enum.any?(names, &String.ends_with?(String.downcase(&1), "webview2loader.dll"))
    end
  end
end
