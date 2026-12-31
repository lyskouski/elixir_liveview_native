import Config

config :gallery, GalleryWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Phoenix.Endpoint.Cowboy2Adapter,
  render_errors: [formats: [html: GalleryWeb.ErrorHTML], layout: false],
  pubsub_server: Gallery.PubSub

config :phoenix, :json_library, Jason

import_config "#{config_env()}.exs"
