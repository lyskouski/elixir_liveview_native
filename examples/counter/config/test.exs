import Config

config :counter, CounterWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  server: false,
  secret_key_base: "test-only-counter-secret-key-base-0123456789abcdefghijklmnopqrstuvwxyz",
  live_view: [signing_salt: "test-counter-salt"]

config :logger, level: :warning
