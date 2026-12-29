defmodule ScreensWeb.Screens.Note do
  @moduledoc """
  The detail screen: the title and body of the note handed over by the
  notes screen, and a "Back" button.

  The note arrives as the `:note` assign of a navigation request
  (docs/adr/R-019.md). It is not in the URL, so a deep link to
  `/screens/note` or a reload opens this screen without a note. It then
  shows "No note selected" and an "All notes" button instead of "Back",
  because a deep link has an empty history and "Back" would do nothing.
  """
  use LiveViewNative.UI.Screen, name: :note, title: "Note"

  alias LiveViewNative.UI.{Event, Screen, Widget}

  @impl Screen
  @doc "Starts with no note."
  @spec mount(map(), Screen.t()) :: {:ok, Screen.t()}
  def mount(_params, screen), do: {:ok, assign(screen, note: nil)}

  @impl Screen
  @doc """
  Renders `note-heading`, `note-body` and `Back` (hotkey
  `Alt+Shift+ArrowLeft`), or the empty state when there is no note.
  """
  @spec render(map()) :: Widget.t()
  def render(%{note: nil}) do
    Widget.new("Column", [], [
      Widget.new("Text", [id: "no-note"], ["No note selected"]),
      Widget.new("Button", id: "all-notes", label: "All notes", events: [on_press: "all_notes"])
    ])
  end

  def render(%{note: note}) do
    Widget.new("Column", [], [
      Widget.new("Text", [id: "note-heading"], [note.title]),
      Widget.new("Text", [id: "note-body"], [note.body]),
      Widget.new("Button", id: "back", label: "Back", action: "back", events: [on_press: "back"])
    ])
  end

  @impl Screen
  @doc "`\"back\"` goes back one step; `\"all_notes\"` switches to the notes screen."
  @spec handle_event(String.t(), Event.t(), Screen.t()) :: Screen.navigation()
  def handle_event("back", _event, screen), do: {:pop, screen}
  def handle_event("all_notes", _event, screen), do: {:switch_to, :notes, screen}
end
