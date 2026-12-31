defmodule CounterWeb.LayoutsTest do
  # The page title comes from the ui: manifest in mix.exs, which is the only
  # place the app name is written (docs/adr/R-092.md, WCAG 2.4.2).
  use ExUnit.Case, async: true

  import Phoenix.ConnTest

  @endpoint CounterWeb.Endpoint

  test "the manifest names the app" do
    assert %LiveViewNative.UI.Project{name: "Counter", id: "dev.livien.counter", start: "/"} =
             LiveViewNative.UI.Project.current()
  end

  test "the <title> of the start path is the manifest name (2.4.2)" do
    body = build_conn() |> get("/") |> html_response(200)
    assert [title] = body |> Floki.parse_document!() |> Floki.find("title")
    assert title |> Floki.text() |> String.trim() == LiveViewNative.UI.Project.current().name
  end

  test "the layout no longer holds a second copy of the name" do
    source = File.read!(Path.expand("../../lib/counter_web/layouts.ex", __DIR__))
    refute source =~ ~s("Counter")
    assert source =~ "LiveViewNative.UI.Project.current().name"
  end
end
