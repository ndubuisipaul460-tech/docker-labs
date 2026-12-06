"""Small notes API. nginx sends /api/* here; data lives in PostgreSQL."""
import os
import socket

import psycopg
from flask import Flask, jsonify, request

app = Flask(__name__)


def db():
    return psycopg.connect(
        host=os.environ["DB_HOST"],
        dbname=os.environ["POSTGRES_DB"],
        user=os.environ["POSTGRES_USER"],
        password=os.environ["POSTGRES_PASSWORD"],
        connect_timeout=3,
    )


@app.get("/api/health")
def health():
    """Healthy only if the API can run a query on the database."""
    try:
        with db() as conn:
            conn.execute("SELECT 1")
        return jsonify(status="ok", api=socket.gethostname(), db="reachable")
    except Exception as exc:  # report the reason, keep the API up
        return jsonify(status="error", db=str(exc)), 503


@app.get("/api/notes")
def list_notes():
    with db() as conn:
        rows = conn.execute(
            "SELECT id, text, created_at FROM notes ORDER BY id"
        ).fetchall()
    return jsonify([{"id": r[0], "text": r[1], "created_at": r[2].isoformat()} for r in rows])


@app.post("/api/notes")
def add_note():
    text = (request.get_json(silent=True) or {}).get("text", "").strip()
    if not text or len(text) > 200:
        return jsonify(error="text is required (max 200 characters)"), 400
    with db() as conn:
        note_id = conn.execute(
            "INSERT INTO notes (text) VALUES (%s) RETURNING id", (text,)
        ).fetchone()[0]
    return jsonify(id=note_id, text=text), 201
