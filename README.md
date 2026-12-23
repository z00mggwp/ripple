> **Note:** This project is no longer actively developed. The code and releases stay available.

# ripple

You change one line, and Elixir says "Compiling 92 files". ripple shows which files do that, and which line to change so that it stops.

```text
$ mix ripple
A change of one file compiles 8.0 of 266 files, on average

Files that compile the most when they change
     92  lib/absinthe/phase.ex
     18  lib/absinthe/introspection/type_kind.ex
     13  lib/absinthe/adapter.ex
     ...

References that cost the most
  lib/absinthe/type/custom.ex:1
    needs lib/absinthe/schema/notation.ex while compiling
    Without this: 7.1 files on average instead of 8.0
  ...
```

(This is [Absinthe](https://github.com/absinthe-graphql/absinthe), shortened.)

To ask about one file:

```sh
mix ripple lib/shop/user.ex
```

It lists what a change of this file compiles again, and the way that leads there.

## Install

```sh
mix archive.install github z00mggwp/ripple
```

Then `mix ripple` works in every project, and nothing is added to your mix.exs. It needs Elixir 1.15 or newer. After you change to another version of Elixir, install it again.

## What to do with the answer

There are two kinds of lines in the list:

- **"needs X while compiling"**: a macro, or a call in the body of the module. If the call can move into a function, or the macro into a module of its own, the file stops following every change of X.
- **"is needed by 11 files while compiling, and it knows Y"**: those 11 files are compiled again when Y changes, although they never heard of it. This is the usual reason for the big numbers. Move the part that is needed while compiling into a small module that does not know Y.

The numbers next to it say what you would win.

## Keep it that way

```sh
mix ripple --fail-above 50
```

ends with 1 if a change of one file compiles more than 50.

`mix ripple --numbers` prints every file with its number, for scripts.

## Does it tell the truth?

The [test](test/truth.sh) takes Absinthe, Ecto, Oban and Phoenix LiveDashboard, changes 14 files in each, one after the other, and counts what Elixir really compiles. All numbers have to be the same. This runs with Elixir 1.17 and 1.19.

It counts changes inside a file. If you add a field to a struct or change which functions are public, Elixir can compile more. In an umbrella project, run it in one of the apps.

## License

MIT
