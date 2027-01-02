defmodule Screens.MixProject do
  use Mix.Project

  def project do
    [
      app: :screens,
      version: "0.1.0",
      elixir: "~> 1.15",
      elixirc_paths: ["lib"],
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      # The app manifest, declared once (docs/adr/R-092.md).
      ui: [
        name: "Screens",
        id: "dev.phexalia.screens",
        icon: "assets/icon.svg",
        start: "/screens",
        router: ScreensWeb.Router,
        permissions: []
      ]
    ]
  end

  def application do
    [
      mod: {Screens.Application, []},
      extra_applications: [:logger]
    ]
  end

  # The same dependencies as examples/counter; the Phoenix versions follow
  # the root `mix.exs` of `live_view_native`.
  defp deps do
    [
      {:live_view_native, path: "../.."},
      {:phoenix, "~> 1.7.21"},
      {:phoenix_live_view, "~> 1.0.18"},
      {:phoenix_html, "~> 4.1"},
      {:plug_cowboy, "~> 2.5"},
      {:jason, "~> 1.2"},
      {:floki, ">= 0.30.0", only: :test}
    ]
  end
end
