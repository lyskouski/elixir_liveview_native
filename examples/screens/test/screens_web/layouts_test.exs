defmodule ScreensWeb.LayoutsTest do
  # The default page title comes from the ui: manifest in mix.exs, which is
  # the only place the app name is written (docs/adr/R-092.md, WCAG 2.4.2).
  # Every screen sets its own :page_title, which replaces the default.
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias LiveViewNative.UI.Project

  test "the manifest names the app" do
    assert %Project{
             name: "Screens",
             id: "dev.phexalia.screens",
             start: "/screens"
           } = Project.current()
  end

  test "with no screen title, the <title> is the manifest name (2.4.2)" do
    html = rendered_to_string(ScreensWeb.Layouts.root(%{inner_content: ""}))

    assert [title] = html |> Floki.parse_document!() |> Floki.find("title")
    assert title |> Floki.text() |> String.trim() == "Screens"
  end

  test "the layout no longer holds a second copy of the name" do
    source = File.read!(Path.expand("../../lib/screens_web/layouts.ex", __DIR__))
    refute source =~ ~s("Screens")
    assert source =~ "LiveViewNative.UI.Project.current().name"
  end
end
