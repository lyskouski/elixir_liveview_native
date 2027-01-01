defmodule LiveViewNative.MixProject do
  use Mix.Project

  @version "0.4.0-rc.1"
  @source_url "https://github.com/liveview-native/live_view_native"

  def project do
    [
      app: :live_view_native,
      version: @version,
      elixir: "~> 1.15",
      # The :wx modules are called only at run time by the desktop window
      # backend (docs/adr/R-039.md, D6), so the project also compiles on an
      # OTP build without :wx.
      xref: [
        exclude: [
          Floki,
          :wx,
          :wxe_util,
          :wxFrame,
          :wxWindow,
          :wxWebView,
          :wxEvtHandler,
          :wxSizer,
          :wxBoxSizer,
          :wxMenuBar,
          :wxMenu,
          :wxMenuItem,
          :wxTaskBarIcon,
          :wxIcon,
          :wxFileDialog,
          :wxDialog,
          :wxNotificationMessage,
          :wx_misc
        ]
      ],
      description: description(),
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      package: package(),
      elixirc_paths: elixirc_paths(Mix.env()),
      docs: docs(),
      dialyzer: dialyzer()
    ]
  end

  # PLTs live in priv/plts so CI can cache them between runs. :mix is for
  # the Mix tasks in lib/mix, :wx for the desktop window backend
  # (docs/adr/R-039.md, D6), :ex_unit for LiveViewNativeTest, :iex for
  # LiveViewNative.UI.Build. It runs in MIX_ENV=test (cli/0):
  # lib/live_view_native/test calls Floki, a test-only dependency.
  defp dialyzer do
    [
      plt_local_path: "priv/plts",
      plt_core_path: "priv/plts",
      plt_add_apps: [:mix, :ex_unit, :iex, :wx],
      ignore_warnings: ".dialyzer_ignore.exs",
      list_unused_filters: true
    ]
  end

  # `mix dialyzer` defaults to MIX_ENV=test, so a plain `mix dialyzer` (as
  # the AI Factory runs it, factory/prompts/5-validate.md) checks the same
  # code as CI.
  def cli, do: [preferred_envs: [dialyzer: :test]]

  def application do
    [
      # :wx is optional: started when the OTP build has it, so a release
      # without wx still boots (docs/adr/R-039.md, D6).
      extra_applications: [:logger, wx: :optional]
    ]
  end

  # The counter, screens and gallery examples' LiveViews are compiled for
  # tests only (docs/adr/R-011.md, docs/adr/R-019.md, docs/adr/R-037.md).
  # Those directories must hold only files that depend on Phoenix, this
  # library and each other.
  defp elixirc_paths(:test),
    do: [
      "lib",
      "test/support",
      "examples/counter/lib/counter_web/live",
      "examples/screens/lib/screens_web/live",
      "examples/gallery/lib/gallery_web/live"
    ]

  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      {:phoenix, "~> 1.7.21"},
      {:phoenix_view, "~> 2.0"},
      {:phoenix_live_view, "~> 1.0.18"},
      {:phoenix_live_reload, "~> 1.4", only: :test},
      # Native file events for hot reload (docs/adr/R-095.md, D2); without
      # it LiveViewNative.UI.HotReload polls.
      {:file_system, "~> 1.0", optional: true},
      {:phoenix_template, "~> 1.0.4"},
      {:phoenix_html, "~> 3.3 or ~> 4.0 or ~> 4.1"},
      {:decimal, "~> 3.2", only: :test},
      {:floki, ">= 0.30.0", only: :test},
      {:gettext, "~> 0.24", only: :test},
      {:plug, "~> 1.15"},
      {:jason, "~> 1.2"},
      {:plug_cowboy, "~> 2.5"},
      {:ex_doc, "~> 0.24", only: :dev, runtime: false},
      {:makeup_eex, ">= 0.1.1", only: :dev, runtime: false},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:sobelow, "~> 0.14", only: [:dev, :test], runtime: false},
      {:sourceror, "~> 1.5"},
      {:text_diff, "~> 0.1"},
      {:live_view_native_test_endpoint,
       github: "liveview-native/live_view_native_test_endpoint", branch: "main", only: :test}
    ]
  end

  defp docs do
    [
      extras: extras(),
      main: "readme",
      groups_for_extras: groups_for_extras(),
      source_url: @source_url,
      source_ref: @version
    ]
  end

  defp extras do
    ["README.md"] ++ Path.wildcard("guides/*/*.md")
  end

  defp groups_for_extras do
    [
      Introduction: ~r"guides/introduction/"
    ]
  end

  defp description, do: "LiveView Native"

  defp package do
    %{
      maintainers: ["Brian Cardarella"],
      licenses: ["MIT"],
      links: %{
        "GitHub" => @source_url,
        "Built by DockYard, Expert Elixir & Phoenix Consultants" =>
          "https://dockyard.com/phoenix-consulting"
      }
    }
  end
end
