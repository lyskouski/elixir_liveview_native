import Config

# Needed so that `config/config.exs` can import it when `MIX_ENV=prod`
# (`MIX_ENV=prod mix ui.package web`, docs/adr/R-092.md). The secrets, host
# and port are read when the release boots, in `config/runtime.exs`.
config :logger, level: :info
