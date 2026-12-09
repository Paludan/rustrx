# SPDX-License-Identifier: GPL-3.0-or-later
"""qml/*.js under node for the tests (skipped without node): a library's
source as Qt loads it, an expression run after it, its JSON result."""
import json
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
NODE = shutil.which("node")
needs_node = pytest.mark.skipif(not NODE, reason="node not installed")


def load(path):
    """A library's source without its `.pragma library` line."""
    return (ROOT / path).read_text(encoding="utf-8").replace(".pragma library", "")


def with_markup(path):
    """A library that does `.import "markup.js" as Markup`, as Qt does it:
    markup.js's escaped() as Markup.escaped."""
    src = load(path).replace('.import "markup.js" as Markup', "")
    return "var Markup = (function () {\n" + load("qml/markup.js") + "\nreturn { escaped: escaped } })()\n" + src


def run_src(src, expr, env=None):
    """The JSON value of expr, run after src."""
    script = src + "\nprocess.stdout.write(JSON.stringify(%s))" % expr
    out = subprocess.run([NODE, "-e", script], capture_output=True, text=True, check=True, env=env)
    return json.loads(out.stdout)


def run(path, expr):
    """The JSON value of expr, run after the library at path."""
    return run_src(load(path), expr)
