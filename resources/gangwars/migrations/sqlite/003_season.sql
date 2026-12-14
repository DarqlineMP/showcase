-- The season under way, one row: its number, its end in unix seconds and the result of the season before it.
CREATE TABLE season (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    number INTEGER NOT NULL,
    ends_at INTEGER NOT NULL,
    last_result TEXT
);

-- Each gang's points, treasury and run of fights with a bought arsenal this season; a gang with no row has none.
CREATE TABLE gang_season (
    gang TEXT PRIMARY KEY,
    points INTEGER NOT NULL,
    treasury INTEGER NOT NULL,
    arsenal_run INTEGER NOT NULL
) WITHOUT ROWID;

-- An account's results over every season.
CREATE TABLE stats (
    account INTEGER PRIMARY KEY,
    fights INTEGER NOT NULL,
    wins INTEGER NOT NULL,
    losses INTEGER NOT NULL,
    kills INTEGER NOT NULL,
    deaths INTEGER NOT NULL,
    point_seconds INTEGER NOT NULL,
    reputation INTEGER NOT NULL
);

-- When the account last picked its gang, in unix seconds: a switch to the other gang waits a day from then.
ALTER TABLE members ADD COLUMN chosen_at INTEGER NOT NULL DEFAULT 0;
