defmodule HotReloadFixture.Application do
  # Starts one Agent that holds a fresh reference, so a test can tell that
  # the app was restarted.
  @moduledoc false
  use Application

  @impl true
  def start(_type, _args) do
    children = [
      %{
        id: HotReloadFixture.Boot,
        start: {Agent, :start_link, [&make_ref/0, [name: HotReloadFixture.Boot]]}
      }
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: HotReloadFixture.Supervisor)
  end
end
