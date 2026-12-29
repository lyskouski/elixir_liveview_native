import Config

config :counter, CounterWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Phoenix.Endpoint.Cowboy2Adapter,
  render_errors: [formats: [html: CounterWeb.ErrorHTML], layout: false],
  pubsub_server: Counter.PubSub

config :phoenix, :json_library, Jason

import_config "#{config_env()}.exs"
