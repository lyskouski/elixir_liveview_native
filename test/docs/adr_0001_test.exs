defmodule LiveViewNative.Docs.Adr0001Test do
  use ExUnit.Case, async: true

  @adr Path.expand("../../docs/adr/0001-architecture.md", __DIR__)
  @root Path.expand("../..", __DIR__)

  # Planned by R-002 and not created yet. Remove this exclusion once
  # lib/live_view_native/ui/ exists.
  @planned_prefix "lib/live_view_native/ui"

  @required_terms [
    "LiveViewNative.Template.Parser",
    "sigil_LVN",
    "LiveViewNative.TagEngine",
    "LiveViewNative.Template.Engine",
    "LiveViewNative.plugins",
    "LiveViewNative.ContentNegotiator",
    "Phoenix.LiveView",
    "LiveViewNativeTest",
    "Web",
    "Windows",
    "Linux",
    "macOS",
    "iOS",
    "Android",
    ":wx",
    "WebView",
    "SwiftUI",
    "Jetpack",
    "LiveViewNative.UI",
    "lib/live_view_native/ui/"
  ]

  setup_all do
    {:ok, adr: File.read!(@adr)}
  end

  test "has status and required headings", %{adr: adr} do
    assert adr =~ ~r/^Status: Accepted$/m
    assert adr =~ ~r/^## Context$/m
    assert adr =~ ~r/^## Decision$/m
    assert adr =~ ~r/^## Consequences$/m
    assert adr =~ ~r/^## Assumptions$/m
  end

  test "names kept components, platforms and namespace", %{adr: adr} do
    for term <- @required_terms do
      assert String.contains?(adr, term), "ADR 0001 does not mention #{inspect(term)}"
    end
  end

  test "every backticked lib path exists", %{adr: adr} do
    paths =
      ~r/`(lib\/[^`\s]+)`/
      |> Regex.scan(adr, capture: :all_but_first)
      |> List.flatten()
      |> Enum.uniq()

    assert paths != [], "no backticked lib/ paths found in ADR 0001"

    missing =
      paths
      |> Enum.reject(&String.starts_with?(&1, @planned_prefix))
      |> Enum.reject(fn path ->
        full = Path.join(@root, path)

        if String.contains?(path, "*") do
          Path.wildcard(full) != []
        else
          File.exists?(full)
        end
      end)

    assert missing == [], "ADR 0001 quotes lib/ paths that do not exist: #{inspect(missing)}"
  end
end
