defmodule RippleTest do
  use ExUnit.Case, async: true

  @dot """
  digraph "xref graph" {
    "lib/router.ex"
    "lib/router.ex" -> "lib/auth.ex" [label="(compile)"]
    "lib/auth.ex" -> "lib/user.ex"
    "lib/auth.ex"
    "lib/page.ex" -> "lib/user.ex" [label="(export)"]
    "lib/user.ex" -> "lib/repo.ex"
    "lib/admin.ex" -> "lib/auth.ex" [label="(compile)"]
  }
  """

  setup do: {:ok, graph: Ripple.parse(@dot)}

  test "reads the graph", %{graph: graph} do
    assert graph.files == ~w(lib/admin.ex lib/auth.ex lib/page.ex lib/repo.ex lib/router.ex lib/user.ex)
    assert graph.compile == %{"lib/router.ex" => ["lib/auth.ex"], "lib/admin.ex" => ["lib/auth.ex"]}
    assert graph.all["lib/page.ex"] == ["lib/user.ex"]
  end

  test "a change goes through what is needed while compiling", %{graph: graph} do
    ripples = Ripple.ripples(graph)

    for file <- ~w(lib/auth.ex lib/user.ex lib/repo.ex),
        do: assert(Enum.sort(ripples[file]) == ~w(lib/admin.ex lib/router.ex))

    assert ripples["lib/router.ex"] == []
    assert_in_delta Ripple.average(graph, ripples), 2.0, 0.001
  end

  test "says why", %{graph: graph} do
    assert Ripple.path(graph, "lib/router.ex", "lib/repo.ex") == ~w(lib/auth.ex lib/user.ex lib/repo.ex)
    assert Ripple.path(graph, "lib/page.ex", "lib/repo.ex") == nil
  end

  test "the cheapest cut comes first", %{graph: graph} do
    assert [{"lib/auth.ex", "lib/user.ex", :any, 4} | rest] = Ripple.costs(graph)
    assert {"lib/router.ex", "lib/auth.ex", :compile, 3} in rest
  end

  test "circles end" do
    graph = Ripple.build([], [{"a", "b", "compile"}, {"b", "c", "runtime"}, {"c", "a", "runtime"}])
    assert Ripple.ripples(graph) == %{"a" => [], "b" => ["a"], "c" => ["a"]}
  end
end
