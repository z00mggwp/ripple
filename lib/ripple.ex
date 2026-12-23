defmodule Ripple do
  @moduledoc """
  Works out which files Elixir compiles again when one file changes.

  A file is compiled again if it needs another file while compiling, and that file, or anything
  that one can reach in any way, has changed.
  """

  defstruct files: [], compile: %{}, all: %{}

  @doc "Reads the graph that `mix xref graph --format dot` writes."
  def parse(dot) do
    edges =
      for [_, from, to, label] <- Regex.scan(~r/^\s*"([^"]+)" -> "([^"]+)"(?: \[label="\(([^)]*)\)"\])?/m, pad(dot)) do
        {from, to, label}
      end

    nodes = for [_, node] <- Regex.scan(~r/^\s*"([^"]+)"\s*$/m, dot), do: node
    build(nodes, edges)
  end

  # Regex.scan leaves out groups at the end that did not match
  defp pad(dot), do: Regex.replace(~r/^(\s*"[^"]+" -> "[^"]+")\s*$/m, dot, "\\1 [label=\"(runtime)\"]")

  def build(nodes, edges) do
    files = Enum.uniq(nodes ++ Enum.flat_map(edges, fn {from, to, _} -> [from, to] end)) |> Enum.sort()
    group = fn edges -> Enum.group_by(edges, &elem(&1, 0), &elem(&1, 1)) end

    %__MODULE__{
      files: files,
      all: group.(edges),
      compile: edges |> Enum.filter(&(elem(&1, 2) =~ "compile")) |> group.()
    }
  end

  @doc "Every file and what it can reach, itself included."
  def reach(graph) do
    # Only files that somebody needs while compiling matter
    for file <- graph.compile |> Map.values() |> List.flatten() |> Enum.uniq(), into: %{} do
      {file, walk([file], graph.all, MapSet.new([file]))}
    end
  end

  defp walk([], _all, seen), do: seen

  defp walk([file | rest], all, seen) do
    new = Enum.reject(Map.get(all, file, []), &MapSet.member?(seen, &1))
    walk(new ++ rest, all, Enum.into(new, seen))
  end

  @doc "For every file, the files that are compiled again when it changes. The file itself is not in the list."
  def ripples(graph, reach \\ nil) do
    reach = reach || reach(graph)
    empty = Map.new(graph.files, &{&1, []})

    for {file, needs} <- graph.compile, changed <- touched(needs, reach), changed != file, reduce: empty do
      found -> Map.update(found, changed, [file], &[file | &1])
    end
  end

  # Changes to these compile a file again that needs `needs` while compiling
  defp touched(needs, reach), do: needs |> Enum.map(&reach[&1]) |> Enum.reduce(MapSet.new(), &MapSet.union/2)

  @doc "How many files are compiled again for one change, on average, with the file itself."
  def average(graph, ripples) do
    count = length(graph.files)
    if count == 0, do: 0.0, else: (Enum.reduce(ripples, 0, fn {_, list}, sum -> sum + length(list) end) + count) / count
  end

  @doc """
  The references that cost the most: `{from, to, kind, saved}`, where `saved` is how many files fewer
  are compiled, added up over a change of every file.

  Two things can be done. Either a file stops needing another one while compiling (`:compile`),
  or a file that others need while compiling stops knowing one more file (`:any`).
  """
  def costs(graph, reach \\ nil) do
    reach = reach || reach(graph)
    total = total(graph.compile, reach)

    compile =
      for {file, needs} <- graph.compile, needs = Enum.uniq(needs), need <- needs do
        now = MapSet.delete(touched(needs, reach), file)
        then = MapSet.delete(touched(List.delete(needs, need), reach), file)
        {file, need, :compile, MapSet.size(now) - MapSet.size(then)}
      end

    # The heaviest files that are needed while compiling, and what they pull in
    heavy =
      graph.compile
      |> Enum.flat_map(fn {_, needs} -> Enum.uniq(needs) end)
      |> Enum.frequencies()
      |> Enum.map(fn {file, users} -> {file, users * MapSet.size(reach[file])} end)
      |> Enum.sort_by(&elem(&1, 1), :desc)
      |> Enum.take(12)

    any =
      for {file, _} <- heavy, next <- Enum.uniq(Map.get(graph.all, file, [])) do
        cut = fn edges -> Map.update(edges, file, [], &Enum.reject(&1, fn one -> one == next end)) end
        less = %{graph | all: cut.(graph.all), compile: cut.(graph.compile)}
        {file, next, :any, total - total(less.compile, reach(less))}
      end

    (compile ++ any)
    |> Enum.filter(&(elem(&1, 3) > 0))
    # The same reference can be in both lists
    |> Enum.sort_by(fn {from, to, kind, saved} -> {-saved, from, to, kind} end)
    |> Enum.uniq_by(fn {from, to, _, _} -> {from, to} end)
  end

  defp total(compile, reach) do
    Enum.reduce(compile, 0, fn {file, needs}, sum -> sum + MapSet.size(MapSet.delete(touched(needs, reach), file)) end)
  end

  @doc "Why `file` is compiled again when `changed` changes: the way from one to the other."
  def path(graph, file, changed) do
    starts = graph.compile |> Map.get(file, []) |> Enum.uniq() |> Enum.map(&[&1])
    search(starts, changed, graph.all, MapSet.new(Enum.concat(starts)))
  end

  defp search([], _changed, _all, _seen), do: nil

  defp search(paths, changed, all, seen) do
    case Enum.find(paths, &(hd(&1) == changed)) do
      nil ->
        {next, seen} =
          Enum.flat_map_reduce(paths, seen, fn [last | _] = path, seen ->
            new = all |> Map.get(last, []) |> Enum.uniq() |> Enum.reject(&MapSet.member?(seen, &1))
            {Enum.map(new, &[&1 | path]), Enum.into(new, seen)}
          end)

        search(next, changed, all, seen)

      path ->
        Enum.reverse(path)
    end
  end
end
