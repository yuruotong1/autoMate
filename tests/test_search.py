from unittest.mock import Mock

import pytest

from automate.store import Database
from automate.tools import search


@pytest.fixture
def search_db(tmp_path, monkeypatch):
    db = Database(tmp_path / "search.db", vault=Mock())
    monkeypatch.setattr(search, "get_db", lambda: db)
    try:
        for name, text, timestamp in [
            ("strong", "retrieval retrieval retrieval", 1),
            ("weak", "retrieval mentioned once in a long unrelated discussion", 2),
        ]:
            db.execute(
                "INSERT INTO notes (id, title, body, created_at, updated_at) VALUES (?, ?, ?, ?, ?)",
                (name, "Paper", text, timestamp, timestamp),
            )
            db.execute(
                "INSERT INTO files_meta (id, sha256, filename, size, description, created_at) VALUES (?, ?, ?, ?, ?, ?)",
                (name, name, "Paper", 1, text, timestamp),
            )
        yield db
    finally:
        db._conn.close()


@pytest.mark.parametrize("kind", ["notes", "files"])
def test_find_ranks_before_applying_limit(search_db, kind):
    results = search.find(query="retriev", kinds=[kind], limit=1)["results"]
    assert [row["id"] for row in results] == ["strong"]
    assert results[0]["rank"] < 0


def test_find_merges_the_best_matches_across_kinds(search_db):
    results = search.find(query="retrieval", limit=2)["results"]
    assert {(row["kind"], row["id"]) for row in results} == {("file", "strong"), ("note", "strong")}
