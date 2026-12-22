defmodule WalletActors.MixProject do
  use Mix.Project

  def project do
    [app: :wallet_actors, version: "1.0.0", elixir: "~> 1.18", deps: [{:postgrex, "~> 0.23.1"}]]
  end
end
