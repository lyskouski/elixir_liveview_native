defmodule LiveViewNative.UI.Window.MockBackend do
  @moduledoc false
  # A window backend for tests (docs/adr/R-039.md, D9). It draws nothing.
  #
  # Every callback sends {:mock_window_backend, callback, args} to the pid in
  # the :mock_window_backend_pid application env. open/1 also sends
  # {:mock_window_backend, :handle, handle}, so a test can simulate a close.
  # Set :mock_window_backend_open to {:error, reason} to make open/1 fail.

  @behaviour LiveViewNative.UI.Window.Backend

  @impl true
  def open(config) do
    notify(:open, [config])

    case Application.get_env(:live_view_native, :mock_window_backend_open) do
      {:error, reason} ->
        {:error, reason}

      _ ->
        handle = %{ref: make_ref(), owner: config.owner}
        notify(:handle, handle)
        {:ok, handle}
    end
  end

  @impl true
  def set_title(handle, title) do
    notify(:set_title, [handle, title])
    :ok
  end

  @impl true
  def close(handle) do
    notify(:close, [handle])
    :ok
  end

  @doc false
  # Does what the real backend does when the user closes the window.
  def simulate_close(%{owner: owner} = handle) do
    send(owner, {:lvn_window_backend, handle, :closed})
    :ok
  end

  defp notify(callback, args) do
    if pid = Application.get_env(:live_view_native, :mock_window_backend_pid) do
      send(pid, {:mock_window_backend, callback, args})
    end
  end
end
