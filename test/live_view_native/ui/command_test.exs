defmodule LiveViewNative.UI.CommandTest do
  # R-040 (docs/adr/R-040.md, D1): command constructors. Not async: the icon
  # tests write the :project application env.
  use ExUnit.Case, async: false

  alias LiveViewNative.UI.{Action, Command}

  doctest LiveViewNative.UI.Command

  setup do
    previous = Application.fetch_env(:live_view_native, :project)

    on_exit(fn ->
      case previous do
        {:ok, value} -> Application.put_env(:live_view_native, :project, value)
        :error -> Application.delete_env(:live_view_native, :project)
      end
    end)

    dir = Path.join(System.tmp_dir!(), "lvn_command_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    icon = Path.join(dir, "tray.png")
    File.write!(icon, "png")

    {:ok, icon: icon, save: Action.new!(id: :save, label: "Save")}
  end

  defp fields({:error, errors}), do: Enum.map(errors, & &1.field)
  defp reasons({:error, errors}), do: Enum.map(errors, &{&1.field, &1.reason})

  describe "valid input" do
    test "each of the 7 constructors returns a command with the defaults", ctx do
      assert {:ok, %Command{kind: :open_file, id: "o", reply: "r", params: params}} =
               Command.open_file(id: "o", reply: "r", title: "Open")

      assert params == %{title: "Open", filters: [], multiple: false}

      assert {:ok, %Command{kind: :save_file, params: params}} =
               Command.save_file(id: "s", reply: "r", title: "Save")

      assert params == %{title: "Save", suggested_name: nil, filters: []}

      assert {:ok, %Command{kind: :notify, reply: nil, params: %{title: "Hi", body: nil}}} =
               Command.notify(id: "n", title: "Hi")

      menus = [%{label: "File", items: [ctx.save, :separator]}]

      assert {:ok, %Command{kind: :set_menu, id: "menu", reply: "m", params: %{menus: ^menus}}} =
               Command.set_menu(reply: "m", menus: menus)

      assert {:ok, %Command{kind: :clear_menu, id: "menu", reply: nil}} = Command.clear_menu()

      assert {:ok, %Command{kind: :set_tray, id: "tray", params: params}} =
               Command.set_tray(reply: "t", icon: ctx.icon, tooltip: "Notes", items: [ctx.save])

      assert params == %{icon: ctx.icon, tooltip: "Notes", items: [ctx.save]}

      assert {:ok, %Command{kind: :clear_tray, id: "tray", reply: nil}} = Command.clear_tray()
      assert {:ok, %Command{reply: "r", id: "x"}} = Command.clear_tray(reply: "r", id: "x")
    end

    test "filters and extensions like tar.gz are accepted" do
      filters = [%{label: "Archives", extensions: ["tar.gz", "zip"]}]

      assert {:ok, %Command{params: %{filters: ^filters, multiple: true}}} =
               Command.open_file(
                 id: "o",
                 reply: "r",
                 title: "T",
                 filters: filters,
                 multiple: true
               )
    end
  end

  describe "errors" do
    test "blank or non-string id, title, tooltip, menu label and notification title", ctx do
      assert reasons(Command.open_file(id: " ", reply: "r", title: "")) ==
               [{:id, :blank}, {:title, :blank}]

      assert reasons(Command.notify(id: :n, title: nil)) == [{:id, :invalid}, {:title, :invalid}]

      assert reasons(
               Command.set_tray(reply: "t", icon: ctx.icon, tooltip: "  ", items: [ctx.save])
             ) ==
               [{:tooltip, :blank}]

      assert reasons(Command.set_menu(reply: "m", menus: [%{label: "", items: [ctx.save]}])) ==
               [{{:menus, 0}, :blank}]
    end

    test "a non-string reply" do
      assert reasons(Command.open_file(id: "o", reply: :done, title: "T")) ==
               [{:reply, :invalid_reply}]

      assert reasons(Command.notify(id: "n", title: "T", reply: 1)) == [{:reply, :invalid_reply}]
      assert reasons(Command.clear_menu(reply: "")) == [{:reply, :invalid_reply}]
    end

    test "filters without a label, with a | label, empty or wildcard extensions" do
      filters = [
        %{extensions: ["txt"]},
        %{label: "A|B", extensions: ["txt"]},
        %{label: "Empty", extensions: []},
        %{label: "Star", extensions: ["*"]},
        %{label: "Dot", extensions: [".txt"]},
        :bad
      ]

      assert reasons(Command.save_file(id: "s", reply: "r", title: "T", filters: filters)) == [
               {{:filters, 0}, :missing_label},
               {{:filters, 1}, :invalid_label},
               {{:filters, 2}, :empty_extensions},
               {{:filters, 3}, :invalid_extension},
               {{:filters, 4}, :invalid_extension},
               {{:filters, 5}, :missing_label}
             ]
    end

    test "set_tray without a tooltip is rejected, so the icon always has a name (1.1.1)", ctx do
      assert reasons(Command.set_tray(reply: "t", icon: ctx.icon, items: [ctx.save])) ==
               [{:tooltip, :required}]

      assert reasons(Command.set_tray(reply: "t", icon: ctx.icon, tooltip: "", items: [ctx.save])) ==
               [{:tooltip, :blank}]
    end

    test "a missing icon file; the message does not quote the path", ctx do
      missing = Path.join(Path.dirname(ctx.icon), "missing.png")

      assert {:error, [%{field: :icon, reason: :icon_not_found, message: message}]} =
               Command.set_tray(reply: "t", icon: missing, tooltip: "N", items: [ctx.save])

      refute message =~ missing
      refute message =~ "missing.png"

      assert reasons(
               Command.set_tray(reply: "t", icon: "../x.png", tooltip: "N", items: [ctx.save])
             ) ==
               [{:icon, :icon_not_found}]
    end

    test "a relative icon is found under the app's priv/static", ctx do
      Application.put_env(:live_view_native, :project,
        app: :live_view_native,
        name: "Test",
        id: "dev.phexalia.test",
        version: "0.1.0",
        icon: "assets/icon.svg",
        start: "/",
        router: LiveViewNativeTest.DesktopRouter,
        permissions: []
      )

      css = Application.app_dir(:live_view_native, "priv/static/live_view_native_ui.css")

      assert {:ok, %Command{params: %{icon: ^css}}} =
               Command.set_tray(
                 reply: "t",
                 icon: "live_view_native_ui.css",
                 tooltip: "N",
                 items: [ctx.save]
               )

      assert reasons(
               Command.set_tray(reply: "t", icon: "nope.png", tooltip: "N", items: [ctx.save])
             ) == [{:icon, :icon_not_found}]
    end

    test "a relative icon without a manifest", ctx do
      Application.delete_env(:live_view_native, :project)

      result = Command.set_tray(reply: "t", icon: "tray.png", tooltip: "N", items: [ctx.save])
      assert reasons(result) in [[{:icon, :no_manifest}], [{:icon, :icon_not_found}]]
    end

    test "menu items that are not actions or :separator, and duplicate action ids", ctx do
      assert reasons(
               Command.set_menu(reply: "m", menus: [%{label: "File", items: [ctx.save, "x"]}])
             ) ==
               [{{:menus, 0}, :invalid_item}]

      assert reasons(Command.set_tray(reply: "t", icon: ctx.icon, tooltip: "N", items: [:sep])) ==
               [{{:items, 0}, :invalid_item}]

      assert reasons(
               Command.set_menu(
                 reply: "m",
                 menus: [%{label: "A", items: [ctx.save]}, %{label: "B", items: [ctx.save]}]
               )
             ) == [{:menus, :duplicate_action}]

      assert reasons(Command.set_menu(reply: "m", menus: [])) == [{:menus, :invalid}]
    end

    test "an unknown option" do
      assert reasons(Command.notify(id: "n", title: "T", sound: true)) ==
               [{:sound, :unknown_option}]
    end

    test "every problem at once, in field order, and never a raise" do
      result = Command.open_file(id: "", reply: nil, title: 1, multiple: :yes, extra: 1)
      assert fields(result) == [:id, :reply, :title, :multiple, :extra]

      assert {:error, [%{field: :opts, reason: :invalid_opts}]} = Command.open_file(:bad)
      assert {:error, [%{field: :opts}]} = Command.set_menu(%{reply: "m"})
      assert {:error, [%{field: :opts}]} = Command.clear_tray([1, 2])

      assert {:error, _} =
               Command.save_file(id: "s", reply: "r", title: "T", suggested_name: "a/b")
    end
  end
end
