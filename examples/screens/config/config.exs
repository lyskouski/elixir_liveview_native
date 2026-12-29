import Config

config :screens, ScreensWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Phoenix.Endpoint.Cowboy2Adapter,
  render_errors: [formats: [html: ScreensWeb.ErrorHTML], layout: false],
  pubsub_server: Screens.PubSub

config :phoenix, :json_library, Jason

import_config "#{config_env()}.exs"
