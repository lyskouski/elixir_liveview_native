defmodule LiveViewNative.UI.IconsTest do
  # The bundled icon set (docs/adr/R-024.md, D4).
  use ExUnit.Case, async: true
  doctest LiveViewNative.UI.Icons

  alias LiveViewNative.UI.Icons

  @required ~w(add arrow_back arrow_forward check close delete edit menu search settings home
               person info warning error favorite share refresh more_vert expand_more)

  test "names/0 is sorted, has at least 40 names and every required one" do
    names = Icons.names()

    assert names == Enum.sort(names)
    assert length(names) >= 40
    assert @required -- names == []
    assert Enum.all?(names, &Regex.match?(~r/^[a-z][a-z0-9_]*$/, &1))
  end

  test "svg/1 returns safe, non-empty inner markup for every name" do
    for name <- Icons.names() do
      markup = Icons.svg(name)

      assert is_binary(markup) and markup != "", name
      refute markup =~ "<svg", name
      refute markup =~ ~r/<script|<title|<foreignObject|href|\son[a-z]+\s*=/i, name
      refute markup =~ "\n", name
    end
  end

  test "svg/1 raises for an unknown name" do
    assert_raise ArgumentError, ~r/unknown icon "no_such_icon"/, fn ->
      Icons.svg("no_such_icon")
    end
  end

  test "priv/icons holds the ISC license" do
    license = Path.expand("../../../priv/icons/LICENSE", __DIR__)
    assert File.exists?(license)
    assert File.read!(license) =~ "ISC License"
  end
end
