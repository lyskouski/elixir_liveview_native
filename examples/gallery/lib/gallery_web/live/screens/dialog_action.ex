defmodule GalleryWeb.Screens.DialogAction do
  @moduledoc """
  The `DialogAction` screen: the answers of a `Dialog`, the only parent a
  `DialogAction` can have. "Open choices" asks for a plan; the "Team"
  answer is disabled.
  """
  use GalleryWeb.WidgetScreen, name: :dialog_action, title: "DialogAction"

  @answers [{"free", "Free", false}, {"pro", "Pro", false}, {"team", "Team (coming soon)", true}]

  @impl GalleryWeb.WidgetScreen
  @doc "Starts closed, with no plan."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, open: false, plan: "none")

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the opener, a `Dialog` with three `DialogAction`s and the chosen plan."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    actions =
      for {value, label, disabled} <- @answers do
        Widget.new("DialogAction",
          id: "plan-#{value}",
          label: label,
          value: value,
          disabled: disabled
        )
      end

    [
      Widget.new("Button", id: "open-plans", label: "Open choices", events: [on_press: "open"]),
      Widget.new("Text", [id: "plan-value"], ["Plan: #{assigns.plan}"]),
      Widget.new(
        "Dialog",
        [
          id: "plans",
          title: "Choose a plan",
          open: assigns.open,
          opener: "open-plans",
          events: [on_result: "plan", on_dismiss: "dismiss"]
        ],
        [
          Widget.new("Text", [id: "plans-body"], ["You can change your plan at any time."])
          | actions
        ]
      )
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"open\"` opens the dialog; `\"plan\"` and `\"dismiss\"` close it."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("open", _event, screen), do: {:noreply, assign(screen, open: true)}

  def demo_event("plan", %Event{value: value}, screen) do
    case List.keyfind(@answers, value, 0) do
      {_value, _label, false} -> {:noreply, assign(screen, open: false, plan: value)}
      _other -> {:noreply, screen}
    end
  end

  def demo_event("dismiss", _event, screen), do: {:noreply, assign(screen, open: false)}
end
