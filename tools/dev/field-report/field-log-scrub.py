#!/usr/bin/env python3
# tools/dev/field-report/field-log-scrub.py
"""Copy one ErgoptiPlus log with the user's typed text removed.

A field report is pushed to a public repository, and the DEBUG log the driver
writes by default carries what the user typed: every hotstring expansion as
"'trigger' → 'replacement'", up to 250 characters of each AI prompt, and each
streamed AI chunk. The copy keeps every other line as it is and rewrites those:

- an expansion keeps its trigger only when it is a bundled trigger (public,
  it is in this repository) and names its replacement <bundled> or <personal>,
  never its text, so the report still shows which entry fired;
- a prompt or a streamed chunk keeps its size and loses its text.

Each driver spells these lines its own way: macOS logs the expansion with both
sides, Windows logs the fired trigger alone and Windows and Linux log typed
characters, selections and model text in their error and diagnostic lines. The
continuation lines of a withheld body go with it, a multi-line body has no
timestamp of its own. {tools.test}/test-field-log-scrub.cjs renders every Windows
and Linux template from the source, so a new spelling cannot pass unnoticed.
"""

import argparse
import pathlib
import re
import sys

# Beside this script, wherever it was loaded from.
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import field_toml  # noqa: E402

EXPANSION = re.compile(
    r"(?P<head>(?:Auto|Terminator)-expand: )'(?P<trigger>.*?)' → '(?P<repl>.*?)'\.$"
)
PROMPT = re.compile(
    r"(?P<head>\bSTREAM_PROMPT \(\d+ chars\).*? -> |\bPROMPT \(\d+ chars\).*? -> ).*$"
)
CHUNK = re.compile(r"(?P<head>STREAM chunk \(\d+ bytes\): )'.*'$")
# Windows names the fired trigger alone, the replacement is never on the line.
FIRED_TRIGGER = re.compile(
    r"(?P<head>KL_LogHotstring: trigger=|Fire-log drain failed for trigger )"
    r"'(?P<trigger>.*?)'(?P<tail>(?: cat=|: ).*)$"
)
# One line each: the text between the head and the tail leaves the report.
WITHHELD = tuple(
    re.compile(pattern)
    for pattern in (
        # Windows: the typed character (older logs), the first tooltip row, the model's text.
        r"(?P<head>\b(?:KEEP|DISMISS): keystroke )'.*'(?P<tail> (?:ignored|typed) .*)$",
        r"(?P<head>\b(?:OnChar error|UIA wrap error) for char )'.*'(?P<tail>: .*)$",
        r"(?P<head>DBG calling TooltipShow: \d+ item\(s\), first=)'.*'(?P<tail>\.)$",
        r"(?P<head>Raw \(\d+c\): ).*(?P<tail>)$",
        # The selection the shortcut acted on: a path, a URL or any selected text.
        r"(?P<head>\b(?:Opening|Handed) the selected \w+ )'.*'(?P<tail>(?:…| to the shell\.).*)$",
        r"(?P<head>Registry navigation to )'.*'(?P<tail> did not .*)$",
        # Linux: every expansion's replacement, logged at TRACE (written by
        # default) without its trigger. To the end of the line: a replacement
        # may itself hold a quote or a line break.
        r"(?P<head>\binject\(\): bc=\d+ text=)'.*(?P<tail>)$",
        # Linux: the replacement refused by the injector, the typed symbol.
        r"(?P<head>\bCannot deliver )'.*'(?P<tail> (?:before|—) .*)$",
        r"(?P<head>selection window opened — typing )'.*'(?P<tail>\.)$",
        # Every driver: model and payload text is quoted in guillemets, and no
        # other log line uses them. To the end of the line: an unterminated quote
        # is a body that continues on the next ones.
        r"(?P<head>[^«]*)«.*(?P<tail>)$",
    )
)
# Where the typed text of a line may begin: the markers of the rules the drivers
# apply to their exported archive (log_export.toml). This script is copied and run
# on its own by the field collectors, so it spells them; the log export contract
# fails when a rule is missing here. A line that holds several records is read from
# the first of these, never in the order of the patterns. A marker no pattern above
# reads withholds the rest of its line.
MARKERS = (
    "STREAM_PROMPT (",
    "Auto-expand: ",
    "Terminator-expand: ",
    "Dictionary correction: ",
    "Dictionary completion: ",
    "Repeat feature: repeated '",
    "KL_LogHotstring: trigger=",
    "Fire-log drain failed for trigger ",
    "PROMPT (",
    "STREAM chunk (",
    "KEEP: keystroke ",
    "DISMISS: keystroke ",
    "OnChar error for char ",
    "UIA wrap error for char ",
    "DBG calling TooltipShow: ",
    "Raw (",
    "Opening the selected ",
    "Handed the selected ",
    "Registry navigation to ",
    "inject(): bc=",
    "Cannot deliver '",
    "selection window opened — typing ",
    "«",
    "Synthetic payload '",
    "[LLM] Synthetic ",
    "HSE.Dispatch detail: ",
    "ActivateHotstrings: committing '",
    "could not open '",
    "Could not open '",
    "The notice for '",
    "Hotstring '",
    "Applying prediction #",
    "RAW (",
    "STREAM_DONE (",
    "SSE line: ",
    "prédiction ignorée",
    "Opened the selected path '",
    "LLM bridge initialized (buffer: ",
    "MLX server: ",
    "MTPLX server [",
    "server_msg=",
    "' failed in ",
    "Backboard assistant creation failed: ",
    "Hotstring collisions: ",
    "Window '",
    "wmctrl -lp line ignored: ",
    "[notification] ",
    "# roll: last sent '",
    "Script shortcut key after '",
    "wrap key=",
    "Invalid active wrap pair for key ",
    "Typed value '",
    "Typed delay '",
    "Invalid idle delay '",
    "Invalid Backspace undo window '",
    "Invalid idle reset '",
    "Invalid Backspace restore window '",
    "set_mlx_port: invalid input '",
    "Delay input dialog: ",
    "Sticky delay input: ",
    "Simultaneous threshold input: ",
    "Opened the application '",
    "The application '",
    "Open application ",
    "open_app refused an invalid application '",
    "Terminal opened in '",
    "terminal could not be opened in '",
    "text file '",
    "new text files are taken in '",
)
MARKER = re.compile("|".join(map(re.escape, MARKERS)))
# What a serialized log tail puts between two records: the escaped line break, or
# the next record's timestamp.
JOINED = re.compile(r"\\n|\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}")
# The start of a record: a line without it continues the record before it.
RECORD_START = re.compile(r"^(?:\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}|=====)")


def bundled_outputs(folder):
    """Maps every bundled trigger, case-folded, to its replacements.

    Args:
        folder: The bundled hotstrings folder.

    Returns:
        A dict from folded trigger to the set of its folded outputs.
    """
    outputs = {}
    for path in sorted(folder.rglob("*.toml")):
        document = field_toml.load(path)
        for section, tables in document.items():
            if section.startswith("_") or not isinstance(tables, list):
                continue
            for table in tables:
                for trigger, fields in table.items():
                    if isinstance(fields, dict) and isinstance(fields.get("output"), str):
                        outputs.setdefault(trigger.lower(), set()).add(fields["output"].lower())
    return outputs


def scrub_record(line, outputs):
    """Returns one log line without the user's typed text.

    Args:
        line: One log line, without its line ending.
        outputs: The bundled_outputs map.

    Returns:
        A pair: the line, rewritten when it carries typed text, and whether it
        was a line whose body is withheld.
    """
    first = MARKER.search(line)
    if not first:
        return line, False
    if not JOINED.search(line, first.end()):
        kept = scrub_single(line, first.start(), outputs)
        if kept is not None:
            return kept, True
    # Several records on the line, or a spelling no pattern reads: nothing after
    # the marker can be told apart from typed text.
    return line[: first.end()] + "<text withheld>", True


def scrub_single(line, start, outputs):
    """Rewrites a line that holds one record, or returns None.

    Args:
        line: One log line, without its line ending.
        start: Where its marker begins.
        outputs: The bundled_outputs map.

    Returns:
        The line without its typed text, or None when no pattern reads the
        marker.
    """

    def found(pattern):
        match = pattern.search(line)
        # The guillemet pattern starts with the line and ends its head on the marker.
        if match and (match.start() == start or match.end("head") == start):
            return match
        return None

    match = found(EXPANSION)
    if match:
        trigger, repl = match.group("trigger"), match.group("repl")
        known = outputs.get(trigger.lower())
        shown = f"'{trigger}'" if known is not None else "<personal trigger>"
        source = "<bundled>" if known is not None and repl.lower() in known else "<personal>"
        return line[: match.start()] + f"{match.group('head')}{shown} → {source}."
    match = found(FIRED_TRIGGER)
    if match:
        trigger = match.group("trigger")
        shown = f"'{trigger}'" if trigger.lower() in outputs else "<personal trigger>"
        return line[: match.start()] + match.group("head") + shown + match.group("tail")
    for pattern in (PROMPT, CHUNK):
        match = found(pattern)
        if match:
            return line[: match.start()] + match.group("head") + "<text withheld>"
    for pattern in WITHHELD:
        match = found(pattern)
        if match:
            return (
                line[: match.start()]
                + match.group("head")
                + "<text withheld>"
                + match.group("tail")
            )
    return None


def scrub(lines, outputs):
    """Yields the lines of a log without the user's typed text.

    Args:
        lines: The log's lines, without their line endings.
        outputs: The bundled_outputs map.

    Yields:
        The lines to keep, rewritten when they carry typed text.
    """
    dropping = False
    for line in lines:
        if dropping and not RECORD_START.match(line):
            continue
        kept, dropping = scrub_record(line, outputs)
        yield kept


def main():
    """Copies the log scrubbed and returns the process exit status."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("source", type=pathlib.Path, help="the log to copy")
    parser.add_argument("target", type=pathlib.Path, help="where the scrubbed copy goes")
    parser.add_argument("bundled", type=pathlib.Path, help="the bundled hotstrings folder")
    arguments = parser.parse_args()
    outputs = bundled_outputs(arguments.bundled)
    # utf-8-sig: the Windows logger starts a new file with a BOM. A report is stored
    # with LF on every OS, whatever the log was written with.
    with arguments.source.open(encoding="utf-8-sig", errors="replace") as source:
        with arguments.target.open("w", encoding="utf-8", newline="\n") as target:
            for line in scrub((raw.rstrip("\n") for raw in source), outputs):
                target.write(line + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
