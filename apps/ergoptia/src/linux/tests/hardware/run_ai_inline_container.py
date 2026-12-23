#!/usr/bin/env python3
# tests/hardware/run_ai_inline_container.py
"""AI inline auto-type into a real editor, and never into a password field.

Closes the "AI inline auto-type" check on a container (maintainer decision of
2026-11-10). The real daemon runs over the kernel model, with the AI enabled
on the API backend (tests/hardware/core/fake_llm_server.py, an OpenAI-compatible
API on loopback) and the trigger menu's inline switch on, as a user leaves it.

1. In mousepad on Xvfb, "bonjour" then a pause asks for a prediction; the
   finished prediction is typed through the daemon's virtual keyboard, with
   no Tab and no accepting key typed by the user. The editor's text is read
   back over AT-SPI.
2. In a GTK password field, the same typing and pause reach the field as typed
   and no prediction is requested or typed.

Exit 0 = every assertion held; 1 = a failure; 2 = no environment.
"""

import json
import os
import secrets
import sys
import time

import container_session as cs

KEYBOARD = "Ergopti Proof Keyboard"
KEY_TAB, KEY_SPACE, KEY_SLASH, KEY_LEFTCTRL = 15, 57, 53, 29
LETTERS = {
    c: k
    for k, c in zip(
        [
            16,
            17,
            18,
            19,
            20,
            21,
            22,
            23,
            24,
            25,
            30,
            31,
            32,
            33,
            34,
            35,
            36,
            37,
            38,
            44,
            45,
            46,
            47,
            48,
            49,
            50,
        ],
        "qwertyuiopasdfghjklzxcvbnm",
    )
}
LETTERS[" "], LETTERS["/"] = KEY_SPACE, KEY_SLASH
REPLY = "que tout le monde va bien"
PORT = 18000 + os.getpid() % 1000

PREPARE = r"""
assert(require("ai.engine.preferences").set_many({ ["llm.trigger.inline_autotype"] = true }),
	"the inline switch must reach canonical preferences")
"""


def type_text(session, text):
    for char in text:
        session.tap(KEYBOARD, LETTERS[char])


def write_api_entries(config, bearer):
    """Writes the daemon's API entry file, private from its creation.

    The entry's key is a fresh random value of this run, not a fixed string a
    copy of the file would carry to another run; the file is created with mode
    0600 rather than chmod-ed after the key was written under the umask.
    """
    entries = {
        "version": 1,
        "active_id": "proof",
        "entries": [
            {
                "id": "proof",
                "provider": "openai_compat",
                "label": "Proof",
                "token": bearer,
                "model": "proof-model",
                "base_url": "http://127.0.0.1:%d/v1" % PORT,
            }
        ],
    }
    path = config / "api_keys.json"
    descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
        json.dump(entries, handle)


def requests(log):
    if not log.exists():
        return []
    return [json.loads(line) for line in log.read_text().splitlines() if line.strip()]


def user_text(row):
    """What one logged request tells the model the user typed."""
    messages = json.loads(row["body"])["messages"]
    return "\n".join(m["content"] for m in messages if m["role"] == "user")


def proof():
    session = cs.Session("x11", [{"event": 90, "name": KEYBOARD, "kind": "keyboard"}])
    try:
        session.mount_devices()
        session.start_desktop()
        log, ready = session.root / "llm.log", session.root / "llm.ready"
        session.spawn(
            [
                sys.executable,
                str(cs.HERE / "core/fake_llm_server.py"),
                "--port",
                str(PORT),
                "--log",
                str(log),
                "--reply",
                REPLY,
                "--ready-file",
                str(ready),
            ]
        )
        if not cs.wait_for(ready.exists, 10):
            raise RuntimeError("ENVIRONMENT: the fake LLM API never started")
        session.env["ERGOPTI_LIVE_LLM_PORT"] = str(PORT)
        config = session.prepare(PREPARE)
        bearer = secrets.token_hex(16)
        write_api_entries(config, bearer)
        session.start_daemon()
        cs.check(
            session.editor(session.root / "inline.txt"),
            "mousepad shows an empty document on AT-SPI",
        )
        time.sleep(2)

        # 1/ The editor.
        mark, before = session.mark(), len(requests(log))
        # Predictions arm only at a word boundary: the space ends the word.
        type_text(session, "bonjour ")
        expected = "bonjour " + REPLY
        state = cs.wait_for(
            lambda: (lambda s: s if s[0] == expected else None)(session.editor_state()), 15
        )
        rows = session.since(mark)
        if not state:
            print("  editor holds: %r" % (session.editor_state()[0],))
        cs.check(
            len(requests(log)) > before, "the pause after the word asked the API for a prediction"
        )
        # mousepad marks its window title modified at the first key. The field was
        # withdrawn there: the request lost the "b", and was never sent at all
        # when the new check outlasted the word.
        cs.check(
            all("bonjour" in user_text(row) for row in requests(log)[before:]),
            "the request holds the whole word, the key that renamed the window included",
        )
        cs.check(
            "application is still being identified" not in session.log_text(),
            "the field was never withdrawn while the word was typed",
        )
        cs.check(
            all(row["authorization"] == "Bearer " + bearer for row in requests(log)),
            "every request carries this run's key from the entry file",
        )
        cs.check(
            state is not None, "the finished prediction was typed into mousepad: %r" % expected
        )
        cs.check(
            "Inline mode: typing the finished prediction" in session.log_text(),
            "the daemon typed it in inline mode",
        )
        cs.check(
            not any(row.startswith("K %d " % KEY_TAB) for row in rows), "no Tab left the daemon"
        )
        # Typed key by key through the layout, not pasted: the user typed no
        # "q", and a revoked layout receipt sends every replacement to the
        # clipboard route instead (Ctrl+V). The session's first daemon key
        # switches the X server's source slave, whose same-group XKB notify
        # once revoked the receipt for good (TODO.md, decided by the maintainer
        # on 2026-11-11: renew it when the re-read keymap is identical).
        cs.check(
            "K %d 1" % LETTERS["q"] in rows and "K %d 1" % KEY_LEFTCTRL not in rows,
            "the prediction was typed through the layout, not pasted",
        )

        # 2/ A password field.
        session.spawn(
            [
                sys.executable,
                str(cs.HERE / "core/atspi_fixture_app.py"),
                "Proof password",
                "password",
                "--lifetime-seconds",
                "60",
            ]
        )
        cs.check(
            cs.wait_for(lambda: session.text_widget("password_text"), 15),
            "the password field is on AT-SPI",
        )
        time.sleep(1.5)
        mark, before = session.mark(), len(requests(log))
        typed = "secret"
        type_text(session, typed)
        time.sleep(4)
        text, _ = session.editor_state("password_text")
        cs.check(
            text is not None and len(text) == len(typed),
            "the password field holds only what was typed",
        )
        cs.check(
            len(requests(log)) == before, "no prediction was requested from the password field"
        )
        letters = [row for row in session.since(mark) if row.endswith(" 1")]
        cs.check(len(letters) == len(typed), "the daemon typed nothing beyond the user's own keys")
        editor, _ = session.editor_state()
        cs.check(editor == expected, "the editor is unchanged by the password-field typing")
    except cs.ProofFailure:
        # The whole log: a prediction never asked is decided by the AI path's
        # debug lines (held, not armed, withheld), which can lie far above the end.
        session.dump_log(lines=None)
        raise
    finally:
        session.stop()


if __name__ == "__main__":
    sys.exit(cs.run(proof))
