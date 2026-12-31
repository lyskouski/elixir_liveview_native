# The :ui_task tests run `mix ui.run web` and `mix ui.package web` for real
# (docs/adr/R-092.md D8). Run them with `mix test --only ui_task`.
ExUnit.start(exclude: [:ui_task])
