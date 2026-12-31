defmodule LiveViewNativeTest.HotReloadHelpers do
  @moduledoc false
  # Helpers for the R-095 hot reload tests (docs/adr/R-095.md).

  @doc """
  Returns the `:in_project` function for `LiveViewNative.UI.HotReload`: it
  runs a function inside the Mix project `app` at `dir`, built under
  `dir/_build`.

  Compiling inside another project prunes the code path to that project's
  own (empty) deps, which would hide this suite's modules from every later
  test, so the code path is put back afterwards. The project's own ebin is
  kept, so its application can be started and restarted.
  """
  @spec in_project(atom(), Path.t()) :: ((-> term()) -> term())
  def in_project(app, dir) do
    build = Path.join(dir, "_build")
    ebin = ebin(app, dir)

    fn fun ->
      paths = :code.get_path()

      try do
        Mix.Project.in_project(app, dir, [build_path: build], fn _module -> fun.() end)
      after
        :code.set_path(paths)
        if File.dir?(ebin), do: Code.prepend_path(ebin)
      end
    end
  end

  @doc "The ebin directory of `app` built by `in_project/2`."
  @spec ebin(atom(), Path.t()) :: Path.t()
  def ebin(app, dir), do: Path.join(dir, "_build/#{Mix.env()}/lib/#{app}/ebin")
end
