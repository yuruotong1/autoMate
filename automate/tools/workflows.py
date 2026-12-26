"""Call the same JSONL entry point as the macOS panel. No screen access."""
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[2]


def inspect_text(text: str) -> dict:
    if not isinstance(text, str) or len(text) > 80000:
        raise ValueError("expected up to 80000 characters")
    result = subprocess.run(
        ["node", str(ROOT / "assist" / "desktop.mjs")],
        cwd=ROOT, input=json.dumps({"text": text}) + "\n",
        encoding="utf-8", capture_output=True, timeout=25, check=True,
    )
    return json.loads(result.stdout)
