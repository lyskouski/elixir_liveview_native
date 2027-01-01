# Baseline: the Dialyzer warnings the code had when the Quality Gates
# pipeline started running Dialyzer (29 warnings, 2027-01-01). Each entry
# silences one warning type in one file, so a new warning of another type,
# or in another file, fails the gate. Fix a warning, then drop its entry:
# `mix dialyzer` lists entries that no longer match anything.
[
  # raise-only helpers (*_error!/N, bad_*!/N): no local return by design
  {"lib/live_view_native/component/declarative.ex", :no_return},
  {"lib/live_view_native/ui/app.ex", :no_return},
  {"lib/live_view_native/ui/widget_def.ex", :no_return},
  {"lib/live_view_native/component/declarative.ex", :pattern_match},
  {"lib/live_view_native/template/parser.ex", :pattern_match},
  {"lib/live_view_native/template/parser.ex", :pattern_match_cov},
  {"lib/live_view_native_test.ex", :guard_fail},
  {"lib/live_view_native/test/upload_client.ex", :call},
  {"lib/live_view_native/test/upload_client.ex", :unused_fun},
  {"lib/live_view_native/ui/command.ex", :pattern_match},
  {"lib/live_view_native/ui/screen_manager.ex", :pattern_match},
  {"lib/live_view_native/ui/window.ex", :pattern_match_cov},
  # test fixtures that implement behaviours with deliberately loose types
  {"test/support/live/ui_app_live.ex", :callback_type_mismatch},
  {"test/support/ui_composites.ex", :callback_type_mismatch},
  {"test/support/ui_screens.ex", :callback_type_mismatch}
]
