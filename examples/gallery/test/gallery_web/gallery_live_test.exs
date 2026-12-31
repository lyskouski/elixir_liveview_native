defmodule GalleryWeb.GalleryLiveTest do
  # Runs through the example's own endpoint, router and layout. Every screen,
  # the navigation, the hotkeys and the accessibility checks are tested in
  # the library's suite (test/live_view_native/examples/gallery_test.exs).
  use ExUnit.Case, async: true
  use LiveViewNative.UI.Test

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias GalleryWeb.Catalog

  @endpoint GalleryWeb.Endpoint

  doctest GalleryWeb.Catalog

  setup do
    {:ok, conn: build_conn()}
  end

  defp parse(body), do: Floki.parse_document!(body)

  defp title(body) do
    assert [title] = body |> parse() |> Floki.find("title")
    title |> Floki.text() |> String.trim()
  end

  test "GET / redirects to /gallery", %{conn: conn} do
    assert conn |> get("/") |> redirected_to() == "/gallery"
  end

  test "GET /gallery renders the index through the endpoint, router and layout",
       %{conn: conn} do
    body = conn |> get("/gallery") |> html_response(200)

    assert body =~ ~s(<html lang="en">)
    assert body =~ ~s(href="/live_view_native_ui/live_view_native_ui.css")
    assert body =~ ~s(<script type="module" src="/assets/app.js">)
    assert body =~ ~s(id="open-slider")
  end

  test "every page has exactly one main landmark, the Scaffold's (1.3.1)", %{conn: conn} do
    for path <- ["/gallery" | Enum.map(Catalog.entries(), &"/gallery/#{&1.name}")] do
      body = conn |> get(path) |> html_response(200)
      assert [{"main", _, _}] = body |> parse() |> Floki.find("main"), path
    end
  end

  test "the page title names the screen of every URL (2.4.2)", %{conn: conn} do
    assert conn |> get("/gallery") |> html_response(200) |> title() == "Widget gallery"

    for entry <- Catalog.entries() do
      assert conn |> get("/gallery/#{entry.name}") |> html_response(200) |> title() ==
               entry.title
    end
  end

  test "the page links the library stylesheet, which turns motion off (2.3.3)", %{conn: conn} do
    css = conn |> get("/live_view_native_ui/live_view_native_ui.css") |> response(200)
    assert css =~ "prefers-reduced-motion: reduce"
  end

  test "the viewport allows zoom (1.4.4)", %{conn: conn} do
    body = conn |> get("/gallery") |> html_response(200)

    assert body =~
             ~s(<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">)

    refute body =~ "maximum-scale"
    refute body =~ "user-scalable"
  end

  test "the scripts and the sample image are served", %{conn: conn} do
    for path <- [
          "/live_view_native_ui/live_view_native_ui.js",
          "/live_view_native_ui/live_view_native_ui.css",
          "/vendor/phoenix.mjs",
          "/vendor/phoenix_live_view.esm.js",
          "/assets/app.js",
          "/images/sample.svg"
        ] do
      assert conn |> get(path) |> response(200), path
    end
  end

  test "app.js registers every library hook", %{conn: conn} do
    js = conn |> get("/assets/app.js") |> response(200)
    assert js =~ ~s(import {Hooks} from "/live_view_native_ui/live_view_native_ui.js")
    assert js =~ "hooks: {...Hooks}"
  end

  test "the example adds no CSS of its own" do
    assert Path.wildcard(Path.join(:code.priv_dir(:gallery), "**/*.css")) == []
  end

  test "open a widget screen and go back", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/gallery")

    view |> tap("open-slider") |> assert_accessible()
    assert_widget(view, id: "volume", role: :slider, name: "Volume")

    view |> tap("back") |> assert_accessible()
    assert_widget(view, id: "open-slider", role: :button, name: "Slider")
  end
end
