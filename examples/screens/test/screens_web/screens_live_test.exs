defmodule ScreensWeb.ScreensLiveTest do
  # Runs through the example's own endpoint, router and layout. The flow,
  # transitions and accessibility of the screens are tested in the library's
  # suite (test/live_view_native/examples/screens_test.exs).
  use ExUnit.Case, async: true
  use LiveViewNative.UI.Test

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  @endpoint ScreensWeb.Endpoint

  doctest ScreensWeb.Notes

  setup do
    {:ok, conn: build_conn()}
  end

  defp title(body) do
    assert [title] = body |> Floki.parse_document!() |> Floki.find("title")
    title |> Floki.text() |> String.trim()
  end

  test "GET / redirects to /screens", %{conn: conn} do
    assert conn |> get("/") |> redirected_to() == "/screens"
  end

  test "GET /screens renders the login screen through the endpoint, router and layout",
       %{conn: conn} do
    body = conn |> get("/screens") |> html_response(200)

    assert body =~ ~s(<html lang="en">)
    assert body =~ "<main>"
    assert body =~ ~s(id="login-title")
    assert body =~ ~s(id="log-in")
    assert body =~ ~s(<script type="module" src="/assets/app.js">)
  end

  test "the page title names the screen of every URL (2.4.2)", %{conn: conn} do
    assert conn |> get("/screens") |> html_response(200) |> title() == "Log in"
    assert conn |> get("/screens/notes") |> html_response(200) |> title() == "Notes"
    assert conn |> get("/screens/note") |> html_response(200) |> title() == "Note"
  end

  test "the page links the library stylesheet, which turns motion off (2.3.3)", %{conn: conn} do
    body = conn |> get("/screens") |> html_response(200)
    assert body =~ ~s(href="/live_view_native_ui/live_view_native_ui.css")

    css = conn |> get("/live_view_native_ui/live_view_native_ui.css") |> response(200)
    assert css =~ "prefers-reduced-motion: reduce"
  end

  test "the viewport allows zoom (1.4.4)", %{conn: conn} do
    body = conn |> get("/screens") |> html_response(200)

    assert body =~
             ~s(<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">)

    refute body =~ "maximum-scale"
    refute body =~ "user-scalable"
  end

  test "the scripts are served", %{conn: conn} do
    for path <- [
          "/live_view_native_ui/live_view_native_ui.js",
          "/live_view_native_ui/live_view_native_ui.css",
          "/vendor/phoenix.mjs",
          "/vendor/phoenix_live_view.esm.js",
          "/assets/app.js"
        ] do
      assert conn |> get(path) |> response(200), path
    end
  end

  test "app.js registers the library hooks, so LvnScreen and LvnHotkeys both run",
       %{conn: conn} do
    js = conn |> get("/assets/app.js") |> response(200)
    assert js =~ ~s(import {Hooks} from "/live_view_native_ui/live_view_native_ui.js")
    assert js =~ "hooks: {...Hooks}"
  end

  test "the example adds no CSS of its own" do
    assert Path.wildcard(Path.join(:code.priv_dir(:screens), "**/*.css")) == []
  end

  test "log in, open a note and go back", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/screens")

    view |> tap("log-in") |> tap("note-2")
    assert_widget(view, id: "note-heading", text: ScreensWeb.Notes.get(2).title)

    view |> tap("back") |> assert_accessible()
    assert_widget(view, id: "notes-title", text: "Notes")
  end
end
