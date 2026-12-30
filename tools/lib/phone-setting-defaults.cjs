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
 * 3. Shared by the gate (test-phone-setting-defaults.cjs) and the measure
 *    (shared-core-inventory.cjs).
 * 4. A read names its setting in three ways, all followed: its id, a constant
 *    that holds it, here or in another class (`Aims.ON`), and an id with the
 *    mode of the keyboard after it (`"width" + mode.key`). The helpers that
 *    draw a setting (`ui.toggle(…, "caps", …)`) pass its default as well.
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
/** What reads a stored setting: where its arguments begin. */
const READ = /\.get(?:Boolean|Int|String|Float|Long)\(/g;
/** The helpers of the settings pages that read one: the rank of its id, then of its default. */
const HELPER = /\bui\.(toggle|slider|choice)\(/g;
const HELPER_ARGUMENTS = { toggle: [2, 3], slider: [2, 3], choice: [2, 5] };
const CONSTANT_NAME = '[A-Z][A-Z0-9_]*';
/** A color of the palette being made, « p.back ». */
const BORROWED = /^p\.[a-z]\w*$/;

/**
 * Every setting of the shared pages that has a default, by id: `default`, `perMode` for one per keyboard, `follows`,
 * the setting whose value it has until it gets its own, and `borrows` for a color that has none of its own by default.
 */
function sharedDefaults(root) {
	const { pages, stored } = JSON.parse(fs.readFileSync(path.join(root, PAGES), 'utf8'));
	const rows = Object.values(pages).flatMap((sections) =>
		sections.flatMap(({ rows: list }) => list)
	);
	return new Map(
		[...rows, ...stored]
			.filter((row) => 'default' in row)
			.map((row) => [
				row.id,
				{
					default: row.default,
					perMode: row.perMode === true,
					follows: row.follows,
					borrows: row.type === 'color' && row.default === ''
				}
			])
	);
}

/** The name make-data.cjs gives the constant of a setting. */
const constantOf = (id) =>
	`Shared.Defaults.${id.replace(/([a-z0-9])([A-Z])/g, '$1_$2').toUpperCase()}`;

/** Whether a default is the generated one; for a setting that follows another, only a read of that one, with its own. */
function isGenerated(written, id, { type, names, defaults }) {
	const { follows, borrows } = defaults.get(id);
	// Nothing to copy: another color of the same palette stands in, never one typed there.
	if (borrows) return BORROWED.test(written);
	if (!follows) return written === constantOf(id);
	const reads = [...argumentsOfReads(written)];
	return (
		reads.length === 1 &&
		settingOf(reads[0].key, { type, names, defaults }) === follows &&
		reads[0].written === constantOf(follows)
	);
}

/** A Java source with its comments blanked: every line and every place stays where it was. */
const withoutComments = (text) =>
	text.replace(/"(?:[^"\\\n]|\\.)*"|\/\*[\s\S]*?\*\/|\/\/.*/g, (found) =>
		found.startsWith('"') ? found : found.replace(/[^\n]/g, ' ')
	);

/** The arguments of a call, from the place after its parenthesis. */
function argumentsAt(text, start) {
	const list = [];
	let depth = 0;
	let from = start;
	for (const { 0: found, index } of text
		.slice(start)
		.matchAll(/"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|[()[\]{},]/g)) {
		const at = start + index;
		if ('([{'.includes(found)) depth++;
		else if (depth > 0 && ')]}'.includes(found)) depth--;
		else if (depth === 0 && (found === ',' || found === ')')) {
			list.push(text.slice(from, at).trim());
			if (found === ')') return list;
			from = at + 1;
		}
	}
	return list;
}

/**
 * The texts that the constants of each class hold: `Aims.ON` is « aims ».
 * @param {Record<string, string>} sources The Java sources, by class.
 * @returns {Map<string, string>}
 */
function constantsIn(sources) {
	const names = new Map();
	for (const [type, source] of Object.entries(sources))
		for (const [, list] of withoutComments(source).matchAll(/static final String\s+([^;]*);/g))
			for (const [, name, text] of list.matchAll(
				new RegExp(`(?:^|,)\\s*(${CONSTANT_NAME})\\s*=\\s*"([^"]*)"(?=\\s*(?:,|$))`, 'g')
			))
				names.set(`${type}.${name}`, text);
	return names;
}

/** The setting an argument names, or undefined: an id, a constant, or either with the mode after it. */
function settingOf(argument, { type, names, defaults }) {
	const [, text, owner, name, more] =
		new RegExp(`^(?:"([^"]*)"|(?:(\\w+)\\.)?(${CONSTANT_NAME}))(\\s*\\+)?`).exec(argument) ?? [];
	const id = text ?? names.get(`${owner ?? type}.${name}`);
	if (id === undefined) return undefined;
	const alone = !more && /^(?:"[^"]*"|[\w.]+)$/.test(argument);
	return alone || (more && defaults.get(id)?.perMode) ? id : undefined;
}

/** A Java literal as a JSON value, or undefined when it is an expression. */
function literalValue(text) {
	if (text === 'true' || text === 'false') return text === 'true';
	if (/^-?\d+(\.\d+)?f?$/.test(text)) return Number(text.replace(/f$/, ''));
	if (/^"(?:[^"\\]|\\.)*"$/.test(text)) return JSON.parse(text);
	return undefined;
}

/** Every read of a source: the argument that names the setting, the one that is its default, and its line. */
function* argumentsOfReads(code) {
	const lineAt = (index) => code.slice(0, index).split('\n').length;
	for (const { 0: call, index } of code.matchAll(READ)) {
		const list = argumentsAt(code, index + call.length);
		if (list.length === 2) yield { key: list[0], written: list[1], line: lineAt(index) };
	}
	for (const { 0: call, 1: helper, index } of code.matchAll(HELPER)) {
		const list = argumentsAt(code, index + call.length);
		const [key, usual] = HELPER_ARGUMENTS[helper].map((rank) => list[rank]);
		if (usual !== undefined) yield { key, written: usual, line: lineAt(index) };
	}
}

/**
 * The reads of one Java source.
 * @param {string} text The source.
 * @param {string} file Its repository path.
 * @param {Map<string, {default: unknown, perMode?: boolean, follows?: string}>} defaults The shared defaults by id.
 * @param {Map<string, string>} [names] The texts of the constants, by « Class.NAME ».
 * @returns {{literal: object[], constant: object[], mismatches: object[], values: Array<[string, string]>, generated: number}}
 */
function readsIn(text, file, defaults, names = new Map()) {
	const found = { literal: [], constant: [], mismatches: [], values: [], generated: 0 };
	const type = path.posix.basename(file, '.java');
	for (const { key, written, line } of argumentsOfReads(withoutComments(text))) {
		const id = settingOf(key, { type, names, defaults });
		if (id === undefined) continue;
		const value = literalValue(written);
		if (value === undefined) {
			if (!defaults.has(id)) continue;
			if (isGenerated(written, id, { type, names, defaults })) found.generated++;
			// The generated constant of another setting is as wrong as a hand one (KeyboardView.SPACE).
			else found.constant.push({ file, line, id, expression: written });
			continue;
		}
		found.values.push([id, JSON.stringify(value)]);
		if (!defaults.has(id)) continue;
		const read = { file, line, id, literal: written };
		found.literal.push(read);
		const source = defaults.get(id).default;
		if (source !== value) found.mismatches.push({ ...read, source });
	}
	return found;
}

/**
 * @param {string} root The repository root.
 * @returns {{shared_defaults: number, literal_reads: object[], constant_reads: object[], generated_reads: number, mismatches: object[], conflicting_ids: object[]}}
 */
function scan(root) {
	const defaults = sharedDefaults(root);
	const files = execFileSync('git', ['ls-files', '-z', '--', `${ANDROID_SOURCES}/*.java`], {
		cwd: root,
		encoding: 'utf8'
	})
		.split('\0')
		.filter(Boolean);
	const sources = Object.fromEntries(
		files.map((file) => [file, fs.readFileSync(path.join(root, file), 'utf8')])
	);
	const names = constantsIn(
		Object.fromEntries(
			Object.entries(sources).map(([file, text]) => [path.posix.basename(file, '.java'), text])
		)
	);
	const all = { literal: [], constant: [], mismatches: [], generated: 0 };
	const byId = new Map();
	for (const file of files) {
		const found = readsIn(sources[file], file, defaults, names);
		all.generated += found.generated;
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
		generated_reads: all.generated,
		mismatches: all.mismatches,
		conflicting_ids: conflictingIds
	};
}

module.exports = { ANDROID_SOURCES, constantsIn, readsIn, scan };
