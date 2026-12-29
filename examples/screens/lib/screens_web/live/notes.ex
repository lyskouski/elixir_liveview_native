# This directory is also compiled into the test build of `live_view_native`
# (root `mix.exs`, `elixirc_paths(:test)`, see docs/adr/R-011.md and
# docs/adr/R-019.md). Its files may depend only on Phoenix,
# `:live_view_native` and each other, never on another `Screens` or
# `ScreensWeb` module outside this directory.
defmodule ScreensWeb.Notes do
  @moduledoc """
  The three static notes of the screens example. There is no database.

  Every note has a distinct title, so the list buttons have distinct
  accessible names (WCAG 2.4.6, 4.1.2).
  """

  @typedoc "A note: an integer id, a title and a body."
  @type note :: %{id: pos_integer(), title: String.t(), body: String.t()}

  @notes [
    %{id: 1, title: "Shopping list", body: "Milk, bread and two lemons."},
    %{id: 2, title: "Meeting notes", body: "Ship the screens example on Friday."},
    %{id: 3, title: "Book ideas", body: "A field guide to keyboard shortcuts."}
  ]

  @doc """
  Returns every note, in display order.

      iex> ScreensWeb.Notes.all() |> Enum.map(& &1.id)
      [1, 2, 3]

  """
  @spec all() :: [note()]
  def all, do: @notes

  @doc """
  Returns the note with `id`, or `nil`.

      iex> ScreensWeb.Notes.get(2).title
      "Meeting notes"
      iex> ScreensWeb.Notes.get(99)
      nil

  """
  @spec get(term()) :: note() | nil
  def get(id), do: Enum.find(@notes, &(&1.id == id))

  @doc """
  Returns the widget id of the list button that opens `note`, such as
  `"note-2"`.

      iex> ScreensWeb.Notes.widget_id(%{id: 2})
      "note-2"

  """
  @spec widget_id(%{id: pos_integer()}) :: String.t()
  def widget_id(%{id: id}), do: "note-#{id}"

  @doc """
  Returns the note whose list button has the widget id `widget_id`, or
  `nil`.

      iex> ScreensWeb.Notes.from_widget_id("note-3").title
      "Book ideas"
      iex> ScreensWeb.Notes.from_widget_id("log-out")
      nil

  """
  @spec from_widget_id(term()) :: note() | nil
  def from_widget_id(widget_id), do: Enum.find(@notes, &(widget_id(&1) == widget_id))
end
