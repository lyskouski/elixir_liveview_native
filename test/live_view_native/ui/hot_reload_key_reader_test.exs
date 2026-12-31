defmodule LiveViewNative.UI.HotReloadKeyReaderTest do
  # R-095 (docs/adr/R-095.md, D7): the terminal keys of `mix ui.run`,
  # read from a fake input device. The keys against a real reload and
  # restart are tested in hot_reload_test.exs ("keys").
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.HotReload.KeyReader

  defp run(input) do
    test = self()
    {:ok, device} = StringIO.open(input)

    result =
      KeyReader.run(device,
        reload: fn ->
          send(test, :reload)
          :ok
        end,
        restart: fn ->
          send(test, :restart)
          :ok
        end,
        stop: fn -> send(test, :stop) end,
        print: fn line -> send(test, {:print, line}) end
      )

    {result, collect([])}
  end

  defp collect(acc) do
    receive do
      message -> collect([message | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  test "r runs one reload" do
    assert run("r") == {:ok, [:reload]}
  end

  test "R runs one restart" do
    assert run("R") == {:ok, [:restart]}
  end

  test "h prints the key list" do
    assert {:ok, [{:print, help}]} = run("h")
    assert help == KeyReader.help()

    for text <- [
          "r  reload",
          "R  restart the app with fresh state",
          "h  show this list",
          "q  quit"
        ] do
      assert help =~ text
    end
  end

  test "q stops the app and reads no further key" do
    assert run("qr") == {:ok, [:stop]}
  end

  test "any other key is ignored, including Enter in line mode" do
    assert run("x\n?1 ") == {:ok, []}
    assert run("r\nR\n") == {:ok, [:reload, :restart]}
  end

  test "the end of input returns :ok" do
    assert run("") == {:ok, []}
  end

  test "an error from a stopped hot reload is printed" do
    {:ok, device} = StringIO.open("r")
    test = self()

    KeyReader.run(device,
      reload: fn -> {:error, "hot reload is not running"} end,
      print: fn line -> send(test, {:print, line}) end
    )

    assert_received {:print, "hot reload is not running"}
  end

  test "keys are read only in a terminal outside IEx; otherwise the VM just keeps running" do
    assert KeyReader.mode(false, true) == :keys
    assert KeyReader.mode(true, true) == :no_halt
    assert KeyReader.mode(false, false) == :no_halt
    assert KeyReader.mode(true, false) == :no_halt
  end

  test "the start line names the keys" do
    assert KeyReader.start_line() ==
             "Hot reload on. r reload, R restart with fresh state, h help, q quit"

    assert KeyReader.iex_line() =~ "LiveViewNative.UI.HotReload.reload/0"
  end
end
