defmodule LiveViewNative.UI.HotkeysJsTest do
  # Runs the Node tests of `priv/static/live_view_native_ui.js` and checks
  # that its key list and modifier order match
  # `LiveViewNative.UI.Action.Hotkey` (docs/adr/R-061.md, A6). Needs Node 18
  # or newer on PATH and no npm. Without it, the module is skipped and the
  # reason is printed.
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.Action.Hotkey

  @min_node 18

  {node, skip} =
    case System.find_executable("node") do
      nil ->
        {nil, "node is not on PATH, so the JS hotkey tests are skipped"}

      path ->
        # A broken `node` (non-zero exit, not executable) must skip the
        # module, not crash the whole `mix test` run.
        version =
          try do
            case System.cmd(path, ["--version"], stderr_to_stdout: true) do
              {out, 0} -> out
              {out, _status} -> "unreadable: " <> out
            end
          rescue
            e -> "unreadable: " <> Exception.message(e)
          end

        case Regex.run(~r/^v(\d+)\./, String.trim(version), capture: :all_but_first) do
          [major] ->
            if String.to_integer(major) >= @min_node do
              {path, nil}
            else
              {nil,
               "node #{String.trim(version)} is older than #{@min_node}, so the JS hotkey " <>
                 "tests are skipped"}
            end

          nil ->
            {nil, "cannot read the node version #{inspect(version)}, so the JS tests are skipped"}
        end
    end

  @node node

  if skip do
    IO.puts(:stderr, "\n#{inspect(__MODULE__)}: #{skip}")
    @moduletag skip: skip
  end

  @root Path.expand("../../..", __DIR__)
  @print Path.join(@root, "test/js/print_hotkeys.mjs")

  defp node!(args) do
    {out, status} = System.cmd(@node, args, cd: @root, stderr_to_stdout: true)
    assert status == 0, "node #{Enum.join(Enum.take(args, 3), " ")} failed:\n#{out}"
    out
  end

  # Every subset of `Hotkey.modifiers/0`, each in the order `parse/1` returns.
  defp modifier_subsets do
    Enum.reduce(Hotkey.modifiers(), [[]], fn mod, acc -> acc ++ Enum.map(acc, &(&1 ++ [mod])) end)
    |> Enum.map(fn subset -> Enum.filter(Hotkey.modifiers(), &(&1 in subset)) end)
  end

  test "node --test passes for every test/js/*.test.mjs file" do
    files = Path.wildcard(Path.join(@root, "test/js/*.test.mjs"))
    assert files != []
    out = node!(["--test" | files])
    # "# fail 0" (TAP reporter, Node 18) or "ℹ fail 0" (spec reporter).
    assert out =~ ~r/fail 0\b/
    refute out =~ ~r/(# |ℹ )pass 0\b/
  end

  test "KEYS in the JS file equals Hotkey.keys/0" do
    keys = [@print, "--keys"] |> node!() |> String.split("\n", trim: true)
    assert keys == Hotkey.keys()
  end

  test "hotkeyFromEvent equals Hotkey.to_aria/1 for every key and modifier combination" do
    combos = for mods <- modifier_subsets(), key <- Hotkey.keys(), do: {mods, key}

    args =
      Enum.map(combos, fn {mods, key} ->
        Enum.map_join(mods, ",", &Atom.to_string/1) <> ":" <> key
      end)

    lines = node!([@print | args]) |> String.split("\n", trim: true)
    assert length(lines) == length(combos)

    for {{mods, key}, aria} <- Enum.zip(combos, lines) do
      hotkey = %Hotkey{modifiers: mods, key: key}
      assert aria == Hotkey.to_aria(hotkey), "#{inspect(mods)} #{key}"

      case Hotkey.parse(aria) do
        {:ok, parsed} -> assert parsed == hotkey, aria
        # Tab, Shift+Tab, Enter and Space alone are reserved and never parse.
        {:error, %{reason: :reserved_key}} -> assert {mods, key} in reserved()
      end
    end
  end

  defp reserved, do: [{[], "Tab"}, {[:shift], "Tab"}, {[], "Enter"}, {[], "Space"}]
end
