import Config

config :mime, :types, %{
  "text/gameboy" => ["gameboy"],
  "text/switch" => ["switch"]
}

config :live_view_native,
  plugins: [
    LiveViewNativeTest.GameBoy,
    LiveViewNativeTest.Switch
  ]

config :phoenix_template,
  format_encoders: [
    gameboy: Phoenix.HTML.Engine,
    switch: Phoenix.HTML.Engine
  ]

config :phoenix,
  template_engines: [
    neex: LiveViewNative.Template.Engine
  ]

config :live_view_native_test_endpoint,
  formats: [:html, :gameboy, :switch],
  otp_app: :live_view_native,
  routes: [
    %{path: "/inline", module: LiveViewNativeTest.InlineLive},
    %{path: "/template", module: LiveViewNativeTest.TemplateLive},
    %{path: "/components", module: LiveViewNativeTest.WithComponentLive},
    %{path: "/component_in_live", module: LiveViewNativeTest.ComponentInLive.Root},
    %{path: "/component_and_nested_in_live", module: LiveViewNativeTest.ComponentAndNestedInLive},
    %{path: "/cids_destroyed", module: LiveViewNativeTest.CidsDestroyedLive},
    %{path: "/multi-targets", module: LiveViewNativeTest.WithMultipleTargets},
    %{path: "/thermo", module: LiveViewNativeTest.ThermostatLive},
    %{path: "/assign_async", module: LiveViewNativeTest.AssignAsyncLive},
    %{path: "/interface", module: LiveViewNativeTest.NestedFunctionComponents},
    %{path: "/ui/counter", module: LiveViewNativeTest.UI.CounterAppLive},
    %{path: "/ui/lvn", module: LiveViewNativeTest.UI.LvnAppLive},
    %{path: "/ui/broken", module: LiveViewNativeTest.UI.BrokenAppLive},
    %{path: "/ui/hotkeys", module: LiveViewNativeTest.UI.HotkeyAppLive},
    %{path: "/ui/redirect", module: LiveViewNativeTest.UI.RedirectAppLive},
    %{path: "/ui/screens", module: LiveViewNativeTest.UI.ScreenHostLive},
    %{path: "/ui/screens/retain", module: LiveViewNativeTest.UI.RetainHostLive},
    %{path: "/ui/screens/transition", module: LiveViewNativeTest.UI.TransitionHostLive},
    %{path: "/ui/routed", module: LiveViewNativeTest.UI.RoutedHostLive},
    %{path: "/ui/routed/:screen", module: LiveViewNativeTest.UI.RoutedHostLive},
    %{path: "/ui/routed-lazy", module: LiveViewNativeTest.UI.RoutedLazyHostLive},
    %{path: "/ui/routed-lazy/:screen", module: LiveViewNativeTest.UI.RoutedLazyHostLive},
    %{path: "/ui/nested", module: LiveViewNativeTest.UI.NestedHostLive},
    %{path: "/ui/nested-routed", module: LiveViewNativeTest.UI.NestedRoutedHostLive},
    %{path: "/ui/nested-routed/:screen", module: LiveViewNativeTest.UI.NestedRoutedHostLive},
    %{path: "/ui/list-stream", module: LiveViewNativeTest.UI.StreamListLive},
    %{path: "/ui/list-stream/no-item", module: LiveViewNativeTest.UI.StreamNoListItemLive},
    %{path: "/ui/list-stream/missing", module: LiveViewNativeTest.UI.StreamMissingLive},
    %{path: "/ui/list-stream/bad-item", module: LiveViewNativeTest.UI.StreamBadItemLive},
    %{path: "/ui/list-stream/screen", module: LiveViewNativeTest.UI.StreamScreenHostLive},
    %{path: "/ui/adaptive", module: LiveViewNativeTest.UI.AdaptiveAppLive},
    %{path: "/ui/shell", module: LiveViewNativeTest.UI.ShellHostLive},
    %{path: "/ui/overlays", module: LiveViewNativeTest.UI.OverlayAppLive},
    %{path: "/ui/overlays/screen", module: LiveViewNativeTest.UI.OverlayHostLive},
    %{path: "/examples/counter", module: CounterWeb.CounterLive},
    %{path: "/screens", module: ScreensWeb.ScreensLive},
    %{path: "/screens/:screen", module: ScreensWeb.ScreensLive},
    %{path: "/gallery", module: GalleryWeb.GalleryLive},
    %{path: "/gallery/:screen", module: GalleryWeb.GalleryLive},
    # R-095: the hot reload fixture (test/fixtures/hot_reload_app), which
    # the hot reload tests compile at run time.
    %{path: "/hot_reload", module: HotReloadFixture.HostLive},
    %{path: "/hot_reload/plain", module: HotReloadFixture.PlainLive}
  ]

config :phoenix, :plug_init_mode, :runtime
