defmodule GalleryWeb.Screens.Form do
  @moduledoc """
  The `Form` screen: a sign-up form with one email field. The changeset is
  a plain map with `:valid?`, `:errors` and `:action`, so no Ecto is
  needed. While the email has no `@`, the form is invalid and a submit is
  blocked; once it is valid, the submit is accepted.
  """
  use GalleryWeb.WidgetScreen, name: :form, title: "Form"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with an empty email and no account."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, email: "", created: nil)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the `Form` with the email `TextField` and the result."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new(
        "Form",
        [
          id: "signup",
          label: "Sign up",
          submit_label: "Create account",
          changeset: changeset(assigns.email),
          events: [on_submit: "submit"]
        ],
        [
          Widget.new("TextField",
            id: "email",
            field: "email",
            label: "Email",
            value: assigns.email,
            events: [on_change: "email"]
          )
        ]
      ),
      Widget.new("Text", [id: "signup-result"], [result(assigns.created)])
    ]
  end

  @doc """
  The changeset of `email`: valid when it contains `@`.

      iex> GalleryWeb.Screens.Form.changeset("ada@example.com").valid?
      true
      iex> GalleryWeb.Screens.Form.changeset("ada").errors
      [email: {"must contain @", []}]

  """
  @spec changeset(String.t()) :: %{valid?: boolean(), errors: keyword(), action: nil}
  def changeset(email) do
    if String.contains?(email, "@"),
      do: %{valid?: true, errors: [], action: nil},
      else: %{valid?: false, errors: [email: {"must contain @", []}], action: nil}
  end

  defp result(nil), do: "No account yet"
  defp result(email), do: "Account created for #{email}"

  @impl GalleryWeb.WidgetScreen
  @doc "`\"email\"` keeps the typed text; `\"submit\"` (only delivered when valid) creates the account."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("email", %Event{value: value}, screen),
    do: {:noreply, assign(screen, email: value)}

  def demo_event("submit", _event, screen),
    do: {:noreply, assign(screen, created: screen.assigns.email)}
end
