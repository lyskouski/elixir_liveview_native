{:ok, _} = LiveViewNativeTest.Endpoint.start_link()

# For mix tests
Mix.shell(Mix.Shell.Process)

# The :wx tests open a real desktop window (docs/adr/R-039.md, D9). They need
# an OTP build with :wx and :wxWebView and, on Linux, a display. Run them on
# purpose with `mix test --only wx`, for example under `xvfb-run`.
wx_skip_reason =
  cond do
    :os.type() == {:unix, :linux} and
        Enum.all?(["DISPLAY", "WAYLAND_DISPLAY"], &(System.get_env(&1) in [nil, ""])) ->
      "no display (DISPLAY and WAYLAND_DISPLAY are unset)"

    not LiveViewNative.UI.Window.available?() ->
      ":wx or :wxWebView is not available in this OTP build"

    true ->
      nil
  end

wx_exclude =
  if wx_skip_reason do
    IO.puts("Excluding :wx tests: #{wx_skip_reason}. Run them with mix test --only wx.")
    [:wx]
  else
    []
  end

# The :release tests build and start a real release of examples/counter
# (docs/adr/R-095.md). Run them with `mix test --only release`.
ExUnit.start(exclude: [:release | wx_exclude])
