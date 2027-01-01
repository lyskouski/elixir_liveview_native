defmodule LiveViewNative.UI.Desktop.WebViewCSP do
  @moduledoc """
  Lets the desktop window's own scripts run under the app's
  Content-Security-Policy.

  The wx window backend (`LiveViewNative.UI.Window.WxBackend`) asks the page
  whether it has keyboard focus with `:wxWebView.runScript/2`. wxWebView
  runs every such script through `eval()`, which a policy without
  `'unsafe-eval'` blocks, so the check would never see the focus.

  `LiveViewNative.UI.Desktop.Guard` registers `allow_eval/1` as a
  `before_send` callback on the requests it passes to the endpoint, and only
  on those: requests from the app's own window on the loopback listener. The
  app keeps one strict policy in its router, and the Web, a release and any
  other browser get it unchanged.

  `allow_eval/1` adds `'unsafe-eval'` to `script-src`. When the policy has no
  `script-src`, scripts fall back to `default-src`, so it adds a
  `script-src` with the `default-src` sources and `'unsafe-eval'`. A policy
  with neither, or no policy, is left as it is: it does not restrict
  `eval()`.

  ## Examples

      iex> LiveViewNative.UI.Desktop.WebViewCSP.allow_eval_in_policy(
      ...>   "default-src 'self'; script-src 'self'"
      ...> )
      "default-src 'self'; script-src 'self' 'unsafe-eval'"

      iex> LiveViewNative.UI.Desktop.WebViewCSP.allow_eval_in_policy("default-src 'self'")
      "default-src 'self'; script-src 'self' 'unsafe-eval'"

      iex> LiveViewNative.UI.Desktop.WebViewCSP.allow_eval_in_policy("img-src 'self'")
      "img-src 'self'"
  """

  @header "content-security-policy"
  @eval "'unsafe-eval'"

  @doc "Adds `'unsafe-eval'` to the response's Content-Security-Policy, if any."
  @spec allow_eval(Plug.Conn.t()) :: Plug.Conn.t()
  def allow_eval(%Plug.Conn{resp_headers: headers} = conn) do
    %{
      conn
      | resp_headers:
          Enum.map(headers, fn
            {@header, policy} -> {@header, allow_eval_in_policy(policy)}
            header -> header
          end)
    }
  end

  @doc "Adds `'unsafe-eval'` to the script sources of one policy string."
  @spec allow_eval_in_policy(String.t()) :: String.t()
  def allow_eval_in_policy(policy) do
    directives =
      policy
      |> String.split(";")
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))

    cond do
      Enum.any?(directives, &directive?(&1, "script-src")) ->
        Enum.map_join(directives, "; ", &add_eval(&1, "script-src"))

      default = Enum.find(directives, &directive?(&1, "default-src")) ->
        sources = default |> String.split(~r/\s+/, parts: 2) |> Enum.at(1, "")
        Enum.join(directives ++ [add_eval("script-src " <> sources, "script-src")], "; ")

      true ->
        policy
    end
  end

  defp directive?(directive, name) do
    directive |> String.split(~r/\s+/, parts: 2) |> hd() |> String.downcase() == name
  end

  defp add_eval(directive, name) do
    sources = String.split(directive, ~r/\s+/, trim: true)

    if directive?(directive, name) and @eval not in sources do
      Enum.join(sources ++ [@eval], " ")
    else
      directive
    end
  end
end
