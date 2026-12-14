# SPDX-License-Identifier: GPL-3.0-or-later
"""The login page's homeserver picker (qml/servers.js, 0.9.3 G4), run in
node where it is installed: a typed address maps to the list's entry, to
"other", or to "" (the Matrix ID's server). Planted-bugs: keep the scheme
("https://matrix.org" is "other"); match case-sensitively; return "other"
for an empty field."""
import json
import pathlib
import shutil
import subprocess

import pytest

ROOT = pathlib.Path(__file__).resolve().parents[1]
SRC = (ROOT / "qml/servers.js").read_text(encoding="utf-8").replace(".pragma library", "")


def run(expr):
    if not shutil.which("node"):
        pytest.skip("node not installed")
    out = subprocess.run(["node", "-e", SRC + "\nconsole.log(JSON.stringify(" + expr + "))"],
                         capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


def test_choice_of_a_typed_address():
    assert run('choiceOf("matrix.org")') == "matrix.org"
    assert run('choiceOf(" https://Matrix.org/ ")') == "matrix.org"
    assert run('choiceOf("mo-e15-eos.fritz.box")') == "other"
    assert run('choiceOf("")') == ""
    assert run('choiceOf("   ")') == ""


def test_the_list_is_plain_server_names():
    servers = run("servers")
    assert servers[0] == "matrix.org"
    assert len(servers) == len(set(servers))
    for s in servers:
        assert s == s.strip().lower() and "/" not in s and ":" not in s


def test_a_bare_name_on_the_own_server():
    """0.9.4 D10: the invite dialog offers a bare name as an ID on the own
    server. Planted-bugs: keep the "@" twice; offer one once a server is
    typed; offer one for upper case or spaces (no valid Matrix ID)."""
    own = '"@me:mo-e15-eos.fritz.box"'
    assert run('idOnOwnServer("dave", ' + own + ')') == "@dave:mo-e15-eos.fritz.box"
    assert run('idOnOwnServer(" @dave ", ' + own + ')') == "@dave:mo-e15-eos.fritz.box"
    assert run('idOnOwnServer("d.a_v-e=1/+", "@me:x.org:8448")') == "@d.a_v-e=1/+:x.org:8448"
    assert run('idOnOwnServer("dave:matrix.org", ' + own + ')') == ""
    assert run('idOnOwnServer("@dave:", ' + own + ')') == ""
    assert run('idOnOwnServer("Dave", ' + own + ')') == ""
    assert run('idOnOwnServer("da ve", ' + own + ')') == ""
    assert run('idOnOwnServer("@", ' + own + ')') == ""
    assert run('idOnOwnServer("", ' + own + ')') == ""
    assert run('idOnOwnServer("dave", "")') == ""
