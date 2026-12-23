defmodule Ripple.MixProject do
  use Mix.Project

  def project do
    [
      app: :ripple,
      version: "0.1.0",
      elixir: "~> 1.15",
      description: "Shows why a small change compiles half of your Elixir project again",
      deps: []
    ]
  end

  def application, do: [extra_applications: [:mix]]
end
