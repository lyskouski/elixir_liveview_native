import Config

# Needed so that `config/config.exs` can import it when `MIX_ENV=prod`
# (`MIX_ENV=prod mix ui.package web`, docs/adr/R-092.md). The secrets, host
# and port are read when the release boots, in `config/runtime.exs`.
config :logger, level: :info

# The release serves plain HTTP on PORT behind a proxy that terminates TLS
# (config/runtime.exs: the public URL is https on 443). force_ssl redirects
# a request the proxy marks as http to https and sends HSTS; localhost is
# exempt (Plug.SSL's default), so a release started locally still answers
# on http://localhost:PORT.
config :counter, CounterWeb.Endpoint, force_ssl: [rewrite_on: [:x_forwarded_proto], hsts: true]
