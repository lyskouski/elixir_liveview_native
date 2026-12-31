defmodule LiveViewNative.UI.HotReloadReleaseTest do
  # R-095 (docs/adr/R-095.md, D9): a release has no hot reload. Builds the
  # real web release of examples/counter with `MIX_ENV=prod mix ui.package
  # web`, starts it and asks it. Slow, so it is excluded by default; run it
  # with:
  #
  #     mix test --only release
  use ExUnit.Case, async: false

  @moduletag :release
  @moduletag timeout: 900_000

  @root Path.expand("../../../examples/counter", __DIR__)
  @rel Path.join(@root, "_build/prod/rel/counter")

  defp mix!, do: System.find_executable("mix") || flunk("mix is not on PATH")

  defp free_port do
    {:ok, socket} = :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true])
    {:ok, port} = :inet.port(socket)
    :ok = :gen_tcp.close(socket)
    port
  end

  defp get(port, path) do
    with {:ok, socket} <- :gen_tcp.connect(~c"127.0.0.1", port, [:binary, active: false], 2_000),
         :ok <-
           :gen_tcp.send(
             socket,
             "GET #{path} HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n"
           ),
         {:ok, response} <- recv_all(socket, "") do
      [_head, body] = String.split(response, "\r\n\r\n", parts: 2)
      {:ok, body}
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
      {:ok, body} ->
        body

      _ ->
        if System.monotonic_time(:millisecond) > deadline,
          do: flunk("the release did not answer on port #{port}"),
          else: Process.sleep(250) && poll(port, path, deadline)
    end
  end

  # `key` anywhere in a nested keyword list or map.
  defp has_key?(term, key) when is_list(term) do
    Enum.any?(term, fn
      {^key, _value} -> true
      {_other, value} -> has_key?(value, key)
      value -> has_key?(value, key)
    end)
  end

  defp has_key?(%{} = map, key), do: Map.has_key?(map, key) or has_key?(Map.to_list(map), key)
  defp has_key?(_term, _key), do: false

  test "a web release of examples/counter runs without hot reload" do
    {output, status} =
      System.cmd(mix!(), ["ui.package", "web"],
        env: [{"MIX_ENV", "prod"}],
        cd: @root,
        stderr_to_stdout: true
      )

    assert status == 0, output

    # The endpoint config has no code reloader and no live reload entry.
    sys_config = Path.join(@rel, "releases/0.1.0/sys.config")
    assert {:ok, [config]} = :file.consult(String.to_charlist(sys_config))
    endpoint = get_in(config, [:counter, CounterWeb.Endpoint]) || []
    refute endpoint[:code_reloader] == true
    refute has_key?(config, :live_reload)

    port = free_port()
    bin = Path.join(@rel, "bin/counter")

    env = [
      {"PORT", Integer.to_string(port)},
      {"SECRET_KEY_BASE", String.duplicate("a", 64)},
      {"LIVE_VIEW_SIGNING_SALT", String.duplicate("b", 32)},
      {"RELEASE_NODE", "counter_hot_reload_#{System.unique_integer([:positive])}@127.0.0.1"},
      {"RELEASE_COOKIE", "hot_reload_release_test"},
      {"RELEASE_DISTRIBUTION", "name"}
    ]

    {_out, 0} = System.cmd(bin, ["daemon"], env: env, stderr_to_stdout: true)

    try do
      body = poll(port, "/", System.monotonic_time(:millisecond) + 60_000)
      assert body =~ "lvn-app"
      refute body =~ "lvn-hot-reload"

      {pid, 0} =
        System.cmd(
          bin,
          ["rpc", "IO.write(inspect(Process.whereis(LiveViewNative.UI.HotReload)))"],
          env: env,
          stderr_to_stdout: true
        )

      assert pid == "nil"

      {enabled, 0} =
        System.cmd(bin, ["rpc", "IO.write(inspect(LiveViewNative.UI.HotReload.enabled?()))"],
          env: env,
          stderr_to_stdout: true
        )

      assert enabled == "false"
    after
      System.cmd(bin, ["stop"], env: env, stderr_to_stdout: true)
    end
  end
end
