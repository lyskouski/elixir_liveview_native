defmodule LiveViewNativeTest.UIFixture.MixProject do
  # A minimal app with a valid `ui:` manifest, used by the R-092 tests of
  # `mix ui.run` and `mix ui.package`. Its router is defined in
  # test/support/ui_project_routers.ex.
  use Mix.Project

  def project do
    [
      app: :ui_fixture,
      version: "0.1.0",
      elixir: "~> 1.15",
      elixirc_paths: [],
      deps: [],
      ui: [
        name: "Fixture",
        id: "dev.phexalia.fixture",
        icon: "assets/icon.svg",
        start: "/",
        router: LiveViewNativeTest.UIProject.CounterRouter,
        permissions: [network: "Loads the notes from the server"]
      ]
    ]
  end
end
