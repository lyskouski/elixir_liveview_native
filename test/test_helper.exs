{:ok, _} = LiveViewNativeTest.Endpoint.start_link()

# For mix tests
Mix.shell(Mix.Shell.Process)

# The :release tests build and start a real release of examples/counter
# (docs/adr/R-095.md). Run them with `mix test --only release`.
ExUnit.start(exclude: [:release])
