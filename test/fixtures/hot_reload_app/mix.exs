defmodule HotReloadFixture.MixProject do
  # A small app for the R-095 hot reload tests
  # (test/live_view_native/ui/hot_reload_test.exs). The tests copy this
  # directory to a temporary one, compile it into the running test VM with
  # `Mix.Project.in_project/4`, edit its files and reload them. It has no
  # deps: everything it uses is already loaded in the test VM. Its routes
  # are /hot_reload and /hot_reload/plain in config/test.exs.
  use Mix.Project

  def project do
    [
      app: :hot_reload_fixture,
      version: "0.1.0",
      elixir: "~> 1.15",
      elixirc_paths: ["lib"],
      consolidate_protocols: false,
      deps: [],
      ui: [
        name: "Hot reload fixture",
        id: "dev.phexalia.hotreload",
        start: "/hot_reload"
      ]
    ]
  end

  def application do
    [mod: {HotReloadFixture.Application, []}]
  end
end
