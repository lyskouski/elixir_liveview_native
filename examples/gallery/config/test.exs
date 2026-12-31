import Config

config :gallery, GalleryWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4004],
  server: false,
  secret_key_base: "test-only-gallery-secret-key-base-0123456789abcdefghijklmnopqrstuvwxyz",
  live_view: [signing_salt: "test-gallery-salt"]

config :logger, level: :warning
