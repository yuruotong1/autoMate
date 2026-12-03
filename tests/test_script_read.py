import dataclasses
import os

import pytest

from automate.tools import script as script_tool
from automate.tools.registry import ToolRegistry


@pytest.fixture
def read_script(tmp_path, monkeypatch):
    scripts = tmp_path / "home" / "scripts"
    scripts.mkdir(parents=True)
    paths = dataclasses.replace(script_tool.PATHS, home=tmp_path / "home", scripts=scripts)
    monkeypatch.setattr(script_tool, "PATHS", paths)
    reg = ToolRegistry()
    script_tool.register(reg)
    tool = reg.get("script.read")
    return lambda name: tool.call({"name": name}), scripts, tmp_path


def test_reads_a_saved_script(read_script):
    read, scripts, _ = read_script
    (scripts / "123-hello.py").write_text("print('hi')\n")
    assert read("123-hello.py") == {"name": "123-hello.py", "source": "print('hi')\n"}


def test_refuses_absolute_path_outside_scripts(read_script):
    read, _, tmp_path = read_script
    secret = tmp_path / "home" / "secret.key"
    secret.write_text("VAULT_KEY")
    assert read(str(secret)) == {"error": "not found"}


def test_refuses_parent_traversal(read_script):
    read, _, tmp_path = read_script
    (tmp_path / "home" / "secret.key").write_text("VAULT_KEY")
    assert read("../secret.key") == {"error": "not found"}


@pytest.mark.skipif(not hasattr(os, "symlink"), reason="symlinks not available")
def test_refuses_symlink_out_of_scripts(read_script):
    read, scripts, tmp_path = read_script
    secret = tmp_path / "home" / "secret.key"
    secret.write_text("VAULT_KEY")
    try:
        (scripts / "link.py").symlink_to(secret)
    except OSError:
        pytest.skip("cannot create symlinks here")
    assert read("link.py") == {"error": "not found"}
