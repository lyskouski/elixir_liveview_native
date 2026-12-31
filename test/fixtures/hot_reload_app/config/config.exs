import Config

# The hot reload tests touch this file to check that a config change is
# not applied by a reload.
config :hot_reload_fixture, greeting: "hello"
