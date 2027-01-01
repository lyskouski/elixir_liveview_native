defmodule LiveViewNative.UI.Desktop.WebViewCSPTest do
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.Desktop.WebViewCSP

  doctest WebViewCSP

  describe "allow_eval_in_policy/1" do
    test "adds 'unsafe-eval' to script-src and keeps the other directives" do
      assert WebViewCSP.allow_eval_in_policy(
               "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'"
             ) ==
               "default-src 'self'; script-src 'self' 'unsafe-eval'; style-src 'self' 'unsafe-inline'"
    end

    test "does not add 'unsafe-eval' twice" do
      policy = "script-src 'self' 'unsafe-eval'"
      assert WebViewCSP.allow_eval_in_policy(policy) == policy
    end

    test "matches directive names case-insensitively and ignores empty directives" do
      assert WebViewCSP.allow_eval_in_policy("Script-Src 'self';; ") ==
               "Script-Src 'self' 'unsafe-eval'"
    end

    test "does not take script-src-elem for script-src" do
      assert WebViewCSP.allow_eval_in_policy("default-src 'none'; script-src-elem 'self'") ==
               "default-src 'none'; script-src-elem 'self'; script-src 'none' 'unsafe-eval'"
    end
  end

  describe "allow_eval/1" do
    test "rewrites every Content-Security-Policy header and keeps the others" do
      conn =
        Plug.Test.conn(:get, "/")
        |> Plug.Conn.put_resp_header("x-frame-options", "SAMEORIGIN")
        |> Plug.Conn.put_resp_header("content-security-policy", "default-src 'self'")
        |> WebViewCSP.allow_eval()

      assert Plug.Conn.get_resp_header(conn, "content-security-policy") == [
               "default-src 'self'; script-src 'self' 'unsafe-eval'"
             ]

      assert Plug.Conn.get_resp_header(conn, "x-frame-options") == ["SAMEORIGIN"]
    end

    test "leaves a response without a policy unchanged" do
      conn = Plug.Test.conn(:get, "/")
      assert WebViewCSP.allow_eval(conn) == conn
    end
  end
end
