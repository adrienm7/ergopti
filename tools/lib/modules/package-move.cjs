// tools/lib/modules/package-move.cjs

/**
 * ==============================================================================
 * MODULE: Package Move Plan
 * DESCRIPTION:
 * The decisions of the move-to-package command, on plain values: which
 * file goes where, which mounts serve the old places, and what the baselines and
 * the prose say of a moved file. Nothing here reads or writes the repository, so
 * test-move-to-package.cjs holds each rule on invented trees.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { globToRegExp } = require('../quality/literal-ratchet.cjs');

/**
 * Assigns every tracked file of the moved folders its place in the package.
 * @param {{from: string, to: string, only?: string[], except?: string[]}[]} moves
 *   The expanded rules, `to` relative to the package.
 * @param {string} dir The package folder.
 * @param {string[]} tracked Repository-relative tracked files.
 * @returns {{from: string, to: string}[]} One entry per file, sorted by source.
 * @throws {Error} When a rule takes nothing, or a file has no or two places.
 */
function assignFiles(moves, dir, tracked) {
	const targets = new Map();
	const owners = new Map();
	for (const move of moves) {
		const matches = (globs, rel) => globs.some((glob) => globToRegExp(glob).test(rel));
		let taken = 0;
		for (const file of tracked) {
			if (file !== move.from && !file.startsWith(`${move.from}/`)) continue;
			const rel = file.slice(move.from.length + 1);
			if (move.only && !matches(move.only, rel)) continue;
			if (move.except && matches(move.except, rel)) continue;
			if (targets.has(file)) throw new Error(`${file}: taken by two move rules.`);
			const to = [dir, move.to, rel].filter(Boolean).join('/');
			if (owners.has(to)) throw new Error(`${file} and ${owners.get(to)} both land on ${to}.`);
			targets.set(file, to);
			owners.set(to, file);
			taken++;
		}
		if (!taken) throw new Error(`the move of ${move.from} takes no tracked file.`);
	}
	for (const file of tracked)
		if (!targets.has(file) && moves.some((move) => file.startsWith(`${move.from}/`)))
			throw new Error(`${file}: no move rule takes it.`);
	return [...targets]
		.map(([from, to]) => ({ from, to }))
		.sort((a, b) => (a.from < b.from ? -1 : 1));
}

/**
 * Offers a new module in the contributor's issue form, whose list is sorted.
 * @param {string} text The form.
 * @param {string} name The module's name.
 * @returns {string} The new text.
 * @throws {Error} When the form has no list of modules.
 */
function offerModule(text, name) {
	const list = /(label: Module\n(?:.*\n)*?( +)options:\n)((?:\2 +- .*\n)+)/;
	if (!list.test(text)) throw new Error('the contributor form lists no module.');
	return text.replace(list, (_, head, indent, options) => {
		const names = options.match(/(?<=- ).*/g);
		const sorted = [...new Set([...names, name])].sort();
		return head + sorted.map((option) => `${indent}  - ${option}\n`).join('');
	});
}

/** A data file the register of formats covers: any catalogue file but a package's own. */
const isCatalogData = (file) =>
	/\/catalog\/.*\.(?:json|toml)$/.test(file) &&
	!/\/catalog\/(?:module|package|competitors(?:\.\w+)?)\.json$/.test(file);
/** The fields a file may carry its version in, by habit of the older formats. */
const VERSION_FIELDS = Object.freeze(['schema_version', 'schema', 'version']);

/**
 * Enters the data files a move brings into a catalogue in the register of formats.
 * @param {{formats: object[]}} register manifest/formats.json.
 * @param {{to: string}[]} files The file moves.
 * @param {{id: string, dir: string, formats?: Record<string, object>}} move The move; its
 *   `formats` adds fields, such as `data_keys`, to a file named from the package.
 * @param {(file: string) => object} read Parses one moved file.
 * @returns {object | null} The new register, or null when the move brings no such file.
 */
function registerFormats(register, files, { id, dir, formats = {} }, read) {
	const entries = files
		.map(({ to }) => to)
		.filter((file) => isCatalogData(file) && file.startsWith(`${dir}/`))
		.map((file) => {
			const inside = file.slice(dir.length + 1);
			const document = read(file);
			const field = VERSION_FIELDS.find((name) => Number.isInteger(document[name]));
			const stem = path.posix.basename(file).replace(/\.\w+$/, '');
			return {
				id: `${path.posix.basename(dir)}-${stem}`.replaceAll('_', '-'),
				files: [`{${id}}/${inside}`],
				version: field ? document[field] : 1,
				...(field ? { field } : {}),
				...formats[inside]
			};
		});
	if (!entries.length) return null;
	const all = [...register.formats, ...entries].sort((a, b) => (a.id < b.id ? -1 : 1));
	return { ...register, formats: all };
}

/**
 * Refuses to move a generated file as a hand-written one: its generator would go on
 * writing the old place, which the mount also writes.
 * @param {{from: string}[]} files The planned file moves.
 * @param {string[]} moved The files a `generated` rule took.
 * @param {string[]} outputs Every output of the generators.
 * @returns {void}
 * @throws {Error} When such a file needs a `generated` rule.
 */
function refuseWritten(files, moved, outputs) {
	const written = files.map(({ from }) => from).filter((file) => outputs.includes(file));
	const plain = written.filter((file) => !moved.includes(file));
	if (plain.length)
		throw new Error(`a generator writes ${plain.join(', ')}: use a generated rule.`);
}

/**
 * Refuses a moved folder whose new place also receives files from elsewhere: its
 * mount copies the whole folder, so they would appear in the old one.
 * @param {{from: string, to: string}[]} moves The expanded rules.
 * @param {string} dir The package folder.
 * @param {{from: string, to: string}[]} files The planned file moves.
 * @returns {void}
 * @throws {Error} When a mount would hold a file its folder never had.
 */
function refuseStrangers(moves, dir, files) {
	for (const { from, to } of moves.filter((move) => !move.generated)) {
		const root = `${dir}/${to}/`;
		const stranger = files.find(
			(file) => file.to.startsWith(root) && file.from !== `${from}/${file.to.slice(root.length)}`
		);
		if (stranger)
			throw new Error(`${stranger.from} would also be served in ${from}: move it beside.`);
	}
}

/**
 * The mounts that serve the old folders: one per moved folder, the parts of a
 * split folder merged in rule order.
 * @param {{from: string, to: string, generated?: boolean, files?: string[]}[]} moves
 *   The rules as written (templates kept); a generated one with the files it took,
 *   relative to it.
 * @param {string} id The package's path id.
 * @returns {{to: string, from: string[], generated?: boolean}[]} Manifest entries.
 */
function mountsOf(moves, id) {
	const mounts = new Map();
	for (const { from, to } of moves.filter((move) => !move.generated)) {
		if (!mounts.has(from)) mounts.set(from, []);
		mounts.get(from).push(`{${id}}/${to}`);
	}
	const written = moves
		.filter((move) => move.generated)
		.flatMap(({ from, to, files }) =>
			files.map((file) => ({
				to: [from, file].filter(Boolean).join('/'),
				from: [[`{${id}}/${to}`, file].filter(Boolean).join('/')],
				generated: true
			}))
		);
	return [...[...mounts].map(([to, from]) => ({ to, from })), ...written];
}

/**
 * The files one rule took, relative to it.
 * @param {{from: string, to: string}} rule An expanded rule.
 * @param {string} dir The package folder.
 * @param {{from: string, to: string}[]} files The planned file moves.
 * @returns {string[]} The relative paths; '' for a rule that names one file.
 */
function takenBy(rule, dir, files) {
	return files
		.filter(({ from }) => from === rule.from || from.startsWith(`${rule.from}/`))
		.map(({ from, to }) => ({ rel: from.slice(rule.from.length + 1), to }))
		.filter(({ rel, to }) => to === [dir, rule.to, rel].filter(Boolean).join('/'))
		.map(({ rel }) => rel);
}

/**
 * Adds the new mounts to the mount block of .prettierignore: a copy is
 * formatted at its package source, and reformatting it would make it drift.
 * @param {string} text The ignore file.
 * @param {string[]} mounts The mounted folders, each ending with « / », and files.
 * @param {string} appDir The app folder, left out of an entry.
 * @returns {string} The new text.
 * @throws {Error} When the file lost its mount block.
 */
function ignoreMounts(text, mounts, appDir) {
	const lines = text.split('\n');
	const start = lines.findIndex((line) => line.startsWith('# Package mounts'));
	if (start === -1) throw new Error('.prettierignore: no « # Package mounts » block.');
	let end = start;
	while (lines[end]?.startsWith('#')) end++;
	while (lines[end]?.startsWith('**/')) end++;
	const entries = mounts.map((mount) => `**/${mount.slice(appDir.length + 1)}`);
	lines.splice(end, 0, ...entries.filter((entry) => !lines.includes(entry)));
	return lines.join('\n');
}

/**
 * Points prose at the package: every moved file, and every moved folder that
 * was not split, named by its full path or from its app folder (`_shared/…`,
 * `windows/…`), as the READMEs and the memory write them.
 * @param {string} text A Markdown text.
 * @param {{from: string, to: string}[]} files The file moves.
 * @param {{from: string, to: string}[]} folders The whole-folder moves.
 * @param {string} appDir The app folder the short form starts from.
 * @returns {string} The rewritten text.
 */
function rewriteProse(text, files, folders, appDir) {
	const map = new Map();
	for (const { from, to } of [...folders, ...files]) {
		map.set(from, to);
		if (from.startsWith(`${appDir}/`)) map.set(from.slice(appDir.length + 1), to);
	}
	const names = [...map.keys()].filter((name) => text.includes(name));
	if (!names.length) return text;
	names.sort((a, b) => b.length - a.length);
	const alternatives = names.map((s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|');
	// Whole paths only: neither the tail of a longer path nor the head of a longer name.
	const pattern = new RegExp(`(?<![\\w@$.\\-/\\\\])(?:${alternatives})(?![\\w-]|\\.\\w)`, 'g');
	return text.replace(pattern, (name) => map.get(name));
}

/**
 * Points the relative links of a moved page at the web: the page is read both in
 * the package and in the application's copy, and no relative link leads out of both.
 * @param {string} text A Markdown text.
 * @param {string} from The page's old place.
 * @param {string} to Its new place.
 * @param {(file: string) => boolean} holds Whether the moved tree holds a path.
 * @param {string} web The address a repository path is appended to.
 * @returns {string} The new text.
 */
function repointLinks(text, from, to, holds, web) {
	const at = (page, target) => path.posix.join(path.posix.dirname(page), target);
	return text.replace(/(\]\()([^)\s#:]+)((?:#[^)\s]*)?\))/g, (link, open, target, end) =>
		target.startsWith('/') || holds(at(to, target)) || !holds(at(from, target))
			? link
			: `${open}${web}${at(from, target)}${end}`
	);
}

/**
 * Repoints a list that names whole files in quotes, a manifest for instance.
 * @param {string} text The list.
 * @param {Map<string, string>} moved Old path to new path.
 * @returns {string} The new text.
 */
function repointQuoted(text, moved) {
	return text.replace(/"([^"\n]+)"/g, (quoted, name) =>
		moved.has(name) ? `"${moved.get(name)}"` : quoted
	);
}

/**
 * Gives moved files their counts in a ratchet baseline: every table keyed by
 * path, at any depth, since a baseline may hold one table per rule.
 * @param {object} body A baseline.
 * @param {Map<string, string>} moved Old path to new path.
 * @returns {object | null} The new baseline, or null when no key moved.
 */
function rekey(body, moved) {
	let changed = false;
	const visit = (value) => {
		if (value === null || typeof value !== 'object' || Array.isArray(value)) return value;
		const keys = Object.keys(value);
		const entries = keys.map((key) => [moved.get(key) ?? key, visit(value[key])]);
		if (!keys.some((key) => moved.has(key))) return Object.fromEntries(entries);
		changed = true;
		const sorted = keys.every((key, index) => !index || keys[index - 1] < key);
		if (sorted) entries.sort(([a], [b]) => (a < b ? -1 : 1));
		return Object.fromEntries(entries);
	};
	const next = visit(body);
	return changed ? next : null;
}

/**
 * Refuses a tracked file that Git ignores: a mount skips what Git ignores, so
 * the application would lose it without a word.
 * @param {string[]} ignored The tracked files an ignore rule matches.
 * @param {{from: string}[]} files The planned file moves.
 * @returns {void}
 * @throws {Error} When a moved file is ignored.
 */
function refuseIgnored(ignored, files) {
	const lost = files.map(({ from }) => from).filter((file) => ignored.includes(file));
	if (lost.length)
		throw new Error(`tracked but ignored, so no mount would hold it: ${lost.join(', ')}.`);
}

/**
 * The tracked files that no mount writes.
 * @param {string[]} tracked Repository-relative tracked files.
 * @param {string[]} mounts The mounted folders and files.
 * @returns {string[]} The files a move may take.
 */
function withoutMounted(tracked, mounts) {
	return tracked.filter(
		(file) => !mounts.some((mount) => file === mount || file.startsWith(`${mount}/`))
	);
}

/**
 * Declares a module no user chooses, which has no comparison file.
 * @param {string} text The source of the competitors library.
 * @param {string} name The module's name.
 * @param {string} reason Why nothing compares with it.
 * @returns {string} The text with the entry first in the list.
 * @throws {Error} When the file lost its list.
 */
function declareInternal(text, name, reason) {
	const head = 'const INTERNAL_MODULES = Object.freeze({\n';
	if (!text.includes(head)) throw new Error('competitors.cjs: no INTERNAL_MODULES list.');
	const entry = `\t${JSON.stringify(name).replaceAll('"', "'")}: ${JSON.stringify(reason)},\n`;
	return text.replace(head, () => head + entry);
}

/**
 * Applies the prepared replacements to one file that stays: text, not a patch, so
 * they still hold once a branch has moved the lines around them.
 * @param {string} text The file.
 * @param {[string, string][]} replace The old and new texts; every place counts.
 * @param {string} file Its name, for the error.
 * @returns {string} The new text.
 * @throws {Error} When an old text is gone.
 */
function editText(text, replace, file) {
	return replace.reduce((current, [from, to]) => {
		if (!current.includes(from)) throw new Error(`${file}: « ${from} » is not there any more.`);
		return current.replaceAll(from, () => to);
	}, text);
}

module.exports = Object.freeze({
	declareInternal,
	editText,
	assignFiles,
	mountsOf,
	takenBy,
	ignoreMounts,
	rewriteProse,
	repointLinks,
	repointQuoted,
	rekey,
	refuseIgnored,
	refuseStrangers,
	refuseWritten,
	offerModule,
	registerFormats,
	withoutMounted
});
