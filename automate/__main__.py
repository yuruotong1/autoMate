"""One document from stdin, one read-only tool result on stdout."""
import json
import sys

from .tools.registry import build_default_registry


def main():
    tool = build_default_registry().get("workflow.inspect")
    result = tool.call({"text": sys.stdin.read(80001)})
    print(json.dumps(result, ensure_ascii=False))
    return int(result["state"] == "failed")


if __name__ == "__main__":
    sys.exit(main())
