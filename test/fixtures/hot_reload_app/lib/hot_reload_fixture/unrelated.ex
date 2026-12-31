defmodule HotReloadFixture.Unrelated do
  # Used by no screen. Its md5 must not change when a screen is reloaded.
  @moduledoc false

  @spec answer() :: integer()
  def answer, do: 42
end
