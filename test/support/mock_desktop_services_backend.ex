defmodule LiveViewNative.UI.Desktop.Services.MockBackend do
  @moduledoc false
  # A desktop services backend for tests (docs/adr/R-040.md, D8). It draws
  # nothing.
  #
  # Every callback sends {:mock_desktop_services, callback, args} to the pid
  # in the :mock_desktop_services_pid application env.
  #
  #   * :mock_desktop_services_result, a map %{callback => {:error, reason} |
  #     :raise}, makes a callback return the error or raise.
  #   * :mock_desktop_services_supported, a map %{service => boolean} or a
  #     boolean, overrides supported?/2. The default is true.
  #
  # The latest reply of each handle and kind (:menu, :tray, :file), and the
  # reply of each notification ref, is kept in a public ETS table, so the
  # simulate_* functions can send results the way the real backend does.
  # Call reset/0 in setup.

  @behaviour LiveViewNative.UI.Desktop.Services.Backend

  @table __MODULE__

  @impl true
  def supported?(handle, service) do
    notify(:supported?, [handle, service])

    case Application.get_env(:live_view_native, :mock_desktop_services_supported, true) do
      value when is_boolean(value) -> value
      %{} = map -> Map.get(map, service, true)
    end
  end

  @impl true
  def set_menu(handle, menus, reply) do
    respond(:set_menu, [handle, menus, reply], fn ->
      store({handle, :menu}, reply)
      # R-064: the item maps, so simulate_accelerator/2 can check that a
      # real accelerator exists for the item.
      store({handle, :menu_items}, for(menu <- menus, %{} = item <- menu.items, do: item))
    end)
  end

  @impl true
  def clear_menu(handle) do
    respond(:clear_menu, [handle], fn ->
      delete({handle, :menu})
      delete({handle, :menu_items})
    end)
  end

  @impl true
  def set_tray(handle, tray, reply) do
    respond(:set_tray, [handle, tray, reply], fn -> store({handle, :tray}, reply) end)
  end

  @impl true
  def clear_tray(handle) do
    respond(:clear_tray, [handle], fn -> delete({handle, :tray}) end)
  end

  @impl true
  def open_file(handle, params, reply) do
    respond(:open_file, [handle, params, reply], fn -> store({handle, :file}, reply) end)
  end

  @impl true
  def save_file(handle, params, reply) do
    respond(:save_file, [handle, params, reply], fn -> store({handle, :file}, reply) end)
  end

  @impl true
  def notify(handle, params, {_pid, ref} = reply) do
    respond(:notify, [handle, params, reply], fn -> store({:notification, ref}, reply) end)
  end

  @impl true
  def restore_focus(handle) do
    notify(:restore_focus, [handle])
    :ok
  end

  # -- simulators --------------------------------------------------------------------

  def simulate_menu_select(handle, action_id),
    do: deliver({handle, :menu}, {:select, :menu, action_id})

  # R-064 (docs/adr/R-064.md, D10): what a native menu accelerator sends.
  # It is the same message as a selection, and raises when the latest menu
  # has no item for the action or the item has `hotkey: nil`, because no
  # real accelerator could fire then.
  def simulate_accelerator(handle, action_id) do
    case Enum.find(menu_items(handle), &(&1.id == action_id)) do
      %{hotkey: %LiveViewNative.UI.Action.Hotkey{}} ->
        deliver({handle, :menu}, {:select, :menu, action_id})

      _none ->
        raise ArgumentError,
              "the menu has no item #{inspect(action_id)} with a hotkey, so no accelerator can fire"
    end
  end

  def menu_items(handle) do
    ensure_table()

    case :ets.lookup(@table, {handle, :menu_items}) do
      [{_key, items}] -> items
      [] -> []
    end
  end

  def simulate_tray_select(handle, action_id),
    do: deliver({handle, :tray}, {:select, :tray, action_id})

  def simulate_file_result(handle, result), do: deliver({handle, :file}, result)

  def simulate_notification(ref, event), do: deliver({:notification, ref}, event)

  def reset do
    ensure_table()
    :ets.delete_all_objects(@table)
    :ok
  end

  # -- helpers -----------------------------------------------------------------------

  defp respond(callback, args, on_ok) do
    notify(callback, args)

    case Map.get(configured_results(), callback) do
      :raise ->
        raise "mock #{callback} failed"

      {:error, reason} ->
        {:error, reason}

      nil ->
        on_ok.()
        :ok
    end
  end

  defp configured_results,
    do: Application.get_env(:live_view_native, :mock_desktop_services_result, %{})

  defp deliver(key, result) do
    ensure_table()

    case :ets.lookup(@table, key) do
      [{^key, {pid, ref}}] ->
        send(pid, {:lvn_service, ref, result})
        :ok

      [] ->
        {:error, :no_reply}
    end
  end

  defp store(key, reply) do
    ensure_table()
    :ets.insert(@table, {key, reply})
  end

  defp delete(key) do
    ensure_table()
    :ets.delete(@table, key)
  end

  # The table is owned by a process of its own, so it outlives the test and
  # LiveView processes that use it.
  defp ensure_table do
    if :ets.whereis(@table) == :undefined do
      parent = self()

      spawn(fn ->
        try do
          :ets.new(@table, [:named_table, :public, :set])
        rescue
          ArgumentError -> :ok
        end

        send(parent, {__MODULE__, :table_ready})
        Process.sleep(:infinity)
      end)

      receive do
        {__MODULE__, :table_ready} -> :ok
      after
        1_000 -> :ok
      end
    end
  end

  defp notify(callback, args) do
    if pid = Application.get_env(:live_view_native, :mock_desktop_services_pid) do
      send(pid, {:mock_desktop_services, callback, args})
    end
  end
end
