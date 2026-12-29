import Config

config :screens, ScreensWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4003],
  server: false,
  secret_key_base: "test-only-screens-secret-key-base-0123456789abcdefghijklmnopqrstuvwxyz",
  live_view: [signing_salt: "test-screens-salt"]

config :logger, level: :warning
