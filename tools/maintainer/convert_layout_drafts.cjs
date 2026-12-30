// tools/maintainer/convert_layout_drafts.cjs

/**
 * ==============================================================================
 * MODULE: Layout Drafts Converter
 * DESCRIPTION:
 * Writes every Optimot and Optim7 draft as a .keylayout, with drafts.json for
 * what a .keylayout cannot hold, from the KLAnext files the repository held
 * until the commit SOURCES names.
 *
 * FEATURES & RATIONALE:
 * 1. No converter of its own: the analyzer reads KLAnext's files
 *    (layout_formats.js) and the layout source compiler writes the .keylayout,
 *    as the editor does.
 * 2. Nothing is lost silently: the written file is read back with keyviz, and
 *    each key that does not come back whole goes to drafts.json.
 * 3. The sources left the tree once converted, so they are read from Git.
 *
 * USAGE:
 *   node {tools}/maintainer/convert_layout_drafts.cjs          write the drafts
 *   node {tools}/maintainer/convert_layout_drafts.cjs --check  compare every key and layer with Git
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { loadLayoutSource } = require('../lib/layouts/layout-source.cjs');
const drafts = require('../lib/layouts/layout_drafts.cjs');

/** The folder of the sources, in the commits that hold them. */
const FOLDER = 'packages/layout/layouts/docs/history/0_old';
const TRANSCRIPTION = 'optimot_transcription.json';
/** KLAnext's boards by the name the drafts' files give them. */
const BOARDS = Object.freeze({ ergodox: 'ergodox', european: 'iso' });
/** « Optim7 v26 (PROBLÈME) - Déplacement… » : the version, a warning, then what changed. */
const NAME = /^Optim7(?:\.iso)? v(\d+)(?: \((.+)\))?(?: - (.+))?$/;
/** The drafts whose name has no version, or shares it with another. */
const NAMED_APART = Object.freeze({
	'Optim7.iso v26 - Mieux adapté': 'optim7_iso_v26_better_suited',
	optim7: 'optim7_iso_unnumbered',
	'optim7 full': 'optim7_iso_unnumbered_full'
});
/**
 * Keys a picture of a version shows otherwise than its file, so the picture was
 * taken at another moment: KLAnext's number, then the key as drawn.
 */
const PICTURED = Object.freeze({
	optim7_iso_v36: { 17: 'o O <enter>', 59: '<meta>' }
});

const git = (...args) =>
	execFileSync('git', args, { cwd: REPO_ROOT, encoding: 'utf8', maxBuffer: 1 << 26 });

/**
 * The last commit that holds the sources: the one before their removal, found by
 * the removal itself, since a rebase gives every commit another name.
 * @returns {string} A Git revision.
 */
function sourceRevision() {
	const removal = git(
		'log',
		'-1',
		'--format=%H',
		'--diff-filter=D',
		'--',
		`${FOLDER}/${TRANSCRIPTION}`
	);
	return removal.trim() ? `${removal.trim()}^` : 'HEAD';
}

/**
 * Every source, in the order of its series.
 * @returns {{id: string, source: object, version: number|null, note?: string, warning?: string}[]}
 */
function readSources() {
	const revision = sourceRevision();
	const show = (file) => JSON.parse(git('show', `${revision}:${FOLDER}/${file}`));
	const optimot = Object.entries(show(TRANSCRIPTION)).map(([version, source]) => ({
		id: `optimot_ergodox_${version}`,
		source,
		version: Number(version.slice(1)),
		transcribed: true
	}));
	const files = git(
		'-c',
		'core.quotepath=off',
		'ls-tree',
		'-r',
		'--name-only',
		revision,
		`${FOLDER}/`
	)
		.split('\n')
		.map((file) => file.slice(FOLDER.length + 1))
		.filter((file) => file.includes('/') && file.endsWith('.json'));
	const optim7 = files.map((file) => {
		const source = show(file);
		const name = path.basename(file, '.json').normalize('NFC');
		const [, version, warning, note] = NAME.exec(name) ?? [];
		const board = BOARDS[source.keyboardType];
		return {
			id: NAMED_APART[name] ?? `optim7_${board}_v${version}`,
			source,
			version: version === undefined ? null : Number(version),
			note,
			warning
		};
	});
	const place = ({ id, source, version }) => [
		source.keyboardType === 'ergodox' ? 0 : 1,
		version ?? Infinity,
		id.length
	];
	optim7.sort((a, b) => {
		const [first, second] = [place(a), place(b)];
		const at = first.findIndex((value, i) => value !== second[i]);
		return at < 0 ? 0 : first[at] - second[at];
	});
	return [...optimot, ...optim7];
}

/** The .keylayout of a source: the keys that have a macOS code, on their four layers. */
function keylayoutOf(id, source, compiler, codes) {
	const { layout } = drafts.formats.fromKla(source);
	const held = new Map(drafts.heldKeys(source.keyboardType, codes).map(([n, code]) => [code, n]));
	const rows = Object.fromEntries(Object.entries(layout.rows).filter(([code]) => held.has(code)));
	const document = drafts.formats.toSource({ ...layout, id, name: source.label, rows });
	const [file] = compiler.exportMacos(JSON.parse(JSON.stringify(document)), 'iso').files;
	return file.text.replace(
		/<!-- Generated by [^>]*-->/,
		'<!-- Written by tools/maintainer/convert_layout_drafts.cjs; drafts.json holds the rest. -->'
	);
}

/** The keys a written .keylayout does not give back whole, as drafts.json writes them. */
function missingKeys(text, { board, cells }, reader) {
	const back = drafts.keylayoutCells(reader.read(text), board, cells.length, reader.codes);
	return Object.fromEntries(
		cells
			.map((row, number) => [number, row])
			.filter(([number, row]) => JSON.stringify(row) !== JSON.stringify(back[number]))
			.map(([number, row]) => [number, drafts.writeKey(row)])
	);
}

/** Keeps a list many sources share once, under the first free name. */
function shared(lists, name, value) {
	const text = JSON.stringify(value);
	const known = Object.keys(lists).find((id) => JSON.stringify(lists[id]) === text);
	if (known) return known;
	const id = Object.hasOwn(lists, name) ? `${name}_by_optimot` : name;
	assert.ok(!Object.hasOwn(lists, id), `${id} is taken`);
	lists[id] = value;
	return id;
}

/** Writes every draft and drafts.json. */
async function write() {
	const reader = await drafts.loadReader();
	const compiler = loadLayoutSource();
	const data = { boards: {}, typed_by: {}, drafts: [] };
	fs.mkdirSync(drafts.DRAFTS_DIR, { recursive: true });
	for (const { id, source, version, note, warning, transcribed } of readSources()) {
		const facts = drafts.facts(source);
		const board = BOARDS[facts.board];
		const rests = Object.fromEntries(facts.rests);
		data.boards[board] ??= { kla: facts.board, rests };
		assert.deepEqual(data.boards[board].rests, rests, `${id}: other resting keys`);
		const text = keylayoutOf(id, source, compiler, reader.codes);
		fs.writeFileSync(drafts.fileOf(id), text);
		const draft = {
			id,
			board,
			version,
			label: facts.label,
			author: facts.author,
			...(facts.url && { url: facts.url }),
			...(note && { note }),
			...(warning && { warning }),
			...(transcribed && { transcribed }),
			typed_by: shared(data.typed_by, board, facts.fingers),
			keys: missingKeys(text, facts, reader),
			...(PICTURED[id] && { pictured: PICTURED[id] }),
			fingerprint: drafts.fingerprint(facts)
		};
		assert.deepEqual(drafts.readDraft(draft, data, reader, text), facts, `${id}: not held whole`);
		data.drafts.push(draft);
	}
	fs.writeFileSync(drafts.DATA_FILE, `${JSON.stringify(data, null, '\t')}\n`);
	console.log(`convert_layout_drafts: wrote ${data.drafts.length} drafts`);
}

/** Compares every key and every layer of the committed drafts with the sources in Git. */
async function check() {
	const reader = await drafts.loadReader();
	const data = drafts.loadData();
	const sources = readSources();
	assert.deepEqual(
		data.drafts.map(({ id }) => id),
		sources.map(({ id }) => id)
	);
	for (const [index, { id, source }] of sources.entries())
		assert.deepEqual(drafts.readDraft(data.drafts[index], data, reader), drafts.facts(source), id);
	console.log(`convert_layout_drafts: ${sources.length} drafts equal their sources, key by key`);
}

(process.argv.includes('--check') ? check() : write()).catch((error) => {
	console.error(error);
	process.exit(1);
});
