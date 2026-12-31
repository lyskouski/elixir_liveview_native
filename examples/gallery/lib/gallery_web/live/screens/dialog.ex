defmodule GalleryWeb.Screens.Dialog do
  @moduledoc """
  The `Dialog` screen: "Open dialog" asks whether to discard a draft. The
  dialog closes through one of its two actions or through Escape, the
  scrim or its close button, and focus returns to the opener.
  """
  use GalleryWeb.WidgetScreen, name: :dialog, title: "Dialog"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts closed, with no answer."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, open: false, answer: "none")

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the opener, the `Dialog` with two `DialogAction`s and the last answer."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("Button", id: "open-dialog", label: "Open dialog", events: [on_press: "open"]),
      Widget.new("Text", [id: "dialog-answer"], ["Last answer: #{assigns.answer}"]),
      Widget.new(
        "Dialog",
        [
          id: "discard",
          title: "Discard draft?",
          open: assigns.open,
          opener: "open-dialog",
          events: [on_result: "answer", on_dismiss: "dismiss"]
        ],
        [
          Widget.new("Text", [id: "discard-body"], ["Your changes to this draft will be lost."]),
          Widget.new("DialogAction", id: "discard-keep", label: "Keep editing", value: "keep"),
          Widget.new("DialogAction", id: "discard-confirm", label: "Discard", value: "discard")
        ]
      )
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"open\"` opens the dialog; `\"answer\"` and `\"dismiss\"` close it and record why."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("open", _event, screen), do: {:noreply, assign(screen, open: true)}

  def demo_event("answer", %Event{value: value}, screen) when value in ["keep", "discard"],
    do: {:noreply, assign(screen, open: false, answer: value)}

  def demo_event("answer", _event, screen), do: {:noreply, screen}

  def demo_event("dismiss", _event, screen),
    do: {:noreply, assign(screen, open: false, answer: "dismissed")}
end
