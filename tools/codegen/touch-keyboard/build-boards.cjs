// tools/codegen/touch-keyboard/build-boards.cjs

/**
 * ==============================================================================
 * MODULE: Boards Of Big Keys
 * DESCRIPTION:
 * Places the letters of each board (board-designs.cjs) and writes the boards the
 * phone keyboards draw, with the figures its documentation shows. The search takes
 * a minute, so the files are kept in the repository; --check only reads them.
 *
 * FEATURES & RATIONALE:
 * 1. Every board, and the keyboards of today beside them, are judged by one model
 *    (thumb-model.cjs) on the same texts.
 * 2. Each board is searched in a process of its own, as many as the computer has.
 *
 * USAGE:  node tools/codegen/touch-keyboard/build-boards.cjs [--check]
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const vm = require('node:vm');
const { execFile } = require('node:child_process');
const { promisify } = require('node:util');
const repoPaths = require('../../lib/repo-paths.cjs');
const { table } = require('./chords.cjs');
const { arrange, frequencyOf, score, speed } = require('./arrange.cjs');
const designs = require('./board-designs.cjs');
const { trigrams, words } = require('./language-counts.cjs');
const nine = require('./nine-keys.cjs');
const errors = require('./slide-errors.cjs');
const model = require('./thumb-model.cjs');

const { BELOW, CHARACTERS } = designs;
const FOLDER = repoPaths.abs(
	'packages',
	'features',
	'touch-keyboard',
	'catalog',
	'common',
	'boards'
);
const FIGURES = 'figures.json';
/** The widths of the screens judged, in dp: a phone, and a foldable once open. */
const PHONE = 390;
const OPEN = 700;
/** The keyboard's own row of keys, and how long a key is held for what it hides. */
const TODAY_ROW = 54;
const HOLD = 320;
/** What an Ergopti key has besides two neighbors. */
const ERGOPTI_MORE = { c: { s: 'ç', n: 'z' }, r: { n: 'q' }, l: { n: "'" }, o: { n: 'ù' } };
/** A character rarer than this is only drawn while a finger rests on its key: the others are found first. */
const SELDOM = 0.0015;
const ERGOPTI_ROWS = [
	['èy', 'ow', 'bf', 'gh', 'cx'],
	['ai', 'eu', '.v', 'sn', 'tr'],
	['êé', 'àj', ',k', 'md', 'lp']
];

const BOARDS = {
	'board-thumb-fr': {
		name: 'Un pouce, français',
		hint: 'Seize grandes touches : un appui, ou un glissé pour les lettres rares',
		design: designs.ONE_THUMB,
		languages: ['fr']
	},
	'board-thumb': {
		name: 'Un pouce, français et anglais',
		hint: 'Seize grandes touches, pour écrire dans les deux langues',
		design: designs.ONE_THUMB,
		languages: ['fr', 'en']
	},
	'board-thumbs': {
		name: 'Deux pouces',
		hint: 'Neuf grandes touches sous chaque pouce, pour un grand écran',
		design: designs.TWO_THUMBS,
		languages: ['fr', 'en'],
		screen: OPEN
	},
	'board-nine': {
		name: 'Neuf touches',
		hint: 'Un appui par lettre, et le clavier trouve le mot',
		design: designs.NINE,
		languages: ['fr', 'en'],
		groups: 9
	},
	'board-twelve': {
		name: 'Douze touches',
		hint: 'Un appui par lettre, et le mot est trouvé encore plus souvent',
		design: designs.TWELVE,
		languages: ['fr', 'en'],
		groups: 12
	},
	'board-ergopti': {
		name: 'Ergopti en grand',
		hint: 'La disposition Ergopti, deux lettres voisines par touche',
		design: designs.PAIRS,
		languages: ['fr', 'en'],
		pairs: ERGOPTI_ROWS
	},
	'board-honeycomb': {
		name: 'Nid d’abeille',
		hint: 'Dix-sept hexagones, les lettres rares en glissant',
		design: designs.HONEYCOMB,
		languages: ['fr', 'en']
	},
	'board-morse-two': {
		name: 'Morse, deux touches',
		hint: 'Une touche pour le point, une pour le trait',
		design: designs.MORSE_TWO,
		languages: ['fr', 'en']
	},
	'board-morse-one': {
		name: 'Morse, une touche',
		hint: 'Un appui court pour le point, long pour le trait',
		design: designs.MORSE_ONE,
		languages: ['fr', 'en']
	},
	'board-braille': {
		name: 'Braille, six points',
		hint: 'Trois points par main, pressés ensemble : le code français',
		design: designs.BRAILLE,
		languages: ['fr']
	},
	'board-scan': {
		name: 'Balayage, un seul bouton',
		hint: 'Les rangées puis les touches s’allument : un appui choisit',
		design: designs.SCAN,
		languages: ['fr', 'en']
	},
	'board-chords': {
		name: 'Accords, huit doigts',
		hint: 'Sur un écran ouvert : un ou plusieurs doigts ensemble font une lettre',
		design: designs.CHORDS,
		languages: ['fr', 'en'],
		screen: OPEN
	},
	'board-wheel': {
		name: 'Roue',
		hint: 'Douze secteurs comme sur une horloge, quatre au milieu',
		design: designs.WHEEL,
		languages: ['fr', 'en']
	}
};

/** The middle of a key and its smaller side, in columns and rows of these sizes. */
function middle(key, column, row) {
	if (key.shape !== 'sector')
		return {
			x: (key.x + key.w / 2) * column,
			y: (key.y + key.h / 2) * row,
			width: Math.min(key.w * column, key.h * row)
		};
	const outer = Math.min(key.w * column, key.h * row) / 2;
	const inner = key.inner * Math.min(column, row);
	const far = (outer + inner) / 2;
	const angle = key.turn * 2 * Math.PI;
	return {
		x: (key.x + key.w / 2) * column + Math.sin(angle) * far,
		y: (key.y + key.h / 2) * row - Math.cos(angle) * far,
		width: Math.min(outer - inner, far * key.share * 2 * Math.PI)
	};
}

/** The slots of a design on a screen, those of its letters and those of its space bars. */
function slotsOf(design, screen) {
	const mm = model.MM_PER_DP;
	const column = Math.min(design.most, screen / design.columns) * mm;
	const row = design.row * mm;
	const gap = design.split ? screen * mm - design.columns * column : 0;
	const across = design.split ?? design.columns;
	const slot = (key, index, direction) => {
		const at = middle(key, column, row);
		const right = design.split !== undefined && key.x >= design.split;
		const left = design.split === undefined ? false : !right;
		const own = at.x / column - (right ? design.split : 0);
		return {
			key: index,
			...at,
			x: at.x + (right ? gap : 0),
			direction,
			left,
			reach: model.reach(left ? 1 - own / across : own / across, at.y / row / design.rows)
		};
	};
	const slides = (key) =>
		(key.slides ?? design.slides ?? model.DIRECTIONS).map((name) => model.DIRECTIONS.indexOf(name));
	const letters = design.keys.flatMap((key, i) =>
		key.does ? [] : [null, ...slides(key)].map((direction) => slot(key, i, direction))
	);
	const spaces = design.keys.flatMap((key, i) =>
		key.does === 'space' ? [slot(key, i, null)] : []
	);
	return { slots: byThumb(design, letters), spaces: thumbSpaces(design, spaces) };
}

/** Two thumbs over one block: each takes its half. */
const together = (design) => design.thumbs === 2 && design.split === undefined;
function byThumb(design, slots) {
	if (!together(design)) return slots;
	const half = (Math.min(...slots.map(({ x }) => x)) + Math.max(...slots.map(({ x }) => x))) / 2;
	return slots.map((slot) => ({ ...slot, left: slot.x < half, reach: 1 }));
}
const thumbSpaces = (design, spaces) =>
	together(design)
		? [true, false].map((left) => ({ ...spaces[0], left, reach: 1 }))
		: [...spaces].sort((a, b) => Number(b.left) - Number(a.left));

/** The keyboards of today, each letter on its own key; what no key shows is held for. */
function today(id) {
	const context = vm.createContext({});
	const file = repoPaths.abs('packages', 'analysis', 'analyzer', '_generated', 'analysis_data.js');
	vm.runInContext(
		`${fs.readFileSync(file, 'utf8')};this.all = LAYOUT_ANALYSIS_DATA.layouts;`,
		context
	);
	const { rows } = context.all.find((layout) => layout.id === id);
	const shapes = JSON.parse(fs.readFileSync(path.join(FOLDER, '..', 'shapes.json'), 'utf8')).rows;
	const isLetter = (value) => typeof value === 'string' && /^\p{L}$/u.test(value);
	return ['upper', 'home', 'lower'].flatMap((name, y) =>
		shapes[name]
			.filter((code) => rows[code] && typeof rows[code][0] === 'string')
			.filter((code, i) => i < 10 || isLetter(rows[code][0]))
			.map((code, x) => ({ character: rows[code][0].replace('’', "'"), x, y }))
	);
}

/** The slots of a keyboard of today under one thumb or two. */
function todaySlots(id, thumbs) {
	const mm = model.MM_PER_DP;
	const keys = today(id);
	const columns = Math.max(...keys.map(({ x }) => x)) + 1;
	const column = (PHONE / columns) * mm;
	const row = TODAY_ROW * mm;
	const width = Math.min(column, row);
	const slot = (x, y) => ({
		x: (x + 0.5) * column,
		y: (y + 0.5) * row,
		width,
		direction: null,
		left: thumbs === 2 && x < 5,
		reach: thumbs === 2 ? 1 : model.reach((x + 0.5) / columns, (y + 0.5) / 4)
	});
	const places = new Map(keys.map(({ character, x, y }) => [character, slot(x, y)]));
	for (const character of CHARACTERS) {
		if (places.has(character)) continue;
		const base = places.get(character.normalize('NFD')[0]) ?? places.get('l');
		// The key is held, then the finger slides to the one it wants.
		places.set(character, {
			...base,
			extra: HOLD + model.slideTime(model.DIRECTIONS.indexOf('ne'), base.left)
		});
	}
	const bar = slot(columns / 2 - 0.5, 3);
	const spaces = thumbs === 2 ? [true, false].map((left) => ({ ...bar, left })) : [bar];
	return { places, spaces };
}

const SPACE = ' ';
const texts = (languages) => trigrams(languages, new Set([...CHARACTERS, SPACE]));
const round = (value) => Math.round(value * 10) / 10;

/** The speed the model gives in each language, in words a minute. */
const speeds = (placeOf, spaces) =>
	Object.fromEntries(
		['fr', 'en'].map((language) => [
			language,
			round(speed(score(texts([language]), placeOf, spaces)))
		])
	);

/** The letters of a board as they are written in its file: a touch and its slides, by key. */
function written(places) {
	const keys = new Map();
	for (const [character, slot] of places) {
		const key = keys.get(slot.key) ?? {};
		key[slot.direction === null ? 'tap' : model.DIRECTIONS[slot.direction]] = character;
		keys.set(slot.key, key);
	}
	return keys;
}

/** The two letters of each key of the Ergopti board: the more frequent one is touched, the other is on its own side. */
function pairsOf(rows, all) {
	const frequency = {};
	for (const [text, share] of all) frequency[text[2]] = (frequency[text[2]] ?? 0) + share;
	const often = (character) => frequency[character] ?? 0;
	return new Map(
		rows.flat().map(([left, right], i) => {
			const first = often(left) >= often(right);
			const pair = first ? { tap: left, e: right } : { tap: right, w: left };
			return [i, { ...pair, ...ERGOPTI_MORE[left], ...ERGOPTI_MORE[right] }];
		})
	);
}

/** The slot of each character of a board already filled; an accent without a slot is held for. */
function placesOf(keys, slots) {
	const places = new Map();
	for (const [index, gestures] of keys)
		for (const [gesture, character] of Object.entries(gestures)) {
			const direction = gesture === 'tap' ? null : model.DIRECTIONS.indexOf(gesture);
			places.set(
				character,
				slots.find((slot) => slot.key === index && slot.direction === direction)
			);
		}
	for (const character of CHARACTERS)
		if (!places.has(character))
			places.set(character, {
				...(places.get(character.normalize('NFD')[0]) ?? places.get(',') ?? slots[0]),
				extra: HOLD
			});
	return places;
}

/** What the letters of a guessing board are: the keys in the order they are read. */
function groupsOf(board, spelled) {
	const groups = nine.alphabetical(
		board.groups,
		board.languages.map((language) => spelled[language])
	);
	return new Map(
		groups.map((letters, i) => [
			i,
			{
				tap: letters,
				s: BELOW[i]
			}
		])
	);
}

const percent = (value) => Math.round(value * 1000) / 10;

/** One board with its letters and its figures. */
function build(id) {
	const board = BOARDS[id];
	const { design } = board;
	if (design.doing) return { file: scanned(id, board), figures: {} };
	if (design.way) return { file: fileOf(id, board, new Map(), []), figures: {} };
	const { slots, spaces } = slotsOf(design, board.screen ?? PHONE);
	const all = texts(board.languages);
	const figures = { size: size(design, board.screen ?? PHONE) };
	let keys;
	if (board.groups) {
		const spelled = Object.fromEntries(['fr', 'en'].map((l) => [l, nine.spellings(words(l))]));
		keys = groupsOf(board, spelled);
		const groups = [...keys.values()].map(({ tap }) => tap);
		const touch = new Map(
			[...keys].flatMap(([index, { tap }]) =>
				[...tap].map((letter) => [
					letter,
					slots.find((slot) => slot.key === index && slot.direction === null)
				])
			)
		);
		const placeOf = (c) => touch.get(c.normalize('NFD')[0]) ?? touch.get('l');
		figures.speed = speeds(placeOf, spaces);
		figures.found = Object.fromEntries(
			['fr', 'en'].map((l) => [
				l,
				[1, 3].map((among) => percent(nine.found(groups, spelled[l], among)))
			])
		);
	} else if (board.pairs) {
		keys = pairsOf(board.pairs, all);
		const places = placesOf(keys, slots);
		figures.speed = speeds((c) => places.get(c), spaces);
	} else {
		const { places } = arrange({ slots, spaces, trigrams: all, characters: CHARACTERS });
		keys = written(places);
		figures.speed = speeds((c) => places.get(c), spaces);
	}
	if (!board.groups) Object.assign(figures, slidesOf(keys, all));
	return { file: fileOf(id, board, keys, all), figures };
}

/**
 * How much a board slides, in percent of the characters written, the space aside: those a touch does not give,
 * and those a thumb would write wrong because its slide or its touch was read as another one.
 */
function slidesOf(keys, all) {
	const often = (character) => (character ? frequencyOf(all, character) : 0);
	const whole = 1 - often(SPACE);
	let slid = 0;
	let missed = 0;
	for (const { tap, ...slides } of keys.values()) {
		const shares = model.DIRECTIONS.map((side) => often(slides[side]));
		const used = model.DIRECTIONS.reduce((bits, side, i) => bits | (slides[side] ? 1 << i : 0), 0);
		slid += shares.reduce((sum, share) => sum + share, 0);
		missed += errors.mistakes(often(tap), shares, used);
	}
	return { slid: percent(slid / whole), missed: Math.round((missed / whole) * 10000) / 100 };
}

/** The size of a key of letters, in mm. */
function size(design, screen) {
	const column = Math.min(design.most, screen / design.columns) * model.MM_PER_DP;
	const key = design.keys.find(({ does, shape }) => !does && shape !== 'disc');
	if (key.shape === 'sector')
		return [round(middle(key, column, design.row * model.MM_PER_DP).width)].flatMap((w) => [w, w]);
	return [round(key.w * column), round(key.h * design.row * model.MM_PER_DP)];
}

/** The board of one button: the keys in the order of their use, along the diagonals from the first corner. */
function scanned(id, board) {
	const { doing, columns, rows, numbers } = board.design;
	const all = texts(board.languages);
	const uses = [
		...CHARACTERS.map((tap) => ({ tap, share: frequencyOf(all, tap) })),
		...Object.entries(doing).map(([does, share]) => ({
			does,
			share: share ?? frequencyOf(all, SPACE)
		}))
	].sort((a, b) => b.share - a.share);
	const cells = Array.from({ length: columns * rows }, (_, i) => ({
		x: i % columns,
		y: Math.floor(i / columns)
	})).sort((a, b) => a.x + a.y - b.x - b.y || a.y - b.y);
	let sign = 0;
	const keys = uses
		.map(({ tap, does }, i) => ({
			...cells[i],
			w: 1,
			h: 1,
			...(does
				? { does }
				: { tap, slides: {}, numbers: sign < numbers.length ? { tap: numbers[sign++] } : {} })
		}))
		.sort((a, b) => a.y - b.y || a.x - b.x);
	return {
		...fileOf(id, { ...board, design: { ...board.design, keys: [] } }, new Map(), []),
		keys
	};
}

/** What the phone reads of a board. */
function fileOf(id, { name, hint, languages, design }, keys, all) {
	const { columns, rows, row, most, split, guess, way } = design;
	return {
		_comment:
			'Written by tools/codegen/touch-keyboard/build-boards.cjs: change board-designs.cjs, then run it.',
		id,
		name,
		hint,
		languages,
		columns,
		rows,
		row,
		most,
		...(split === undefined ? {} : { split }),
		...(guess ? { guess } : {}),
		...(way ? { way } : {}),
		keys: design.keys.map((key, i) => {
			const { numbers, slides: _, ...place } = key;
			if (key.does || key.signal) return place;
			const { tap, ...slides } = keys.get(i) ?? {};
			const seldom = Object.keys(ordered(slides)).filter(
				(side) => !/[a-z]/.test(slides[side]) && frequencyOf(all, slides[side]) < SELDOM
			);
			return {
				...place,
				...(tap ? { tap } : {}),
				slides: ordered(slides),
				...(seldom.length > 0 ? { seldom } : {}),
				numbers
			};
		})
	};
}
const ordered = (slides) =>
	Object.fromEntries(
		Object.entries(slides).sort(
			([a], [b]) => model.DIRECTIONS.indexOf(a) - model.DIRECTIONS.indexOf(b)
		)
	);

/** The chord of each character, the most frequent ones with one finger. */
function chordsFile() {
	const all = texts(['fr', 'en']);
	const often = (character) => frequencyOf(all, character);
	return {
		_comment:
			'Written by tools/codegen/touch-keyboard/build-boards.cjs (chords.cjs says how). The fingers go from 1, the left little one, to 8, the right one.',
		signs: table([...CHARACTERS].sort((a, b) => often(b) - often(a)))
	};
}

/** The keyboards of today under the same model. */
const TODAY = [
	['azerty', 'AZERTY'],
	['qwerty', 'QWERTY'],
	['bepo', 'BÉPO'],
	['ergopti', 'Ergopti']
];
function reference(id) {
	const [first, second] = [1, 2].map((thumbs) => {
		const { places, spaces } = todaySlots(id, thumbs);
		return speeds((c) => places.get(c), spaces);
	});
	const columns = Math.max(...today(id).map(({ x }) => x)) + 1;
	return {
		size: [round((PHONE / columns) * model.MM_PER_DP), round(TODAY_ROW * model.MM_PER_DP)],
		one: first,
		two: second
	};
}

const json = (value) => `${JSON.stringify(value, null, '\t')}\n`;

/** Runs every board in its own process. */
async function buildAll() {
	const waiting = Object.keys(BOARDS);
	const results = {};
	const run = promisify(execFile);
	const work = async () => {
		for (let id = waiting.shift(); id; id = waiting.shift()) {
			const { stdout } = await run(process.execPath, [__filename, '--one', id]);
			results[id] = JSON.parse(stdout);
		}
	};
	await Promise.all(Array.from({ length: os.availableParallelism() }, work));
	fs.mkdirSync(FOLDER, { recursive: true });
	for (const id of Object.keys(BOARDS))
		fs.writeFileSync(path.join(FOLDER, `${id}.json`), json(results[id].file));
	const figures = {
		_comment:
			'Written by tools/codegen/touch-keyboard/build-boards.cjs. Speeds are words a minute of the model.',
		boards: Object.fromEntries(Object.keys(BOARDS).map((id) => [id, results[id].figures])),
		today: Object.fromEntries(TODAY.map(([id, name]) => [name, reference(id)]))
	};
	fs.writeFileSync(path.join(FOLDER, FIGURES), json(figures));
	fs.writeFileSync(path.join(FOLDER, '..', 'chords.json'), json(chordsFile()));
	return figures;
}

module.exports = {
	BOARDS,
	FIGURES,
	FOLDER,
	build,
	chordsFile,
	placesOf,
	reference,
	slidesOf,
	slotsOf,
	speeds,
	texts
};

if (require.main === module) {
	const [flag, id] = process.argv.slice(2);
	if (flag === '--one') process.stdout.write(JSON.stringify(build(id)));
	else buildAll().then((figures) => console.log(JSON.stringify(figures, null, 1)));
}
