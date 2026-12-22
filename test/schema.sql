CREATE TABLE players (
    id bigint PRIMARY KEY CHECK (id > 0),
    balance bigint NOT NULL DEFAULT 0 CHECK (balance >= 0)
);

CREATE TABLE receipts (
    player bigint NOT NULL REFERENCES players(id),
    request bytea NOT NULL CHECK (octet_length(request) BETWEEN 1 AND 128),
    delta bigint NOT NULL CHECK (delta <> 0),
    balance_after bigint NOT NULL CHECK (balance_after >= 0),
    status text NOT NULL CHECK (status IN ('posted', 'insufficient_funds', 'overflow')),
    PRIMARY KEY (player, request)
);

CREATE VIEW journal AS
  SELECT player, request, delta, -delta AS house_delta, balance_after
  FROM receipts WHERE status = 'posted';
