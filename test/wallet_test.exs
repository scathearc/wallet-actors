defmodule WalletTest do
  use ExUnit.Case, async: false

  setup do
    %{player: System.unique_integer([:positive, :monotonic])}
  end

  defp many(fun) do
    1..40
    |> Task.async_stream(fun, max_concurrency: 40, timeout: 20_000)
    |> Enum.map(fn {:ok, reply} -> reply end)
    |> Enum.frequencies()
  end

  defp reconcile(player) do
    [[balance, count, total, net]] =
      Postgrex.query!(
        Wallet.DB,
        """
        SELECT p.balance, count(*), sum(j.delta)::bigint, sum(j.delta + j.house_delta)::bigint
        FROM players p JOIN journal j ON j.player = p.id
        WHERE p.id = $1 GROUP BY p.id
        """,
        [player]
      ).rows

    assert net == 0
    assert balance == total
    {balance, count}
  end

  test "40 concurrent retries of a credit create one transfer", %{player: p} do
    assert many(fn _ -> Wallet.post(p, "payout", 70) end) == %{{:ok, 70} => 40}
    assert reconcile(p) == {70, 1}
  end

  test "a process dies after commit and before the caller observes the receipt", %{player: p} do
    pid = Wallet.server(p)
    ref = Process.monitor(pid)
    # Do not collect the first reply. Messages from this sender are ordered.
    _request = :gen_server.send_request(pid, {:post, "payout", 120})
    assert :sys.get_state(pid) == p
    assert reconcile(p) == {120, 1}
    Process.exit(pid, :kill)
    assert_receive {:DOWN, ^ref, :process, ^pid, :killed}, 1000
    assert Wallet.post(p, "bet", -20) == {:ok, 100}
    assert Wallet.server(p) != pid
    assert Wallet.post(p, "payout", 120) == {:ok, 120}
    assert reconcile(p) == {100, 2}
  end

  test "a changed amount under an existing key is a conflict", %{player: p} do
    assert Wallet.post(p, "a", 1) == {:ok, 1}
    assert Wallet.post(p, "a", 10) == {:error, :conflict}
    assert reconcile(p) == {1, 1}
  end

  test "independent database clients cannot overdraw one balance", %{player: p} do
    assert Wallet.post(p, "seed", 10) == {:ok, 10}
    outcomes = many(fn i -> Ledger.post(p, "bet-#{i}", -10) end)
    assert outcomes == %{{:ok, 0} => 1, {:error, :insufficient_funds} => 39}
    assert reconcile(p) == {0, 2}
  end

  test "the same request key can be used by different players", %{player: p} do
    other = System.unique_integer([:positive, :monotonic])
    assert Wallet.post(p, "a", 2) == {:ok, 2}
    assert Wallet.post(other, "a", 3) == {:ok, 3}
    assert Wallet.server(p) != Wallet.server(other)
    assert reconcile(p) == {2, 1}
    assert reconcile(other) == {3, 1}
  end

  test "a declined debit stays declined even if funds arrive later", %{player: p} do
    assert Wallet.post(p, "debit", -10) == {:error, :insufficient_funds}
    assert Wallet.post(p, "fund", 20) == {:ok, 20}
    assert Wallet.post(p, "debit", -10) == {:error, :insufficient_funds}
    assert reconcile(p) == {20, 1}
  end

  test "credits cannot overflow a signed 64-bit balance", %{player: p} do
    max = 9_223_372_036_854_775_807
    assert Wallet.post(p, "max", max) == {:ok, max}
    assert Wallet.post(p, "more", 1) == {:error, :overflow}
    assert reconcile(p) == {max, 1}
  end

  test "concurrent database clients agree on one receipt for a key", %{player: p} do
    replies = many(fn i -> Ledger.post(p, "shared", 1 + rem(i, 2)) end)
    assert replies[{:error, :conflict}] == 20
    assert {value, 1} = reconcile(p)
    assert value in [1, 2]
    assert replies[{:ok, value}] == 20
  end
end
