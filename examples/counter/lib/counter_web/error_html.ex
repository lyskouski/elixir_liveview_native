defmodule CounterWeb.ErrorHTML do
  @moduledoc "Renders error pages as plain text, for example `Not Found`."

  @doc "Returns the status message for an error template such as `\"404.html\"`."
  @spec render(String.t(), map()) :: String.t()
  def render(template, _assigns) do
    Phoenix.Controller.status_message_from_template(template)
  end
end
