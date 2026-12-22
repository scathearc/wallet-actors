defmodule Ledger do
  @moduledoc """
  Transfers between a player and the house use integer minor units.
  The row lock serialises requests even from separate BEAM nodes.
  """
  import Postgrex, only: [query!: 3]
  @max 9_223_372_036_854_775_807

  def post(player, key, delta)
      when is_integer(player) and player in 1..@max and
             is_integer(delta) and delta != 0 and delta >= -@max and delta <= @max and
             is_binary(key) and byte_size(key) in 1..128 do
    {:ok, result} =
      Postgrex.transaction(Wallet.DB, fn tx ->
        query!(tx, "INSERT INTO players (id) VALUES ($1) ON CONFLICT DO NOTHING", [player])

        [[balance]] =
          query!(tx, "SELECT balance FROM players WHERE id = $1 FOR UPDATE", [player]).rows

        # Replay the original answer before considering the current balance.
        sql =
          "SELECT delta, balance_after, status FROM receipts WHERE player = $1 AND request = $2"

        case query!(tx, sql, [player, key]).rows do
          [[^delta, prior, status]] -> reply(status, prior)
          [[_, _, _]] -> {:error, :conflict}
          [] -> apply_once(tx, player, key, delta, balance)
        end
      end)

    result
  end

  defp apply_once(tx, player, key, delta, balance) do
    {status, updated} =
      cond do
        balance + delta < 0 -> {"insufficient_funds", balance}
        balance + delta > @max -> {"overflow", balance}
        true -> {"posted", balance + delta}
      end

    sql =
      "INSERT INTO receipts (player, request, delta, balance_after, status) VALUES ($1,$2,$3,$4,$5)"

    query!(tx, sql, [player, key, delta, updated, status])

    if status == "posted" do
      query!(tx, "UPDATE players SET balance = $2 WHERE id = $1", [player, updated])
    end

    reply(status, updated)
  end

  defp reply("posted", balance), do: {:ok, balance}
  defp reply("insufficient_funds", _), do: {:error, :insufficient_funds}
  defp reply("overflow", _), do: {:error, :overflow}
end
