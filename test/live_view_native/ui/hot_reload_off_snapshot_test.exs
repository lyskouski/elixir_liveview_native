defmodule LiveViewNative.UI.HotReloadOffSnapshotTest do
  # R-095, acceptance criterion "with hot reload off, the HTML of every page
  # of examples/counter, examples/screens and examples/gallery is identical
  # to the output before this change" (docs/adr/R-095.md, test 12).
  #
  # The snapshots under test/fixtures/hot_reload_snapshots/ were written
  # with UPDATE_SNAPSHOTS=1 from the code *before* R-095 changed anything.
  # Each one is the exact string the LiveView's `render/1` returns for the
  # connected view, so a byte of new markup (an overlay, an announcer, a
  # hook attribute) makes the test fail.
  use ExUnit.Case, async: false

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias GalleryWeb.Catalog

  @endpoint LiveViewNativeTest.Endpoint
  @dir Path.expand("../../fixtures/hot_reload_snapshots", __DIR__)

  setup do
    conn =
      build_conn()
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_req_header("accept", "text/html")

    {:ok, conn: conn}
  end

  defp pages do
    [
      {"counter", "/examples/counter"},
      {"screens", "/screens"},
      {"screens_notes", "/screens/notes"},
      {"screens_note", "/screens/note"},
      {"gallery", "/gallery"}
    ] ++ Enum.map(Catalog.entries(), &{"gallery_#{&1.name}", "/gallery/#{&1.name}"})
  end

  # The exact output of the view module's `render/1` for the connected
  # view's assigns.
  defp rendered(view) do
    %{socket: socket} = :sys.get_state(view.pid)
    socket.view.render(socket.assigns) |> rendered_to_string()
  end

  defp assert_snapshot(html, name) do
    file = Path.join(@dir, name <> ".html")

    if System.get_env("UPDATE_SNAPSHOTS") == "1" do
      File.mkdir_p!(@dir)
      File.write!(file, html <> "\n")
    else
      assert File.exists?(file), "snapshot #{file} is missing"
      assert File.read!(file) == html <> "\n", "the page #{name} differs from #{file}"
    end
  end

  test "hot reload is not running in the test VM" do
    refute LiveViewNative.UI.HotReload |> Process.whereis()
  end

  test "every example page renders byte for byte as before R-095", %{conn: conn} do
    for {name, path} <- pages() do
      {:ok, view, _html} = live(conn, path)
      assert_snapshot(rendered(view), name)
    end
  end
end
