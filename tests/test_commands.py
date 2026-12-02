# SPDX-License-Identifier: GPL-3.0-or-later
"""qml/commands.js, the message field's slash commands, run under node
(skipped without it): what each line of text turns into.

Planted-bug: /shrug sent with markdown on (its backslash and
underscores would be eaten)."""
# Planted-bugs for the 0.8.6 commands, each caught below: match a picked
# name inside a longer word ("Mo" in "Mona"), let /op take a word as its
# level, start a quote after text on the same line (the quote marker is
# then plain text), and drop a table entry the composer describes.

import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
NODE = shutil.which("node")


def run(expr):
    src = (ROOT / "qml/commands.js").read_text(encoding="utf-8").replace(".pragma library", "")
    script = src + "\nprocess.stdout.write(JSON.stringify(%s))" % expr
    out = subprocess.run([NODE, "-e", script], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


def parse(text, people=None):
    return run("parse(%s, %s)" % (json.dumps(text), json.dumps(people or [])))


CASES = [
    ("hello", {"send": "hello", "markdown": True, "emote": False}),
    ("/me waves", {"send": "waves", "markdown": True, "emote": True}),
    ("/ME waves\nagain", {"send": "waves\nagain", "markdown": True, "emote": True}),
    ("/shrug", {"send": "¯\\_(ツ)_/¯", "markdown": False, "emote": False}),
    ("/shrug ok then", {"send": "ok then ¯\\_(ツ)_/¯", "markdown": False, "emote": False}),
    ("/plain *not bold*", {"send": "*not bold*", "markdown": False, "emote": False}),
    ("/topic A new topic", {"topic": "A new topic"}),
    ("/topic", {"topic": ""}),
    ("/nick Mo", {"nick": "Mo"}),
    ("/invite @a:b.org", {"invite": "@a:b.org"}),
    ("/join #room:b.org", {"join": "#room:b.org"}),
    ("/join !id:b.org", {"join": "!id:b.org"}),
    ("//etc/hosts", {"send": "/etc/hosts", "markdown": True, "emote": False}),
    ("/home", {"unknown": "/home"}),
    ("/me", {"usage": "/me", "needs": "text"}),
    ("/invite bob", {"usage": "/invite", "needs": "user"}),
    ("/join room", {"usage": "/join", "needs": "room"}),
    ("/tableflip", {"send": "(╯°□°)╯︵ ┻━┻", "markdown": False, "emote": False}),
    ("/lenny hi", {"send": "hi ( ͡° ͜ʖ ͡°)", "markdown": False, "emote": False}),
    ("/spoiler it was him", {"send": "||it was him||", "markdown": True, "emote": False}),
    ("/spoiler", {"usage": "/spoiler", "needs": "text"}),
    ("/roomname Sailing", {"roomname": "Sailing"}),
    # chat effects as Element sends them: the text plain with the msgtype,
    # without text the emote the composer writes (planted-bug: markdown on)
    ("/confetti Happy *new* year", {"send": "Happy *new* year", "markdown": False, "emote": False,
                                    "effect": "nic.custom.confetti"}),
    ("/spaceinvaders pew", {"send": "pew", "markdown": False, "emote": False,
                            "effect": "io.element.effects.space_invaders"}),
    ("/snowfall", {"effectFallback": "snowfall"}),
    ("/HEARTS", {"effectFallback": "hearts"}),
    ("/roomname", {"usage": "/roomname", "needs": "text"}),
    ("/leave", {"leave": True}),
    ("/kick @a:b.org", {"kick": "@a:b.org", "reason": ""}),
    ("/ban @a:b.org spam, again", {"ban": "@a:b.org", "reason": "spam, again"}),
    ("/unban @a:b.org", {"unban": "@a:b.org", "reason": ""}),
    ("/kick", {"usage": "/kick", "needs": "user"}),
    ("/op @a:b.org", {"op": "@a:b.org", "level": None}),
    ("/op @a:b.org 100", {"op": "@a:b.org", "level": 100}),
    ("/op @a:b.org high", {"usage": "/op", "needs": "level"}),
    ("/deop @a:b.org", {"deop": "@a:b.org"}),
    ("/deop @a:b.org now", {"usage": "/deop", "needs": "user"}),
    ("/ignore @a:b.org", {"ignore": "@a:b.org"}),
    ("/unignore @a:b.org", {"unignore": "@a:b.org"}),
    ("/msg @a:b.org hello there", {"msg": "@a:b.org", "text": "hello there"}),
    ("/msg @a:b.org", {"msg": "@a:b.org", "text": ""}),
    ("/msg nobody", {"usage": "/msg", "needs": "user"}),
    ("/myroomnick Mo", {"roomnick": "Mo"}),
    ("/roomnick Mo", {"roomnick": "Mo"}),
    ("/whois @a:b.org", {"whois": "@a:b.org"}),
    ("/whois @a:b.org extra", {"usage": "/whois", "needs": "user"}),
    ("/unflip", {"send": "┬─┬ノ( º _ ºノ)", "markdown": False, "emote": False}),
    ("/ not a command", {"send": "/ not a command", "markdown": True, "emote": False}),
    ("a /me in the middle", {"send": "a /me in the middle", "markdown": True, "emote": False}),
]


@pytest.mark.skipif(not NODE, reason="no node")
@pytest.mark.parametrize("text,want", CASES)
def test_slash_commands(text, want):
    assert parse(text) == want


PEOPLE = [{"user_id": "@mo:b.org", "name": "Mo"}, {"user_id": "@mob:b.org", "name": "Mo B"}]


@pytest.mark.skipif(not NODE, reason="no node")
@pytest.mark.parametrize("text,want", [
    ("/kick Mo spam", {"kick": "@mo:b.org", "reason": "spam"}),
    ("/kick Mo B", {"kick": "@mob:b.org", "reason": ""}),
    ("/op Mo B 50", {"op": "@mob:b.org", "level": 50}),
    ("/invite Mo", {"invite": "@mo:b.org"}),
    ("/kick Mona", {"usage": "/kick", "needs": "user"}),
    ("/remove Mo spam", {"kick": "@mo:b.org", "reason": "spam"}),
    ("/j #room:b.org", {"join": "#room:b.org"}),
    ("/goto !id:b.org", {"join": "!id:b.org"}),
    ("/part", {"leave": True}),
])
def test_picked_names_stand_for_their_ids(text, want):
    """A name picked from the "@" list is written as the name; the
    command takes that person, the longest name first, never a name that
    only starts a longer word."""
    assert parse(text, PEOPLE) == want


@pytest.mark.skipif(not NODE, reason="no node")
@pytest.mark.parametrize("sender,body,before,want", [
    ("Ann", "hi", "", "> Ann: hi\n\n"),
    ("Ann", "one\n\ntwo", "", "> Ann: one\n>\n> two\n\n"),
    ("Ann", "hi", "so", "\n\n> Ann: hi\n\n"),
    ("Ann", "hi", "so\n", "> Ann: hi\n\n"),
    ("", "hi", "", "> hi\n\n"),
])
def test_quote(sender, body, before, want):
    """A quote is a markdown block quote: each line marked (an empty one
    too, or the quote ends there), on a line of its own after text, and an
    empty line after it so the answer is outside it."""
    assert run("quote(%s, %s, %s)" % (json.dumps(sender), json.dumps(body), json.dumps(before))) == want


@pytest.mark.skipif(not NODE, reason="no node")
def test_mentions_room_as_the_core_does():
    """The core mentions the room when the body has "@room" in it
    (timeline.rs with_mentions), so the warning asks for the same."""
    assert run("[mentionsRoom('hi @room'), mentionsRoom('@roommates'), mentionsRoom('room')]") == [True, True, False]


def test_every_command_in_the_list_is_described_and_parsed():
    """Each command the "/" list offers has its line in
    Composer.commandText, and parse() knows it (no row that only says
    "is no command")."""
    src = (ROOT / "qml/commands.js").read_text(encoding="utf-8")
    table = re.findall(r'\{ name: "([a-z]+)"', src)
    composer = (ROOT / "qml/components/Composer.qml").read_text(encoding="utf-8")
    body = composer[composer.index("function commandText"):composer.index("function commandSuggestions")]
    described = re.findall(r'case "([a-z]+)":', body)
    assert sorted(table) == sorted(described)
    assert table == sorted(table)
    if NODE:
        for name in table:
            if name == "react":
                continue  # Composer.send's, while replying
            assert "unknown" not in parse("/" + name + " @a:b.org x"), name
