defmodule ScreensWeb.Screens.Login do
  @moduledoc """
  The first screen: a title and one demo button that logs in.

  There are no credentials: a real form needs `TextField` and `Form`
  (R-026, R-028). Logging in is a switch, not a push, so the login screen
  is not in the history and "Back" never returns to it.
  """
  use LiveViewNative.UI.Screen, name: :login, title: "Log in"

  alias LiveViewNative.UI.{Event, Screen, Widget}

  @impl Screen
  @doc "Renders the title and the `Log in as demo user` button (hotkey `Alt+Shift+L`)."
  @spec render(map()) :: Widget.t()
  def render(_assigns) do
    Widget.new("Column", [], [
      Widget.new("Text", [id: "login-title"], ["Log in"]),
      Widget.new("Button",
        id: "log-in",
        label: "Log in as demo user",
        action: "log_in",
        events: [on_press: "log_in"]
      )
    ])
  end

  @impl Screen
  @doc "Logs in: switches to the notes screen and clears the history."
  @spec handle_event(String.t(), Event.t(), Screen.t()) :: Screen.navigation()
  def handle_event("log_in", _event, screen), do: {:switch_to, :notes, screen}
end
