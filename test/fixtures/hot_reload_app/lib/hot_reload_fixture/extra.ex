defmodule HotReloadFixture.Extra do
  # A screen of the host that no test visits. The "removed module" test
  # deletes this file and drops it from the host's :screens.
  @moduledoc false
  use LiveViewNative.UI.Screen, name: :extra, title: "Extra"

  @impl true
  def render(_assigns) do
    LiveViewNative.UI.Widget.new("Text", [id: "extra-title"], ["Extra"])
  end
end
