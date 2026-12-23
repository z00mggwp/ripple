# Contributing

- `lib/ripple.ex` is the calculation. It knows nothing about Mix
- `lib/mix/tasks/ripple.ex` reads what Elixir remembers about the last compile, and prints

`mix test` checks the calculation. `bash test/truth.sh FOLDER 14` changes files of a real project and compares with what Elixir compiles. Use a copy of the project, the script writes into the files and puts them back.

If a number is wrong in your project, please send the output of `mix ripple FILE` and of `mix compile --verbose` after a change of that file.
