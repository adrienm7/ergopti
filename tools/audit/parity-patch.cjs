// tools/audit/parity-patch.cjs

/**
 * ==============================================================================
 * MODULE: Parity Census Patch Reader
 * DESCRIPTION:
 * Reads the rename-aware patch the parity census diffs a campaign's pin with,
 * and tells a structure move's path rewrites from changes of behaviour.
 * ==============================================================================
 */

'use strict';

/** True when a token reads as a path, include or dotted module name. */
function pathLike(token) {
	return /[/\\]/.test(token) || /^[a-z0-9_]+(?:\.[a-z0-9_]+){2,}$/.test(token);
}

/** A removed/added pair that differs only in path-like tokens. */
function pathOnlyPair(before, after) {
	const split = (line) => line.split(/["'`\s()[\],;=]+/).filter(Boolean);
	const a = split(before);
	const b = split(after);
	if (a.length !== b.length) return false;
	return a.every((token, index) => token === b[index] || (pathLike(token) && pathLike(b[index])));
}

/** What a line of a patch header says about its file. */
const HEADERS = {
	'rename from ': (file, rest) => (file.from = rest),
	'rename to ': (file, rest) => (file.to = rest),
	'new file mode': (file) => (file.added = true),
	'deleted file mode': (file) => (file.deleted = true)
};

function header(file, text) {
	const mark = Object.keys(HEADERS).find((start) => text.startsWith(start));
	if (mark) HEADERS[mark](file, text.slice(mark.length));
}

/**
 * Reads a rename-aware `-U0` patch, line by line, into, per file at the census
 * commit: its pin path, changed lines, behavioural lines and whether it is new.
 * The patch streams because the oldest pins produce hundreds of megabytes.
 */
function patchParser() {
	const files = [];
	let file = null;
	let removed = [];
	let added = [];
	let inHunk = false;
	const flush = () => {
		if (file === null || (removed.length === 0 && added.length === 0)) return;
		file.lines += removed.length + added.length;
		const mechanical =
			removed.length === added.length &&
			removed.every((line, index) => pathOnlyPair(line, added[index]));
		if (!mechanical) file.behaviour += removed.length + added.length;
		removed = [];
		added = [];
	};
	const line = (text) => {
		if (text.startsWith('diff --git ')) {
			flush();
			const match = /^diff --git (a\/.+) (b\/.+)$/.exec(text);
			if (!match) throw new Error(`unparsed patch header: ${text}`);
			file = {
				from: match[1].slice(2),
				to: match[2].slice(2),
				lines: 0,
				behaviour: 0,
				added: false,
				deleted: false
			};
			files.push(file);
			inHunk = false;
		} else if (text.startsWith('@@')) {
			flush();
			inHunk = true;
		} else if (!inHunk) header(file, text);
		else if (text.startsWith('-')) removed.push(text.slice(1));
		else if (text.startsWith('+')) added.push(text.slice(1));
	};
	const end = () => {
		flush();
		return files;
	};
	return { line, end };
}

module.exports = { patchParser, pathOnlyPair };
