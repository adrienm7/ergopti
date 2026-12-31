#!/usr/bin/env python3
# tools/diagnostics/updates/application_logs.py
"""Read what a running application logs, while it adds and removes its files.

An update proof polls the logs of the application it updates, whose updater deletes
its own folder, logs included, once it is done: a file listed a moment ago may be gone.
"""

import os
from pathlib import Path


def read_logs(folder):
    """Return the text of every log under a folder, oldest first, without those now gone."""
    logs = []
    # os.walk passes over a folder that goes away while it is listed.
    for parent, _, names in os.walk(folder):
        for name in names:
            if name.endswith(".log"):
                try:
                    log = Path(parent, name)
                    logs.append((log.stat().st_mtime, log.read_text("utf-8", "replace")))
                except FileNotFoundError:
                    continue
    return "\n".join(text for _, text in sorted(logs, key=lambda log: log[0]))
