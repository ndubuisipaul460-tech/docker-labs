-- Runs once, the first time the database volume is created.
CREATE TABLE IF NOT EXISTS notes (
    id         SERIAL PRIMARY KEY,
    text       VARCHAR(200) NOT NULL,
    created_at TIMESTAMPTZ  NOT NULL DEFAULT now()
);

INSERT INTO notes (text) VALUES ('first note: the stack is working');
