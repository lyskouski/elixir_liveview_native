defmodule LiveViewNative.UI.Services.Unsupported do
  @moduledoc """
  The default services implementation for every target without native
  services: today the Web and mobile (`docs/adr/R-040.md`, D4).

  It answers every command at once with `{:error, :unsupported}` and
  reports every service as unavailable, so a screen runs unchanged on
  these targets and can show its own in-page fallback.

  ## Accessibility

  Nothing native is shown, so the screen's own widgets stay the only way
  in. A screen that gets `{:error, :unsupported}` for a notification shows
  the message in the page instead, for example in a
  `LiveViewNative.UI.Widgets.Snackbar`, which is announced (4.1.3).
  """

  alias LiveViewNative.UI.Command

  @doc """
  Sends `{:lvn_service, ref, {:error, :unsupported}}` to `pid` and returns
  `:ok`.
  """
  @spec run(Command.t(), {pid(), reference()}) :: :ok
  def run(%Command{}, {pid, ref}) do
    send(pid, {:lvn_service, ref, {:error, :unsupported}})
    :ok
  end

  @doc "Always `false`."
  @spec supported?(atom()) :: false
  def supported?(_service), do: false
end
