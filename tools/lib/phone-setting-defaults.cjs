// tools/lib/phone-setting-defaults.cjs

/**
 * ==============================================================================
 * MODULE: Phone Setting Defaults Scan
 * DESCRIPTION:
 * Finds the Android reads of a phone setting that type its default again in
 * Java (`prefs.getBoolean("caps", true)`) instead of reading the generated
 * constant (`Shared.Defaults.CAPS`), whose single source is the touch-keyboard
 * module's settings/pages.json. iOS reads the same defaults from that file at
 * run time, so a Java copy is the one way the two phones can drift.
 *
 * FEATURES & RATIONALE:
 * 1. Each literal default is compared with the source: a copy that disagrees
 *    is a bug today, not a style question.
 * 2. A setting read with two different literal defaults, shared or not, is
 *    listed too: the app then behaves differently depending on which screen
 *    read it first (« captures » was read as true and as false).
 * 3. Shared by tools/test/test-phone-setting-defaults.cjs (the gate) and
 *    tools/audit/shared-core-inventory.cjs (the measure).
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { rel } = require('./repo-paths.cjs');

const PAGES = path.posix.join(
	rel('packages'),
	'features',
	'touch-keyboard',
	'catalog',
	'common',
	'settings',
	'pages.json'
);
const ANDROID_SOURCES = path.posix.join(rel('ergoptia.android'), 'src');
/** The generated constants that hold the shared defaults (make-data.cjs). */
const GENERATED = /^Shared\.Defaults\.[A-Z0-9_]+$/;
/** A read of a stored setting with its default: getBoolean("id", default). */
const READ = /\.get(Boolean|Int|String|Float|Long)\(\s*"([A-Za-z][A-Za-z0-9_]*)"\s*,\s*([^)]*?)\)/g;

/** The rows of the shared pages that carry a default, by id. */
function sharedDefaults(root) {
	const { pages } = JSON.parse(fs.readFileSync(path.join(root, PAGES), 'utf8'));
	const rows = Object.values(pages).flatMap((sections) =>
		sections.flatMap(({ rows: list }) => list)
	);
	return new Map(rows.filter((row) => 'default' in row).map((row) => [row.id, row.default]));
}

/** A Java literal as a JSON value, or undefined when it is an expression. */
function literalValue(text) {
	if (text === 'true' || text === 'false') return text === 'true';
	if (/^-?\d+(\.\d+)?f?$/.test(text)) return Number(text.replace(/f$/, ''));
	if (/^"(?:[^"\\]|\\.)*"$/.test(text)) return JSON.parse(text);
	return undefined;
}

/**
 * The reads of one Java source.
 * @param {string} text The source.
 * @param {string} file Its repository path.
 * @param {Map<string, unknown>} defaults The shared defaults by id.
 * @returns {{literal: object[], constant: object[], mismatches: object[], values: Array<[string, string]>}}
 */
function readsIn(text, file, defaults) {
	const found = { literal: [], constant: [], mismatches: [], values: [] };
	for (const match of text.matchAll(READ)) {
		const [, , id, raw] = match;
		const written = raw.trim();
		const value = literalValue(written);
		const line = text.slice(0, match.index).split('\n').length;
		if (value === undefined) {
			// A hand Java constant (KeyboardView.SPACE) is one more copy of the default.
			if (defaults.has(id) && !GENERATED.test(written))
				found.constant.push({ file, line, id, expression: written });
			continue;
		}
		found.values.push([id, JSON.stringify(value)]);
		if (!defaults.has(id)) continue;
		const read = { file, line, id, literal: written };
		found.literal.push(read);
		if (defaults.get(id) !== value) found.mismatches.push({ ...read, source: defaults.get(id) });
	}
	return found;
}

/**
 * @param {string} root The repository root.
 * @returns {{shared_defaults: number, literal_reads: object[], constant_reads: object[], mismatches: object[], conflicting_ids: object[]}}
 */
function scan(root) {
	const defaults = sharedDefaults(root);
	const files = execFileSync('git', ['ls-files', '-z', '--', `${ANDROID_SOURCES}/*.java`], {
		cwd: root,
		encoding: 'utf8'
	})
		.split('\0')
		.filter(Boolean);
	const all = { literal: [], constant: [], mismatches: [] };
	const byId = new Map();
	for (const file of files) {
		const found = readsIn(fs.readFileSync(path.join(root, file), 'utf8'), file, defaults);
		all.literal.push(...found.literal);
		all.constant.push(...found.constant);
		all.mismatches.push(...found.mismatches);
		for (const [id, value] of found.values) {
			if (!byId.has(id)) byId.set(id, new Set());
			byId.get(id).add(value);
		}
	}
	const conflictingIds = [...byId]
		.filter(([, values]) => values.size > 1)
		.map(([id, values]) => ({ id, defaults: [...values].sort() }))
		.sort((left, right) => left.id.localeCompare(right.id));
	return {
		shared_defaults: defaults.size,
		literal_reads: all.literal,
		constant_reads: all.constant,
		mismatches: all.mismatches,
		conflicting_ids: conflictingIds
	};
}

module.exports = { GENERATED, PAGES, readsIn, scan, sharedDefaults };
