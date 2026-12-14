-- The gang an account runs with in the current season; the next season starts without rows.
CREATE TABLE members (
    account INTEGER PRIMARY KEY,
    gang TEXT NOT NULL
);

-- An account's kits by slot (1..3): two weapon ids each. Kits outlive seasons.
CREATE TABLE kits (
    account INTEGER NOT NULL,
    slot INTEGER NOT NULL,
    first INTEGER NOT NULL,
    second INTEGER NOT NULL,
    PRIMARY KEY (account, slot)
) WITHOUT ROWID;

-- The kit slot an account plays with.
CREATE TABLE active_kits (
    account INTEGER PRIMARY KEY,
    slot INTEGER NOT NULL
);
