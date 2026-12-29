defmodule ScreensWeb.Screens.Notes do
  @moduledoc """
  The list screen: a title, one button per note, and a log-out button.

  A note button pushes the note screen and hands it the pressed note with
  `{:push, :note, screen, note: note}` (docs/adr/R-019.md). Because it is
  a push, "Back" on the note screen returns here and focus goes back to
  the note button that was pressed.
  """
  use LiveViewNative.UI.Screen, name: :notes, title: "Notes"

  alias LiveViewNative.UI.{Event, Screen, Widget}
  alias ScreensWeb.Notes

  @impl Screen
  @doc """
  Renders `notes-title`, then a `note-<id>` button per note labelled with
  the note's title, then `Log out` (hotkey `Alt+Shift+O`).
  """
  @spec render(map()) :: Widget.t()
  def render(_assigns) do
    note_buttons =
      for note <- Notes.all() do
        Widget.new("Button",
          id: Notes.widget_id(note),
          label: note.title,
          events: [on_press: "open"]
        )
      end

    Widget.new(
      "Column",
      [],
      [Widget.new("Text", [id: "notes-title"], ["Notes"])] ++
        note_buttons ++
        [
          Widget.new("Button",
            id: "log-out",
            label: "Log out",
            action: "log_out",
            events: [on_press: "log_out"]
          )
        ]
    )
  end

  @impl Screen
  @doc """
  `"open"` pushes the note screen with the pressed note; an id that names
  no note does nothing. `"log_out"` switches back to the login screen.
  """
  @spec handle_event(String.t(), Event.t(), Screen.t()) ::
          {:noreply, Screen.t()} | Screen.navigation()
  def handle_event("open", %Event{widget_id: widget_id}, screen) do
    case Notes.from_widget_id(widget_id) do
      nil -> {:noreply, screen}
      note -> {:push, :note, screen, note: note}
    end
  end

  def handle_event("log_out", _event, screen), do: {:switch_to, :login, screen}
end
