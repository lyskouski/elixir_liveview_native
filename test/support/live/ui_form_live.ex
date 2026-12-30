defmodule LiveViewNativeTest.UI.FormAppLive do
  @moduledoc false
  # Not routed; mounted with `live_isolated/3` (R-028). A sign-up Form with
  # an email and a password TextField, a terms Checkbox and a size Radio
  # group. Every on_change stores the value and rebuilds a changeset-shaped
  # plain map (no Ecto), with `action: :validate` once the user has changed
  # something. The keymap action `:submit_signup` gives the Form its
  # hotkey. Every delivered `%Event{}` is reported to an observer. The
  # handle_info clauses replace the changeset, set values and change the
  # keymap the way an app would. See docs/adr/R-028.md.
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Sign up"

  alias LiveViewNative.UI.{Action, Event, Widget}
  alias LiveViewNative.UI.Action.Keymap

  @doc false
  # `{id, label, value}` of each radio of the "size" group, in tree order.
  def radios, do: [{"size-s", "Small", "s"}, {"size-m", "Medium", "m"}, {"size-l", "Large", "l"}]

  @doc false
  def default_keymap do
    {:ok, keymap} =
      Keymap.new([
        Action.new!(id: :submit_signup, label: "Sign up", hotkeys: %{web: "Ctrl+Enter"})
      ])

    keymap
  end

  @doc false
  # The changeset for the given data, the way an app's changeset function
  # validates it. `touched?` decides the `:action`, as Phoenix does.
  def changeset(data, touched?) do
    errors =
      Enum.reject(
        [
          email_error(data.email),
          password_error(data.password),
          if(data.terms, do: nil, else: {:terms, {"must be accepted", [validation: :acceptance]}}),
          if(data.size, do: nil, else: {:size, {"can't be blank", [validation: :required]}})
        ],
        &is_nil/1
      )

    %{valid?: errors == [], errors: errors, action: if(touched?, do: :validate)}
  end

  defp email_error(""), do: {:email, {"can't be blank", [validation: :required]}}

  defp email_error(email) do
    if String.contains?(email, "@"),
      do: nil,
      else: {:email, {"must have the @ sign", [validation: :format]}}
  end

  defp password_error(""), do: {:password, {"can't be blank", [validation: :required]}}

  defp password_error(password) do
    if String.length(password) < 8,
      do:
        {:password,
         {"should be at least %{count} character(s)", [count: 8, validation: :length, kind: :min]}},
      else: nil
  end

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    data = %{email: "", password: "", terms: false, size: nil}

    {:ok,
     assign(socket,
       keymap: default_keymap(),
       data: data,
       changeset: changeset(data, false),
       observer: nil
     )}
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap

  @impl LiveViewNative.UI.App
  def widget_tree(assigns) do
    radios =
      for {id, label, value} <- radios() do
        Widget.new("Radio",
          id: id,
          label: label,
          group: "size",
          value: value,
          checked: assigns.data.size == value,
          events: [on_change: "size"]
        )
      end

    Widget.new(
      "Form",
      [
        id: "signup",
        label: "Sign up",
        submit_label: "Sign up",
        changeset: assigns.changeset,
        action: "submit_signup",
        events: [on_submit: "signup"]
      ],
      [
        Widget.new(
          "Column",
          [],
          [
            Widget.new("TextField",
              id: "email",
              label: "Email",
              value: assigns.data.email,
              events: [on_change: "email"]
            ),
            Widget.new("TextField",
              id: "password",
              label: "Password",
              value: assigns.data.password,
              obscure: true,
              events: [on_change: "password"]
            ),
            Widget.new("Checkbox",
              id: "terms",
              label: "I accept the terms",
              checked: assigns.data.terms,
              events: [on_change: "terms"]
            ),
            Widget.new("Text", [id: "size-label"], ["Size"])
          ] ++ radios
        )
      ]
    )
  end

  @impl Phoenix.LiveView
  def handle_event(handler, %Event{} = event, socket) do
    if pid = socket.assigns.observer, do: send(pid, {:lvn_event, handler, event})
    {:noreply, store(socket, handler, event.value)}
  end

  defp store(socket, "email", value), do: put_data(socket, :email, value)
  defp store(socket, "password", value), do: put_data(socket, :password, value)
  defp store(socket, "terms", value), do: put_data(socket, :terms, value)
  defp store(socket, "size", value), do: put_data(socket, :size, value)
  defp store(socket, _handler, _value), do: socket

  defp put_data(socket, key, value) do
    data = Map.put(socket.assigns.data, key, value)
    assign(socket, data: data, changeset: changeset(data, true))
  end

  @impl Phoenix.LiveView
  def handle_info({:observe, pid}, socket), do: {:noreply, assign(socket, :observer, pid)}

  def handle_info({:set_changeset, changeset}, socket),
    do: {:noreply, assign(socket, :changeset, changeset)}

  # Sets data without touching the form, so the changeset keeps the
  # `:action` it had.
  def handle_info({:set_data, data}, socket) do
    data = Map.merge(socket.assigns.data, data)
    touched? = socket.assigns.changeset[:action] != nil
    {:noreply, assign(socket, data: data, changeset: changeset(data, touched?))}
  end

  def handle_info({:set_enabled, id, enabled}, socket) do
    {:ok, keymap} = Keymap.set_enabled(socket.assigns.keymap, id, enabled)
    {:noreply, assign(socket, :keymap, keymap)}
  end

  def handle_info({:remap, hotkey}, socket) do
    {:ok, keymap} = Keymap.remap(socket.assigns.keymap, :submit_signup, :web, hotkey)
    {:noreply, assign(socket, :keymap, keymap)}
  end
end
