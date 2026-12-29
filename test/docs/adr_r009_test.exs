defmodule LiveViewNative.Docs.AdrR009Test do
  use ExUnit.Case, async: true

  @adr Path.expand("../../docs/adr/R-009.md", __DIR__)
  @root Path.expand("../..", __DIR__)

  @required_terms [
    "phx-value-lvn_widget",
    "phx-value-lvn_event",
    "%LiveViewNative.UI.Event{",
    "handle_event/3",
    ":unknown_widget",
    ":unbound_event",
    ":disabled",
    ":invalid_value",
    ":missing_id",
    ":unknown_event"
  ]

  setup_all do
    {:ok, adr: File.read!(@adr)}
  end

  test "is accepted and has the required sections", %{adr: adr} do
    assert adr =~ ~r/^## Status\s+Accepted$/m

    for heading <- [
          "Context",
          "Options considered",
          "Decision",
          "Accessibility",
          "Consequences",
          "Assumptions",
          "Implementation notes"
        ] do
      assert adr =~ ~r/^## #{heading}$/m, "ADR R-009 has no ## #{heading} section"
    end
  end

  test "records the wire format, the struct and the rejection reasons", %{adr: adr} do
    for term <- @required_terms do
      assert String.contains?(adr, term), "ADR R-009 does not mention #{inspect(term)}"
    end
  end

  test "every backticked lib path exists", %{adr: adr} do
    paths =
      ~r/`(lib\/[^`\s]+)`/
      |> Regex.scan(adr, capture: :all_but_first)
      |> List.flatten()
      |> Enum.uniq()

    assert paths != [], "no backticked lib/ paths found in ADR R-009"

    missing = Enum.reject(paths, &File.exists?(Path.join(@root, &1)))

    assert missing == [], "ADR R-009 quotes lib/ paths that do not exist: #{inspect(missing)}"
  end
end
