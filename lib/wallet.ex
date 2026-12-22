defmodule Wallet do
  @moduledoc """
  One supervised process per active player. Calls for different players can run concurrently.
  A timeout is an unknown outcome. Retry the same command with the same key.
  """
  use GenServer, restart: :temporary
  @idle :timer.minutes(5)

  def start_link(player), do: GenServer.start_link(__MODULE__, player, name: via(player))

  defp via(player), do: {:via, Registry, {Wallet.Registry, player}}

  def server(player) when is_integer(player) and player > 0 do
    case GenServer.whereis(via(player)) do
      nil ->
        case DynamicSupervisor.start_child(Wallet.Supervisor, {__MODULE__, player}) do
          {:ok, pid} -> pid
          {:error, {:already_started, pid}} -> pid
        end

      pid ->
        pid
    end
  end

  def post(player, key, delta)
      when is_integer(delta) and delta != 0 and is_binary(key) and byte_size(key) in 1..128 do
    GenServer.call(server(player), {:post, key, delta}, 15_000)
  end

  @impl true
  def init(player), do: {:ok, player, @idle}

  @impl true
  def handle_call({:post, key, delta}, _from, player) do
    {:reply, Ledger.post(player, key, delta), player, @idle}
  end

  @impl true
  def handle_info(:timeout, player), do: {:stop, :normal, player}
end
