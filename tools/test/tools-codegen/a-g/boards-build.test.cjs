// tools/test/tools-codegen/a-g/boards-build.test.cjs

/**
 * ==============================================================================
 * MODULE: Boards Of Big Keys, Written
 * DESCRIPTION:
 * Builds each board of the phone again from its committed letters: the file, the
 * sizes, the speeds and the slides must be the ones kept in the repository. The
 * searches that place the letters take a minute, so they are replaced by the
 * places they once found; arrange and nine-keys have tests of their own.
 *
 * ROOT CAUSE ENCODED:
 * The boards are written by hand on a developer's computer, not by the generators
 * the gates run. A change of the model or of the writer that no file shows would
 * only come out at the next search, mixed with its new places.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const repoPaths = require('#paths');
const { load, until } = require('../helpers/memory-sandbox.cjs');

const SCRIPT = path.join('touch-keyboard', 'build-boards.cjs');
const part = (name) => require(repoPaths.abs('tools.codegen', 'touch-keyboard', `${name}.cjs`));
const counts = part('language-counts');
const designs = part('board-designs');
const loops = part('loops');
const { CHARACTERS } = designs;
const { HOLD } = part('todays-keyboards');
const nine = part('nine-keys');
const { arrange: _, ...judged } = part('arrange');

/** The counts of the corpora, read once: every board asks for the same few. */
const cached = new Map();
const once = (read) => (languages, known) => {
	const key = JSON.stringify([languages, known && [...known]]);
	if (!cached.has(key)) cached.set(key, read(languages, known));
	return cached.get(key);
};

/** What the replaced searches answer: the letters of this board. */
let wanted;
const committed = (name) => JSON.parse(fs.readFileSync(path.join(tool.FOLDER, name), 'utf8'));
const modules = {
	'./language-counts.cjs': { trigrams: once(counts.trigrams), words: once(counts.words) },
	'./nine-keys.cjs': {
		...nine,
		alphabetical: (keys, languages) => {
			assert.equal(languages.length, wanted.languages.length);
			const taps = wanted.keys.flatMap(({ tap = '' }) => (/^[a-z]+$/.test(tap) ? [tap] : []));
			assert.equal(taps.length, keys);
			return taps;
		}
	},
	'./arrange.cjs': {
		...judged,
		arrange: ({ slots, characters }) => {
			const own = tool.BOARDS[wanted.id].design.keys;
			const keys = new Map(
				wanted.keys
					.map(({ tap, slides }, i) => [i, { ...(tap ? { tap } : {}), ...slides }])
					.filter(([i]) => !own[i].does && !own[i].tap)
			);
			const places = tool.placesOf(keys, slots);
			assert.deepEqual([...places.keys()].sort(), [...characters].sort());
			return { places };
		}
	}
};
const tool = load(SCRIPT, { modules }).exports;
const figures = committed(tool.FIGURES);
const plain = (value) => JSON.parse(JSON.stringify(value));

for (const id of Object.keys(tool.BOARDS))
	test(`${id} is built again as it is kept`, () => {
		wanted = committed(`${id}.json`);
		const built = tool.build(id);
		assert.deepEqual(plain(built.file), wanted);
		assert.deepEqual(plain(built.figures), figures.boards[id]);
	});

/** The board of this name in the declaration, with what a test puts in the place of a search. */
const buildWith = (id, replaced) => {
	const { exports } = load(SCRIPT, { modules: { ...modules, ...replaced } });
	return { file: plain(exports.build(id).file), design: exports.BOARDS[id].design };
};

test('a key the search left empty is drawn without a letter', () => {
	const id = Object.keys(tool.BOARDS).find((one) => tool.BOARDS[one].design === designs.ONE_THUMB);
	let empty;
	const { file, design } = buildWith(id, {
		'./arrange.cjs': {
			...judged,
			arrange: ({ slots, characters }) => {
				empty = slots[0].key;
				const used = slots.filter(({ key }) => key !== empty);
				return { places: new Map(characters.map((character, i) => [character, used[i]])) };
			}
		}
	});
	const { x, y, w, h, numbers } = design.keys[empty];
	assert.deepEqual(file.keys[empty], plain({ x, y, w, h, slides: {}, numbers }));
	const written = file.keys.flatMap(({ tap, slides }) => [tap, ...Object.values(slides ?? {})]);
	for (const character of CHARACTERS) assert.ok(written.includes(character), character);
});

test('of two letters never written, the left one is touched', () => {
	const id = Object.keys(tool.BOARDS).find((one) => tool.BOARDS[one].pairs);
	const { file } = buildWith(id, {
		'./language-counts.cjs': { trigrams: () => [['   ', 1]] }
	});
	const pairs = tool.BOARDS[id].pairs.flat();
	const letters = file.keys.filter(({ does }) => !does);
	assert.deepEqual(
		letters.map(({ tap, slides }) => tap + slides.e),
		pairs
	);
});

test('on a board without a letter, each one is held for on the key of the comma', () => {
	const slots = [{ key: 0, direction: null }];
	const places = tool.placesOf(new Map([[0, { tap: ',' }]]), slots);
	assert.deepEqual(places.get(','), slots[0]);
	places.delete(',');
	assert.deepEqual(
		[...places.keys()],
		CHARACTERS.filter((character) => character !== ',')
	);
	for (const place of places.values()) assert.deepEqual(place, { ...slots[0], extra: HOLD });
});

/** The layout a keyboard of today is named after. */
const layoutOf = (name) => name.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();

for (const [name, kept] of Object.entries(figures.today))
	test(`the ${name} keyboard of today is judged as it is kept`, () => {
		assert.deepEqual(tool.reference(layoutOf(name)), kept);
	});

test('one board asked for alone is given to the process that asked', () => {
	const id = Object.keys(tool.BOARDS).find((one) => tool.BOARDS[one].design.way);
	const run = load(SCRIPT, { modules, main: true, argv: ['--one', id] });
	assert.deepEqual(JSON.parse(run.logs.join('')), { file: committed(`${id}.json`), figures: {} });
	assert.equal(run.writes.size, 0);
});

test('the command writes every board, the figures, the chords and the loops', async () => {
	const above = (name) =>
		JSON.parse(fs.readFileSync(path.join(tool.FOLDER, '..', `${name}.json`), 'utf8'));
	const { sides, most, letters } = above('loops');
	const asked = [];
	const execFile = (command, [script, flag, id], done) => {
		asked.push(id);
		assert.deepEqual(
			[command, path.basename(script), flag],
			[process.execPath, path.basename(SCRIPT), '--one']
		);
		const answer = { file: committed(`${id}.json`), figures: figures.boards[id] };
		setImmediate(() => done(null, { stdout: JSON.stringify(answer) }));
	};
	const run = load(SCRIPT, {
		main: true,
		modules: {
			...modules,
			'node:child_process': { execFile },
			'./loops.cjs': { ...loops, arrange: () => ({ sides, most, texts: letters }) }
		}
	});
	await until(() => run.logs.length > 0);

	const ids = Object.keys(tool.BOARDS);
	assert.deepEqual(asked.toSorted(), ids.toSorted());
	const written = Object.fromEntries(
		[...run.writes].map(([file, text]) => [path.relative(tool.FOLDER, file), JSON.parse(text)])
	);
	assert.deepEqual(written, {
		...Object.fromEntries(ids.map((id) => [`${id}.json`, committed(`${id}.json`)])),
		[tool.FIGURES]: figures,
		[path.join('..', 'chords.json')]: above('chords'),
		[path.join('..', 'loops.json')]: above('loops')
	});
	assert.deepEqual(JSON.parse(run.logs.join('')), figures);
});
