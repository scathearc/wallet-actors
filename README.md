# Wallet actors

A win posts to PostgreSQL. The caller loses the reply, the player process exits, and another wager changes the balance. What should the retry return?

This Elixir example returns the balance on the original receipt. In [the crash test](test/wallet_test.exs), that is 120 units. The live balance stays at 100 and the journal contains exactly two transfers.

## How it works

[Wallet](lib/wallet.ex) starts a supervised GenServer for each active player. Calls for one player queue in that process. Other players can proceed independently. Idle processes exit after five minutes.

[Ledger](lib/ledger.ex) handles the harder case where two application nodes both believe they own the player. Each writer locks the same player row before reading the receipt. A fresh request records the result and the balance change in one transaction. A repeated key returns the stored result, including a refusal. Changing the amount under the same key produces a conflict.

The [schema](test/schema.sql) uses a single currency and integer minor units. The journal projects opposite player and house entries from each accepted transfer. The tests reconcile the journal against the balance, race 40 clients for the last available funds, and check duplicate deposits, conflicting retries, late funding and integer limits.

## Run the tests

Use Elixir 1.20, Erlang/OTP 29 and a local PostgreSQL 18 instance. The test role needs permission to create schemas in a dedicated test database.

```sh
createdb -h 127.0.0.1 wallet_actors_test
mix deps.get
mix test
```

Postgrex reads `PGUSER` and `PGPASSWORD`. The suite uses localhost and accepts `PGPORT` and `PGDATABASE`. Each run creates and drops only its own randomly named schema. The database name must end in `_test`.

This is a standalone implementation of the per-player write pattern, using synthetic transactions. Authentication, custody, currency conversion and external payment delivery are outside its scope.
