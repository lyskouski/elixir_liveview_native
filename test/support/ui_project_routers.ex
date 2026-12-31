defmodule LiveViewNativeTest.UIProject.CounterRouter do
  # The routes of examples/counter's CounterWeb.Router (R-092). The real
  # router is not compiled into the library's test build.
  @moduledoc false
  use Phoenix.Router
  import Phoenix.LiveView.Router

  live "/", CounterWeb.CounterLive
end

defmodule LiveViewNativeTest.UIProject.ScreensRouter do
  # The routes of examples/screens's ScreensWeb.Router (R-092).
  @moduledoc false
  use Phoenix.Router
  import Phoenix.LiveView.Router

  live "/screens", ScreensWeb.ScreensLive
  live "/screens/:screen", ScreensWeb.ScreensLive
end
