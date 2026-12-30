// src/strace_reads.cjs

/**
 * ==============================================================================
 * MODULE: Files A Trace Read
 * DESCRIPTION:
 * Reads what strace wrote about a check and its children: the repository files any
 * program opened for reading.
 *
 * FEATURES & RATIONALE:
 * 1. strace sees every program, whatever its language; it exists on Linux alone.
 * 2. A program that copies or lists files says nothing of what the check looks at.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');

// Programs that open files without looking at them for the check.
const COPIES = new Set(['cp', 'tar', 'rsync', 'install', 'git']);

/** A path as strace prints it: each byte of an accented letter is an octal escape. */
const unescaped = (text) =>
	Buffer.from(
		text.replace(/\\([0-7]{1,3})/g, (_, octal) => String.fromCharCode(parseInt(octal, 8))),
		'latin1'
	).toString('utf8');

/**
 * The repository files a trace read. strace names the file behind each descriptor,
 * so a path relative to any folder is already complete. A program that only copies
 * or lists files says nothing of what the check looks at.
 * @param {Iterable<string>|AsyncIterable<string>} trace Lines of strace -f -y; one of
 *   them all can pass the longest string Node holds.
 * @param {string[]} roots Folders that hold the repository's files.
 * @returns {Promise<string[]>} Repository-relative paths.
 */
async function filesRead(trace, roots) {
	const copying = new Map();
	const unfinished = new Map();
	const files = new Set();
	for await (const line of trace) {
		const [, pid, text] = /^(\d+) +(.*)$/.exec(line) ?? [];
		if (!text) continue;
		// A call another process interrupts is printed in two lines.
		const cut = text.indexOf(' <unfinished ...>');
		if (cut !== -1) {
			unfinished.set(pid, text.slice(0, cut));
			continue;
		}
		const call = text.replace(/^<\.\.\. \w+ resumed>/, () => unfinished.get(pid) ?? '');
		const started = /^execve\("([^"]+)", \[(.*?)\]/.exec(call);
		if (started) {
			const program = path.basename(started[1]);
			copying.set(
				pid,
				COPIES.has(program) && !(program === 'git' && started[2].includes('"grep"'))
			);
			continue;
		}
		const opened = /O_RDONLY.*= \d+<([^>]+)>$/.exec(call);
		if (!opened || call.includes('O_DIRECTORY') || copying.get(pid)) continue;
		const root = roots.find((folder) => opened[1].startsWith(`${folder}/`));
		if (root) files.add(unescaped(opened[1].slice(root.length + 1)));
	}
	return [...files];
}

module.exports = { filesRead };
