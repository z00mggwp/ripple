defmodule Mix.Tasks.Ripple do
  @shortdoc "Shows why a small change compiles many files again"
  @moduledoc """
  Shows how many files Elixir compiles again when one file changes, and which references cause it.

      mix ripple                        the whole project
      mix ripple lib/shop/user.ex       what a change of this file compiles again, and why
      mix ripple --fail-above 50        ends with 1 if a change of one file compiles more than 50 again
  """
  use Mix.Task

  import Mix.Compilers.Elixir, only: [read_manifest: 1, source: 1]

  @impl true
  def run(args) do
    {options, files} = OptionParser.parse!(args, strict: [fail_above: :integer, all: :boolean, numbers: :boolean])

    if Mix.Project.umbrella?(),
      do: Mix.raise("This is an umbrella project. Run mix ripple in one of the folders in apps/")

    # Mix takes archives off the path while it compiles
    Code.ensure_loaded!(Ripple)
    Mix.Task.run("compile")
    graph = graph()
    if graph.files == [], do: Mix.raise("There are no Elixir files in this project")

    cond do
      # For scripts: every file with its number
      options[:numbers] ->
        for {file, list} <- Enum.sort(Ripple.ripples(graph)), do: IO.puts("#{length(list) + 1} #{file}")

      files == [] ->
        project(graph, options)

      true ->
        Enum.each(files, &one(graph, Path.relative_to_cwd(&1), options))
    end
  end

  # What Elixir itself remembers about the last compile. mix xref reads it the same way, but
  # its output does not say whether a file that is known for a struct is called as well
  defp graph do
    sources =
      for manifest <- Mix.Tasks.Compile.Elixir.manifests(), source <- manifest |> read_manifest() |> elem(1) do
        case source do
          {file, source(modules: modules, compile_references: compile, runtime_references: runtime)} ->
            {file, modules, compile, runtime}

          # Elixir 1.15 has the file in the record
          source(modules: modules, compile_references: compile, runtime_references: runtime) ->
            {elem(source, 1), modules, compile, runtime}
        end
      end

    files = for {file, modules, _, _} <- sources, module <- modules, into: %{}, do: {module, file}
    for {file, modules, _, _} <- sources, do: Process.put({:modules, file}, modules)

    edges =
      for {file, _, compile, runtime} <- sources,
          {kind, modules} <- [compile: compile, runtime: runtime],
          module <- modules,
          other = files[module],
          other != nil and other != file,
          uniq: true,
          do: {file, other, kind}

    Ripple.build(for({file, _, _, _} <- sources, do: file), edges)
  end

  defp project(graph, options) do
    reach = Ripple.reach(graph)
    ripples = Ripple.ripples(graph, reach)
    average = Ripple.average(graph, ripples)
    count = length(graph.files)
    say([:bright, "A change of one file compiles #{number(average)} of #{count} files, on average", :reset])

    top = ripples |> Enum.map(fn {file, list} -> {length(list) + 1, file} end) |> Enum.sort(:desc)
    worst = Enum.take_while(top, fn {n, _} -> n > 1 end)

    if worst == [] do
      say("No file pulls others along. There is nothing to do")
    else
      say(["\n", :bright, "Files that compile the most when they change", :reset])
      for {n, file} <- Enum.take(worst, 8), do: say("  #{pad(n)}  #{file}")
      same = Enum.count(worst, fn {n, _} -> n == elem(hd(worst), 0) end)
      if same > 8, do: say("  #{same} files compile #{elem(hd(worst), 0)} each")

      say(["\n", :bright, "References that cost the most", :reset])

      for {from, to, kind, saved} <- graph |> Ripple.costs(reach) |> Enum.take(5), saved / count >= 0.1 do
        say("  #{from}#{line(from, to, kind)}")
        say("    #{sentence(from, to, kind, graph)}")
        say("    Without this: #{number(average - saved / count)} files on average instead of #{number(average)}")
      end

      say("\nmix ripple FILE shows what a change of one file compiles, and why")
    end

    limit = options[:fail_above]

    if limit && worst != [] && elem(hd(worst), 0) > limit do
      Mix.raise("#{elem(hd(worst), 1)} compiles #{elem(hd(worst), 0)} files, more than #{limit}")
    end
  end

  defp sentence(_from, to, :compile, _graph), do: "needs #{to} while compiling"

  defp sentence(from, to, :any, graph) do
    users = Enum.count(graph.compile, fn {_, needs} -> from in needs end)
    "is needed by #{users} #{if users == 1, do: "file", else: "files"} while compiling, and it knows #{to}"
  end

  defp one(graph, file, options) do
    if file not in graph.files,
      do: Mix.raise("#{file} is not a file of this project that others use or that uses others")

    again = graph |> Ripple.ripples() |> Map.fetch!(file) |> Enum.sort()

    if again == [] do
      say("A change of #{file} compiles only this file")
    else
      say([
        :bright,
        "A change of #{file} compiles #{length(again)} more #{if length(again) == 1, do: "file", else: "files"}",
        :reset
      ])

      # Many files have the same reason. The first step on the way is what they have in common
      groups = again |> Enum.map(&{&1, Ripple.path(graph, &1, file)}) |> Enum.group_by(&elem(&1, 1), &elem(&1, 0))

      for {path, files} <- Enum.sort_by(groups, fn {path, files} -> {-length(files), path} end) do
        say([
          "\n",
          if(path == [file], do: "  They need it while compiling", else: "  They need #{hd(path)} while compiling")
        ])

        for next <- tl(path), do: say("    which knows #{next}")
        shown = if options[:all], do: files, else: Enum.take(files, 6)
        for one <- shown, do: say("      #{one}#{line(one, hd(path), :compile)}")
        if length(files) > length(shown), do: say("      and #{length(files) - length(shown)} more, --all shows them")
      end
    end
  end

  # The line with the reference, from xref. It names modules, not files
  defp line(from, to, kind) do
    modules = for module <- Process.get({:modules, to}, []), do: inspect(module)

    with [_ | _] = lines <- trace(from) do
      label = if kind == :compile, do: "(compile)", else: ""

      Enum.find_value(lines, "", fn text ->
        with [_, line, rest] <- Regex.run(~r/:(\d+): (.*)$/, text),
             true <- String.contains?(rest, label),
             true <- Enum.any?(modules, &Regex.match?(~r/\b#{Regex.escape(&1)}\b(?!\.[A-Z])/, rest)) do
          ":" <> line
        else
          _ -> nil
        end
      end)
    else
      _ -> ""
    end
  end

  defp trace(file) do
    case Process.get({:ripple, file}) do
      nil ->
        shell = Mix.shell()
        Mix.shell(Mix.Shell.Process)

        try do
          Mix.Task.rerun("xref", ["trace", file])
        catch
          _, _ -> :ok
        after
          Mix.shell(shell)
        end

        lines = messages([])
        Process.put({:ripple, file}, lines)
        lines

      lines ->
        lines
    end
  end

  defp messages(found) do
    receive do
      {:mix_shell, _, [text]} -> messages([text | found])
    after
      0 -> found |> Enum.reverse() |> Enum.flat_map(&String.split(IO.iodata_to_binary(&1), "\n"))
    end
  end

  defp say(text), do: Mix.shell().info(text)
  defp pad(n), do: String.pad_leading(Integer.to_string(n), 5)
  defp number(n), do: :erlang.float_to_binary(n / 1, decimals: if(n < 10, do: 1, else: 0))
end
