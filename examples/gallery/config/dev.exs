import Config

# Development only. These secrets are public; never use them in production.
# `mix phx.server` starts the HTTP server; `iex -S mix` and `mix run` do not.
config :gallery, GalleryWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: String.to_integer(System.get_env("PORT", "4000"))],
  check_origin: false,
  debug_errors: true,
  secret_key_base: "dev-only-gallery-secret-key-base-0123456789abcdefghijklmnopqrstuvwxyz",
  live_view: [signing_salt: "dev-gallery-salt"]
