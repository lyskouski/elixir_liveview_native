defmodule Screens.Application do
  @moduledoc false
  use Application

  @impl Application
  def start(_type, _args) do
    children = [
      {Phoenix.PubSub, name: Screens.PubSub},
      ScreensWeb.Endpoint
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: Screens.Supervisor)
  end
end
