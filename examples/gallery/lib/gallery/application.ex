defmodule Gallery.Application do
  @moduledoc false
  use Application

  @impl Application
  def start(_type, _args) do
    children = [
      {Phoenix.PubSub, name: Gallery.PubSub},
      GalleryWeb.Endpoint
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: Gallery.Supervisor)
  end
end
