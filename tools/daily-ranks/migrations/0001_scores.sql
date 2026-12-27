CREATE TABLE scores (
    day INTEGER NOT NULL,
    player TEXT NOT NULL,
    score INTEGER NOT NULL CHECK (score BETWEEN 1 AND 50000000),
    reached INTEGER NOT NULL,
    PRIMARY KEY (day, player)
);
CREATE INDEX board ON scores (day, score DESC, reached, player);

-- Keep just one tape per day. A losing submission never stores control inputs.
CREATE TABLE leaders (
    day INTEGER PRIMARY KEY,
    player TEXT NOT NULL,
    score INTEGER NOT NULL,
    reached INTEGER NOT NULL,
    replay TEXT NOT NULL CHECK (length(replay) BETWEEN 48 AND 38416)
);
