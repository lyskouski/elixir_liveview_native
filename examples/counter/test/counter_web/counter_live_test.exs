defmodule CounterWeb.CounterLiveTest do
  use ExUnit.Case, async: true
  use LiveViewNative.UI.Test

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  @endpoint CounterWeb.Endpoint

  setup do
    {:ok, conn: build_conn()}
  end

  test "GET / renders the page through the endpoint, router and layout", %{conn: conn} do
    body = conn |> get("/") |> html_response(200)

    assert body =~ ~s(<html lang="en">)
    assert body =~ ~r/<title[^>]*>[^<]*Counter/
    assert body =~ "<main>"
    assert body =~ ~s(href="/live_view_native_ui/live_view_native_ui.css")
    assert body =~ ~s(id="count")
    assert body =~ "Count: 0"
    assert body =~ ~s(<script type="module" src="/assets/app.js">)
  end

  test "the viewport allows zoom (1.4.4)", %{conn: conn} do
    body = conn |> get("/") |> html_response(200)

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

  test "the example adds no CSS of its own" do
    assert Path.wildcard(Path.join(:code.priv_dir(:counter), "**/*.css")) == []
  end

  test "pressing + updates the label", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/")

    view
    |> tap("inc")
    |> assert_widget(id: "count", text: "Count: 1")
  end
end
