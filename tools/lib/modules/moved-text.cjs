// tools/lib/modules/moved-text.cjs

/**
 * ==============================================================================
 * MODULE: Text Of A Folder Move
 * DESCRIPTION:
 * How a folder move reads the text of a file: the parts it may rewrite, and the paths a
 * source joins to the root it found. Nothing here reads or writes the repository.
 *
 * FEATURES & RATIONALE:
 * 1. A line that pins a past path keeps naming it, whichever tool rewrites the file:
 *    the marker belongs to the text, not to one mover.
 * 2. A path joined to the root is spelled after a slash, which the plain rewrite must
 *    leave alone, since an address of a page looks the same.
 * ==============================================================================
 */

'use strict';

// A line that pins a past path (a historical hash pin, the old side of an
// inverse table) must keep naming it. Its marker is the line's whole trailing
// comment (#, //, -- or ;), so prose that quotes the marker is no marker.
const HISTORY_MARK = /(?:#|\/\/|--|;)\s*move-folder: history(-begin|-end)?\s*$/;

/**
 * Applies a rewrite to every part of a file outside its history markers: a
 * marked line, and every line from a begin marker to its end marker, stay
 * exactly as written.
 * @param {string} text File content.
 * @param {(part: string) => string} rewrite The path rewrite.
 * @param {string} file Its path, for the refusal of an unbalanced block.
 * @returns {string}
 */
function outsideHistory(text, rewrite, file) {
	const lines = text.split('\n');
	if (!lines.some((line) => HISTORY_MARK.test(line))) return rewrite(text);
	const out = [];
	let pending = [];
	let open = 0;
	const flush = () => {
		if (pending.length) out.push(rewrite(pending.join('\n')));
		pending = [];
	};
	for (const [index, line] of lines.entries()) {
		const mark = HISTORY_MARK.exec(line);
		const kind = mark ? mark[1] || 'line' : null;
		if (kind === '-begin') {
			if (open) throw new Error(`${file}:${index + 1}: a history block opens inside another.`);
			open = index + 1;
		} else if (kind === '-end') {
			if (!open) throw new Error(`${file}:${index + 1}: a history block closes without opening.`);
			open = 0;
		} else if (!open && !kind) {
			pending.push(line);
			continue;
		}
		flush();
		out.push(line);
	}
	if (open) throw new Error(`${file}:${open}: a history block is never closed.`);
	flush();
	return out.join('\n');
}

/**
 * Rewrites the paths a source joins to the root it found: root .. "/apps/x",
 * "$ROOT/apps/x", "${root}/apps/x", a line of .gitignore, a pattern that ends at the
 * root, and the same with backslashes. Only for paths of two segments and more, since
 * "/docs" alone is as often an address as a folder.
 * @param {string} text
 * @param {{from: string, to: string}[]} moves
 * @returns {string}
 */
function rewriteJoined(text, moves) {
	const sorted = moves
		.filter(({ from }) => from.includes('/'))
		.sort((a, b) => b.from.length - a.from.length);
	if (!sorted.length) return text;
	const esc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
	const map = new Map(sorted.map(({ from, to }) => [from, to]));
	const slashed = sorted.map(({ from }) => esc(from)).join('|');
	const joined = new RegExp(
		`(?<=(?:["'\`})]|\\$\\w+|^)/)(?:${slashed})(?=[/'"\`\\s,;:)\\]#*]|$)`,
		'gm'
	);
	const backslashed = sorted.map(({ from }) => from.split('/').map(esc).join('\\k<sep>')).join('|');
	const first = [...new Set(sorted.map(({ from }) => esc(from.split('/')[0])))].join('|');
	const windows = new RegExp(
		`(?<![\\w.-])(?=(?:${first})(?<sep>\\\\{1,2})\\w)(?:${backslashed})(?![\\w.-])`,
		'g'
	);
	return text
		.replace(joined, (path_) => map.get(path_))
		.replace(windows, (path_, sep) => map.get(path_.replaceAll(sep, '/')).replaceAll('/', sep));
}

module.exports = { outsideHistory, rewriteJoined };
