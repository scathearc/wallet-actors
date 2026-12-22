ExUnit.start()
# Each run owns a fresh schema in a local test database. Only that schema is removed.
database = System.get_env("PGDATABASE", "wallet_actors_test")
unless String.ends_with?(database, "_test"), do: raise("Use a dedicated *_test database")
schema = "wallet_" <> Base.encode16(:crypto.strong_rand_bytes(10), case: :lower)

options = [
  database: database,
  hostname: "127.0.0.1",
  port: String.to_integer(System.get_env("PGPORT", "5432"))
]

{:ok, supervisor} =
  Supervisor.start_link(
    [
      {Postgrex, options ++ [name: Wallet.DB, pool_size: 8, parameters: [search_path: schema]]},
      {Registry, keys: :unique, name: Wallet.Registry},
      {DynamicSupervisor, strategy: :one_for_one, name: Wallet.Supervisor}
    ],
    strategy: :rest_for_one
  )

Process.unlink(supervisor)
Postgrex.query!(Wallet.DB, "CREATE SCHEMA " <> schema, [])

ExUnit.after_suite(fn _ ->
  Postgrex.query!(Wallet.DB, "DROP SCHEMA " <> schema <> " CASCADE", [])
  Supervisor.stop(supervisor)
end)

for ddl <- File.read!(Path.join(__DIR__, "schema.sql")) |> String.split(";", trim: true),
    String.trim(ddl) != "",
    do: Postgrex.query!(Wallet.DB, ddl, [])
