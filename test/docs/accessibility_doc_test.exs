defmodule LiveViewNative.Docs.AccessibilityDocTest do
  # The structure of docs/accessibility.md (docs/adr/R-035.md, D8): every
  # WCAG 2.1 A and AA criterion exactly once with a status, every cited
  # test path exists, every core widget has a section, and each section's
  # `Role:` line names the roles the audit catalog expects. It checks the
  # structure, not the truth of the prose.
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.{AccessibilityCatalog, Widgets}

  @root Path.expand("../..", __DIR__)
  @path Path.join(@root, "docs/accessibility.md")
  @external_resource @path

  # WCAG 2.1: 30 level A and 20 level AA success criteria.
  @level_a ~w(1.1.1 1.2.1 1.2.2 1.2.3 1.3.1 1.3.2 1.3.3 1.4.1 1.4.2 2.1.1 2.1.2 2.1.4
              2.2.1 2.2.2 2.3.1 2.4.1 2.4.2 2.4.3 2.4.4 2.5.1 2.5.2 2.5.3 2.5.4 3.1.1
              3.2.1 3.2.2 3.3.1 3.3.2 4.1.1 4.1.2)
  @level_aa ~w(1.2.4 1.2.5 1.3.4 1.3.5 1.4.3 1.4.4 1.4.5 1.4.10 1.4.11 1.4.12 1.4.13
               2.4.5 2.4.6 2.4.7 3.1.2 3.2.3 3.2.4 3.3.3 3.3.4 4.1.3)

  @statuses ["met by the framework", "shared", "app responsibility", "not applicable"]

  defp doc, do: File.read!(@path)

  # The rows of the criteria table: `[number, name, level, status, how, tests]`.
  defp criterion_rows do
    for line <- String.split(doc(), "\n"),
        String.match?(line, ~r/^\| \d+\.\d+\.\d+ \|/) do
      line |> String.trim("|") |> String.split(" | ") |> Enum.map(&String.trim/1)
    end
  end

  # The text of the `### <type>` section, up to the next heading.
  defp section(type) do
    case Regex.run(~r/^### #{Regex.escape(type)}\n(.*?)(?=^##)/ms, doc() <> "\n##") do
      [_, body] -> body
      nil -> nil
    end
  end

  test "the list of criteria has 30 A and 20 AA numbers" do
    assert length(@level_a) == 30
    assert length(@level_aa) == 20
    assert length(Enum.uniq(@level_a ++ @level_aa)) == 50
  end

  test "every A and AA criterion is listed exactly once, and nothing else" do
    numbers = Enum.map(criterion_rows(), &hd/1)

    for number <- @level_a ++ @level_aa do
      assert Enum.count(numbers, &(&1 == number)) == 1, "#{number} is not listed exactly once"
    end

    assert Enum.sort(numbers) == Enum.sort(@level_a ++ @level_aa)
  end

  test "every row has its level and one of the four statuses" do
    for [number, _name, level, status | _] <- criterion_rows() do
      expected = if number in @level_a, do: "A", else: "AA"
      assert level == expected, "#{number} is level #{expected}"
      assert status in @statuses, "#{number} has status #{inspect(status)}"
    end
  end

  test "every test path the document cites exists" do
    paths =
      ~r/`?(test\/[A-Za-z0-9_\/.-]+\.(?:exs|mjs))`?/
      |> Regex.scan(doc(), capture: :all_but_first)
      |> List.flatten()
      |> Enum.uniq()

    assert paths != []

    for path <- paths do
      assert File.exists?(Path.join(@root, path)), "#{path} does not exist"
    end
  end

  test "2.1.2 and 2.4.3 cite the dialog and drawer Escape and focus-return tests" do
    rows = Map.new(criterion_rows(), &{hd(&1), Enum.join(&1, " ")})

    for number <- ["2.1.2", "2.4.3"] do
      assert rows[number] =~ "test/js/dialog.test.mjs"
      assert rows[number] =~ "test/js/drawer.test.mjs"
    end

    assert rows["4.1.3"] =~ "test/js/snackbar.test.mjs"
  end

  test "every core widget has a section with the six fixed lines" do
    for module <- Widgets.core() do
      type = module.__widget_def__().type
      body = section(type)
      assert body, "no ### #{type} section"

      for label <- ~w(Role Name Value States Keyboard Hotkeys) do
        assert body =~ ~r/^- #{label}:/m, "### #{type} has no #{label}: line"
      end
    end
  end

  test "each Role: line names exactly the roles the catalog expects" do
    for module <- Widgets.core() do
      type = module.__widget_def__().type
      [role_line] = Regex.run(~r/^- Role:(.*)$/m, section(type), capture: :all_but_first)

      documented =
        ~r/`([a-z_]+)`/
        |> Regex.scan(role_line, capture: :all_but_first)
        |> List.flatten()
        |> MapSet.new()

      expected =
        module
        |> AccessibilityCatalog.entries()
        |> Enum.flat_map(&List.wrap(&1.expect[:role]))
        |> MapSet.new(&Atom.to_string/1)

      assert documented == expected,
             "### #{type}: Role: names #{inspect(MapSet.to_list(documented))}, " <>
               "the catalog expects #{inspect(MapSet.to_list(expected))}"
    end
  end

  test "the document has the Platforms, Exemptions and Audit R-035 sections" do
    for heading <- ["## Platforms", "## Exemptions", "## Audit R-035"] do
      assert doc() =~ heading
    end

    assert doc() =~ "R-064"
    assert doc() =~ "R-065"
  end
end
