defmodule LiveViewNative.UI.App.RenderError do
  @moduledoc """
  Raised by the `render/1` that `use LiveViewNative.UI.App` injects when
  `widget_tree/1` returns an invalid widget tree.

  Fields:

    * `:module` - the LiveView module whose `widget_tree/1` returned the tree.
    * `:errors` - the error list exactly as returned by
      `LiveViewNative.UI.Template.to_widget/2`,
      `LiveViewNative.UI.WidgetDef.validate_tree/2` or
      `LiveViewNative.UI.HTMLRenderer.render/2`. Match on `path` and
      `reason` in code.
    * `:message` - for people. It lists the `message` of every error.

  An invalid tree is a programming error, so the LiveView process crashes
  and LiveView recovers in its usual way. See `docs/adr/R-008.md`.
  """

  alias LiveViewNative.UI.{HTMLRenderer, Template, Widget, WidgetDef}

  defexception [:module, :errors, :message]

  @typedoc "One error from the tree conversion, validation or rendering."
  @type error ::
          Template.error() | Widget.error() | WidgetDef.error() | HTMLRenderer.render_error()

  @type t :: %__MODULE__{module: module(), errors: [error(), ...], message: String.t()}

  @doc """
  Builds the exception from `module:` and `errors:`.

  The message names `module.widget_tree/1`, the number of errors and every
  error's `message`, one per line.
  """
  @impl Exception
  @spec exception(keyword()) :: t()
  def exception(opts) do
    module = Keyword.fetch!(opts, :module)
    errors = Keyword.fetch!(opts, :errors)
    count = length(errors)
    noun = if count == 1, do: "error", else: "errors"

    lines = Enum.map(errors, &"  * #{error_message(&1)}")

    message =
      Enum.join(
        [
          "#{inspect(module)}.widget_tree/1 returned an invalid widget tree (#{count} #{noun}):"
          | lines
        ],
        "\n"
      )

    %__MODULE__{module: module, errors: errors, message: message}
  end

  defp error_message(%{message: message}) when is_binary(message), do: message
  defp error_message(error), do: inspect(error)
end
