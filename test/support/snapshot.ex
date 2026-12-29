defmodule LiveViewNative.UI.Snapshot do
  @moduledoc false
  # Byte-for-byte snapshot files for `LiveViewNative.UI.HTMLRenderer` (R-007).
  # A snapshot file holds the output followed by exactly one "\n". With
  # `UPDATE_SNAPSHOTS=1` the file is written instead of compared; review the
  # diff by hand before committing it.

  import ExUnit.Assertions

  @dir Path.expand("../fixtures/html_renderer", __DIR__)

  @doc "The directory that holds the snapshot files."
  def dir, do: @dir

  @doc "The path of the snapshot file called `name`."
  def path(name), do: Path.join(@dir, "#{name}.html")

  @doc "Every stored snapshot as `{name, html}`, without the final newline."
  def all do
    @dir
    |> Path.join("*.html")
    |> Path.wildcard()
    |> Enum.sort()
    |> Enum.map(fn file ->
      {Path.basename(file, ".html"), file |> File.read!() |> String.trim_trailing("\n")}
    end)
  end

  @doc "Compares `html` with the snapshot `name`, or writes it with `UPDATE_SNAPSHOTS=1`."
  def assert_snapshot(html, name) when is_binary(html) do
    file = path(name)

    if System.get_env("UPDATE_SNAPSHOTS") == "1" do
      File.mkdir_p!(@dir)
      File.write!(file, html <> "\n")
      true
    else
      unless File.exists?(file) do
        flunk(
          "snapshot #{inspect(name)} is missing at #{file}; " <>
            "run the test with UPDATE_SNAPSHOTS=1 to create it"
        )
      end

      expected = File.read!(file)

      assert expected == html <> "\n",
             "output differs from snapshot #{inspect(name)} (#{file}); " <>
               "run with UPDATE_SNAPSHOTS=1 to update it after reviewing.\n" <>
               "expected: #{inspect(expected)}\nactual:   #{inspect(html <> "\n")}"
    end
  end
end
