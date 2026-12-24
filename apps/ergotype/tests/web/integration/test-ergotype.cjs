// apps/ergotype/tests/web/integration/test-ergotype.cjs

/**
 * ==============================================================================
 * MODULE: Typing Trainer Gate
 * DESCRIPTION:
 * The typing trainer (maintainer, 2026-12-20) types any layout of the Lab
 * from the physical keys and generates its exercises from the corpus
 * module. This gate holds what runs without a browser, on the mounted
 * scripts the site serves and the generated library and corpus tables.
 *
 * WHAT IS CHECKED:
 * 1. Mapping (train_keys.js): every character a layout types maps to strokes
 *    that the « Essayer » typist turns back into that character (Ergopti,
 *    bépo, AZERTY, QWERTY, dead keys included); a press types through the
 *    layout with Shift and AltGr, Backspace erases, a dead key waits, and the
 *    space bar types a space on a layout that does not list it.
 * 2. Strict mode: a wrong character is not inserted, counts on the expected
 *    character and the right one is still expected; insert mode keeps the
 *    wrong character until Backspace.
 * 3. Generators: a row, hand or finger drill never yields a character typed
 *    off its keys or off the base level, on several layouts and seeds; the
 *    100 and 1000 word drills draw from the N most frequent words; the
 *    language mix follows its weights; a passage keeps typable sentences.
 * 4. Statistics: words per minute, raw speed, accuracy and errors per key.
 * 5. Board: the keyviz model of a library layout is drawn by keyviz, the
 *    next stroke marks its key and modifiers, and the classic drawing shows
 *    keycaps, the layout's name on Space and an AltGr layer alone.
 * 6. Wiring: the page loads its scripts in order and keyviz through its
 *    import map, every typing_trainer.* key it shows exists in the 21 locales
 *    with English's placeholders, and the site lists and frames the tab.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { repoPaths, REPO_ROOT, shared } = require('./repo.cjs');

const UI = shared('ui');
const PAGE_DIR = path.join(UI, 'ergotype');
const LOCALES_DIR = shared('core', 'i18n', 'data', 'locales');
const SCRIPTS = [
	'../a11y_prefs.js',
	'../page_locale.js',
	'../theme_choice.js',
	'../_generated/identifiers.js',
	'../i18n.js',
	'../host_bridge.js',
	'../layout_analysis/_generated/analysis_data.js',
	'../layout_analysis/board/library_layouts.js',
	'../layout_analysis/info_popover.js',
	'../layout_analysis/shortcut_typing/forward_typing.js',
	'../layout_analysis/shortcut_typing/shortcut_typing.js',
	'../layout_analysis/corpus_files.js',
	'../metrics_wpm.js',
	'../layout_try/typing.js',
	'keys.js',
	'drills.js',
	'session.js',
	'stats.js',
	'board.js',
	'../_generated/keyviz_bundle.js',
	'page.js'
];
const WORDS_CORPUS = 'corpus_fr_books_words.js';

// ============================
// ======= 0/ Context =========
// ============================

const context = vm.createContext({ console });
for (const file of [
	path.join(UI, 'layout_analysis', '_generated', 'analysis_data.js'),
	path.join(UI, 'layout_try', 'typing.js'),
	path.join(UI, 'metrics_wpm.js'),
	...['keys.js', 'drills.js', 'session.js', 'stats.js', 'board.js'].map((name) =>
		path.join(PAGE_DIR, name)
	),
	path.join(UI, 'layout_analysis', '_generated', WORDS_CORPUS)
])
	vm.runInContext(fs.readFileSync(file, 'utf8'), context, { filename: file });
const get = (name) => vm.runInContext(name, context);
const DATA = get('LAYOUT_ANALYSIS_DATA');
const TYPING = get('LAYOUT_TRY_TYPING');
const KEYS = get('TYPING_TRAINER_KEYS');
const DRILLS = get('TYPING_TRAINER_DRILLS');
const SESSION = get('TYPING_TRAINER_SESSION');
const STATS = get('TYPING_TRAINER_STATS');
const BOARD = get('TYPING_TRAINER_BOARD');
const WPM = get('METRICS_WPM');
const CORPUS = get('LAYOUT_ANALYSIS_CORPORA').fr_books_words;
const layout = (id) => {
	const found = DATA.layouts.find((entry) => entry.id === id);
	assert.ok(found, `the library has ${id}`);
	return found;
};
// Objects of the vm realm compare by value once copied into this one.
const plain = (value) => JSON.parse(JSON.stringify(value));
const same = (actual, expected, message) =>
	assert.deepEqual(plain(actual), plain(expected), message);
const ranked = (table) => Object.entries(table).sort((a, b) => b[1] - a[1]);
const FRENCH = {
	id: 'fr',
	weight: 1,
	words: ranked(CORPUS.words),
	bigrams: ranked(CORPUS.bigrams),
	chars: ranked(CORPUS.chars)
};
const LEVEL_HELD = {
	base: {},
	shift: { shift: true },
	altgr: { altgr: true },
	shift_altgr: { shift: true, altgr: true }
};
const SAMPLE_LAYOUTS = ['ergopti', 'bepo', 'azerty', 'qwerty', 'ergol', 'colemak'];

// ============================
// ======= 1/ Mapping =========
// ============================

for (const id of SAMPLE_LAYOUTS) {
	const index = KEYS.strokeIndex(layout(id), TYPING);
	assert.ok(index.size > 60, `${id} types many characters`);
	let composed = 0;
	for (const [char, strokes] of index) {
		const typist = TYPING.create(layout(id));
		let out = '';
		for (const stroke of strokes) {
			const result = typist.press(stroke.code, LEVEL_HELD[stroke.level]);
			out += result.owned ? result.text : stroke.code === 'Space' ? ' ' : '';
		}
		assert.equal(out, char, `${id}: the strokes of « ${char} » type it back`);
		if (strokes.length > 1) composed++;
	}
	if (id === 'ergopti' || id === 'bepo') assert.ok(composed > 10, `${id} composes dead keys`);
}
{
	const index = KEYS.strokeIndex(layout('ergopti'), TYPING);
	same(index.get('e'), [{ code: 'KeyD', level: 'base' }], 'Ergopti e is on D');
	same(index.get('E'), [{ code: 'KeyD', level: 'shift' }], 'Shift gives E');
	same(index.get(' '), [{ code: 'Space', level: 'base' }], 'the space bar');
	const input = KEYS.emulatedInput(layout('ergopti'), TYPING);
	same(input.press({ code: 'KeyD' }), { kind: 'text', text: 'e' });
	same(input.press({ code: 'KeyD', shift: true }), { kind: 'text', text: 'E' });
	same(input.press({ code: 'Backspace' }), { kind: 'erase' });
	same(input.press({ code: 'F5' }), { kind: 'none' });
	// A dead key waits, then composes with the next key.
	const composed = [...index].find(([, strokes]) => strokes.length === 2);
	assert.ok(composed, 'Ergopti composes a character through a dead key');
	const [char, [opener, typed]] = composed;
	same(input.press({ code: opener.code, ...LEVEL_HELD[opener.level] }), { kind: 'wait' });
	assert.notEqual(input.pending(), null, 'the dead key waits');
	same(input.press({ code: typed.code, ...LEVEL_HELD[typed.level] }), { kind: 'text', text: char });
}
{
	// A library layout whose rows leave the space bar out still types a space there.
	const spaceless = DATA.layouts.find((entry) => !entry.rows.Space);
	assert.ok(spaceless, 'the library has a layout without Space');
	const input = KEYS.emulatedInput(spaceless, TYPING);
	same(input.press({ code: 'Space' }), { kind: 'text', text: ' ' });
	same(KEYS.strokeIndex(spaceless, TYPING).get(' '), [{ code: 'Space', level: 'base' }]);
}
assert.throws(() => KEYS.strokeIndex({}, TYPING), /needs an id/);
assert.throws(() => KEYS.modifiersOf('hyper'), /no level/);

// ============================
// ======= 2/ Session =========
// ============================

{
	const session = SESSION.create('ab');
	let step = session.type('x', 1000);
	assert.equal(step.accepted, false, 'strict: a wrong key is refused');
	let snap = session.snapshot();
	assert.equal(snap.mode, 'strict', 'strict is the default');
	assert.equal(snap.done, 0, 'strict: nothing is inserted');
	assert.equal(snap.wrong, '', 'strict: no wrong character stands');
	assert.equal(snap.expected, 'a', 'strict: the right key is still expected');
	assert.equal(snap.errorsByChar.get('a'), 1, 'the error counts on the expected character');
	assert.equal(session.erase(1200), true, 'strict: Backspace erases the hidden wrong key');
	assert.equal(session.snapshot().errors, 1, "the visitor's Backspace keeps the error");
	assert.equal(session.erase(1400), false, 'strict: the correct text is never erased');
	assert.equal(session.type('a', 1500).accepted, true);
	step = session.type('b', 1700);
	assert.equal(step.finished, true);
	snap = session.snapshot();
	same(
		[snap.startedAt, snap.endedAt, snap.correct, snap.errors, snap.keystrokes],
		[1000, 1700, 2, 1, 3]
	);
	assert.throws(() => session.type('c', 1800), /over/);
}
{
	const session = SESSION.create('ab', { mode: 'insert' });
	assert.equal(session.type('x', 0).accepted, true, 'insert: a wrong key is inserted');
	assert.equal(session.snapshot().wrong, 'x');
	assert.equal(
		session.type('a', 10).accepted,
		true,
		'insert: typed after the error, it is wrong too'
	);
	assert.equal(session.snapshot().wrong, 'xa');
	assert.equal(session.erase(500), true);
	assert.equal(session.erase(700), true);
	assert.equal(session.erase(900), false, 'nothing more to erase');
	session.type('a', 1000);
	assert.equal(session.type('b', 1100).finished, true, 'insert: the text ends once it matches');
	assert.equal(session.snapshot().errors, 2);
}
assert.throws(() => SESSION.create(''), /nothing to type/);
assert.throws(() => SESSION.create('a', { mode: 'lenient' }), /no error mode/);

// ============================
// ======= 3/ Generators ======
// ============================

const measure = (snapshot, now) => STATS.measure(snapshot, now, WPM);
const FINGERS = DATA.model.fingers.filter((finger) => !finger.endsWith('t'));
for (const id of SAMPLE_LAYOUTS) {
	const lab = { geometry: DATA.geometry, fingering: DATA.model.fingerings[layout(id).fingering] };
	const index = KEYS.strokeIndex(layout(id), TYPING);
	const cases = [
		...['home_row', 'top_row', 'bottom_row', 'left_hand', 'right_hand'].map((drill) => ({ drill })),
		...FINGERS.map((finger) => ({ drill: 'finger', finger }))
	];
	for (const { drill, finger } of cases)
		for (const seed of [1, 2, 3]) {
			const allowed = DRILLS.allowedKeys(drill, { ...lab, finger });
			let text;
			try {
				text = DRILLS.words({
					drill,
					languages: [FRENCH],
					typable: KEYS.typableBy(index, allowed),
					random: DRILLS.seeded(seed),
					count: 40
				});
			} catch (error) {
				// A finger with no letter on a layout (none expected on these) is refused, not guessed.
				assert.equal(
					error.code,
					'no_typable_word',
					`${id} ${drill} ${finger || ''}: ${error.message}`
				);
				continue;
			}
			for (const char of text) {
				const strokes = index.get(char);
				assert.ok(strokes, `${id} ${drill}: « ${char} » is typable`);
				for (const stroke of strokes) {
					assert.ok(
						allowed.codes.has(stroke.code),
						`${id} ${drill} ${finger || ''}: « ${char} » is on ${stroke.code}, a forbidden key`
					);
					assert.equal(stroke.level, 'base', `${id} ${drill}: « ${char} » needs no modifier`);
				}
			}
		}
}
{
	// The home row of Ergopti is its vowels and consonants a i e u , . t s r n q.
	const lab = { geometry: DATA.geometry, fingering: DATA.model.fingerings.standard };
	const home = DRILLS.allowedKeys('home_row', lab);
	assert.ok(home.codes.has('KeyA') && home.codes.has('KeyJ') && home.codes.has('Space'));
	assert.ok(!home.codes.has('KeyQ') && !home.codes.has('KeyZ'), 'no other row');
	assert.equal(DRILLS.allowedKeys('words_100', lab), null, 'a word drill allows every key');
	assert.throws(() => DRILLS.allowedKeys('finger', { ...lab, finger: 'lx' }), /no finger/);
	assert.throws(() => DRILLS.allowedKeys('numbers', lab), /no drill/);
}
{
	const typable = KEYS.typableBy(KEYS.strokeIndex(layout('ergopti'), TYPING));
	for (const [drill, size] of [
		['words_100', 100],
		['words_1000', 1000]
	]) {
		const top = new Set(FRENCH.words.slice(0, size).map(([word]) => word));
		const text = DRILLS.words({
			drill,
			languages: [FRENCH],
			typable,
			random: DRILLS.seeded(7),
			count: 400
		});
		const words = text.split(' ');
		assert.equal(words.length, 400);
		for (const word of words)
			assert.ok(top.has(word), `${drill}: « ${word} » is among the ${size} most frequent`);
		assert.ok(new Set(words).size > Math.min(size, 400) / 4, `${drill} draws many words`);
	}
	// The frequency order is the corpus's: the first word is the most counted.
	assert.equal(FRENCH.words[0][0], 'de', 'French « de » is the most frequent word');
	const bigrams = DRILLS.words({
		drill: 'bigrams',
		languages: [FRENCH],
		typable,
		random: DRILLS.seeded(3),
		count: 60
	});
	const pool = new Set(
		FRENCH.bigrams
			.filter(([pair]) => /^\p{L}\p{L}$/u.test(pair))
			.slice(0, 40)
			.map(([p]) => p)
	);
	assert.ok(
		bigrams.split(' ').some((token) => pool.has(token)),
		'the bigram drill types frequent bigrams'
	);
	assert.throws(
		() =>
			DRILLS.words({
				drill: 'words_100',
				languages: [FRENCH],
				typable: () => false,
				random: DRILLS.seeded(1),
				count: 3
			}),
		(error) => error.code === 'no_typable_word'
	);
}
{
	// A weighted mix: 10 % of one language, 90 % of another.
	const one = {
		id: 'aa',
		weight: 0.1,
		words: [
			['xa', 2],
			['xb', 1]
		]
	};
	const two = {
		id: 'bb',
		weight: 0.9,
		words: [
			['ya', 2],
			['yb', 1]
		]
	};
	const text = DRILLS.words({
		drill: 'words_100',
		languages: [one, two],
		typable: () => true,
		random: DRILLS.seeded(11),
		count: 4000
	});
	const share = text.split(' ').filter((word) => word.startsWith('y')).length / 4000;
	assert.ok(Math.abs(share - 0.9) < 0.03, `the mix follows its weights (${share})`);
	assert.throws(() => DRILLS.checkedMix([{ id: 'aa', weight: 0, words: [] }]), /weighs nothing/);
	assert.throws(() => DRILLS.checkedMix([{ id: 'aa', weight: -1, words: [] }]), /valid weight/);
}
{
	const text = 'Une phrase. Une autre phrase ici ! Une phrase avec @ dedans. La fin ?';
	const typable = (value) => !value.includes('@');
	for (const seed of [1, 2, 3, 4, 5]) {
		const out = DRILLS.passage(text, { typable, random: DRILLS.seeded(seed), length: 30 });
		assert.ok(!out.includes('@'), 'an untypable sentence is left out');
		assert.ok(out.length >= 10);
	}
	assert.throws(
		() => DRILLS.passage('@ @', { typable, random: DRILLS.seeded(1), length: 10 }),
		(error) => error.code === 'no_typable_passage'
	);
	const a = DRILLS.words({
		drill: 'words_100',
		languages: [FRENCH],
		typable: () => true,
		random: DRILLS.seeded(5),
		count: 10
	});
	const b = DRILLS.words({
		drill: 'words_100',
		languages: [FRENCH],
		typable: () => true,
		random: DRILLS.seeded(5),
		count: 10
	});
	assert.equal(a, b, 'a seed gives the same exercise');
}

// ============================
// ======= 4/ Statistics ======
// ============================

{
	const result = measure(
		{
			startedAt: 0,
			endedAt: 60000,
			correct: 50,
			errors: 10,
			keystrokes: 60,
			errorsByChar: new Map([
				['e', 3],
				['a', 7]
			])
		},
		999999
	);
	assert.equal(result.elapsedMs, 60000, 'the time stops at the end');
	assert.equal(result.wpm, 10, 'fifty correct characters in a minute are ten words');
	assert.equal(result.raw, 12, 'raw speed counts every keystroke');
	assert.ok(Math.abs(result.accuracy - (50 / 60) * 100) < 1e-9);
	same(
		result.errorsByKey.map((entry) => ({ ...entry })),
		[
			{ char: 'a', count: 7 },
			{ char: 'e', count: 3 }
		]
	);
	const idle = measure(SESSION.create('abc').snapshot(), 5000);
	same([idle.elapsedMs, idle.wpm, idle.accuracy], [0, 0, 100], 'nothing before the first key');
	const live = SESSION.create('abc');
	live.type('a', 1000);
	assert.equal(measure(live.snapshot(), 13000).elapsedMs, 12000, 'live time runs to now');
}

// ============================
// ======= 5/ Board ===========
// ============================

const keyvizReady = import('@ergopti/keyviz').then((keyviz) => {
	for (const id of SAMPLE_LAYOUTS) {
		const model = BOARD.keyvizModel(layout(id));
		const view = keyviz.buildViewModel(model, keyviz.getGeometry('iso'), {
			keys: BOARD.marks(
				{ code: 'KeyD', level: 'shift_altgr' },
				new Set(keyviz.getGeometry('iso').keys.map((key) => key.id))
			)
		});
		const d = view.keys.find((key) => key.id === 'KeyD');
		assert.ok(d.classes.includes(BOARD.NEXT_CLASS), `${id}: the next key is marked`);
		for (const modifier of ['ShiftLeft', 'ShiftRight', 'AltRight'])
			assert.ok(
				view.keys.find((key) => key.id === modifier).classes.includes('keyviz-pressed'),
				`${id}: ${modifier} is held`
			);
		assert.ok(!view.keys.find((key) => key.id === 'KeyF').classes.includes(BOARD.NEXT_CLASS));
	}
	const model = BOARD.keyvizModel(layout('ergopti'));
	same(model.keys.KeyD.base, { kind: 'text', text: 'e' });
	same(model.keys.KeyD.shift, { kind: 'text', text: 'E' });
	assert.ok(Object.keys(model.deadKeys).length > 3, 'Ergopti dead keys are drawn');
	for (const state of Object.keys(model.deadKeys))
		keyviz.buildViewModel(model, keyviz.getGeometry('iso'), { deadKey: state });
	same(BOARD.marks(null, new Set()), {});
	// The trainer's drawing reads as the site's: classic keycaps, the AltGr layer alone.
	const iso = keyviz.getGeometry('iso');
	const isoIds = new Set(iso.keys.map((key) => key.id));
	const drawn = (stroke) =>
		keyviz.buildViewModel(model, iso, {
			look: 'classic',
			...BOARD.drawing({ stroke, pending: null, name: 'Ergopti', ids: isoIds })
		});
	const keycaps = drawn({ code: 'KeyD', level: 'base' });
	assert.ok(
		keycaps.keys
			.find((key) => key.id === 'Space')
			.legends.some((entry) => entry.text === 'Ergopti'),
		'the space bar names the layout'
	);
	const option = drawn({ code: 'KeyD', level: 'altgr' });
	same(
		option.slots.map((slot) => slot.slot),
		['single'],
		'an AltGr stroke shows its layer alone'
	);
	assert.equal(
		option.keys.find((key) => key.id === 'KeyD').legends[0].value,
		layout('ergopti').rows.KeyD[2],
		'the AltGr layer draws what AltGr types'
	);
});

// ============================
// ======= 6/ Wiring ==========
// ============================

const html = fs.readFileSync(path.join(PAGE_DIR, 'index.html'), 'utf8');
const sources = [...html.matchAll(/<script (?:defer )?src="([^"]+)"><\/script>/g)].map(
	(match) => match[1]
);
for (const match of html.matchAll(/<script src="([^"]+)"><\/script>/g))
	assert.ok(
		['../a11y_prefs.js', '../page_locale.js', '../theme_choice.js'].includes(match[1]),
		`${match[1]} is deferred: only the theme and reading settings run before the first paint`
	);
same(sources, SCRIPTS, 'the page loads its scripts in order');
for (const script of SCRIPTS)
	assert.ok(fs.existsSync(path.join(PAGE_DIR, script)), `${script} is served`);
// The scripts the page loads on demand (an import, the editor's layouts, a text).
const lazy = [
	...fs.readFileSync(path.join(PAGE_DIR, 'page.js'), 'utf8').matchAll(/'(\.\.\/[\w/.-]+\.js)'/g)
].map((match) => match[1]);
assert.ok(lazy.length >= 6, 'the page names the scripts it loads on demand');
for (const script of lazy)
	assert.ok(fs.existsSync(path.join(PAGE_DIR, script)), `${script} is served on demand`);
assert.ok(!/type="module"|importmap/.test(html), 'no module: the app hosts inline classic scripts');
assert.ok(html.includes('href="../keyviz.css"'), 'the keyviz stylesheet of its mount');

const page = fs.readFileSync(path.join(PAGE_DIR, 'page.js'), 'utf8');
const locales = fs.readdirSync(LOCALES_DIR).filter((name) => name.endsWith('.json'));
assert.equal(locales.length, 21, 'the 21 locales');
const english = JSON.parse(fs.readFileSync(path.join(LOCALES_DIR, 'en.json'), 'utf8'));
const used = new Set([
	...[...page.matchAll(/data-i18n="(typing_trainer\.[\w.]+)"/g)].map((match) => match[1]),
	...[...page.matchAll(/`\$\{PREFIX\}([\w.]+)`/g)].map((match) => `typing_trainer.${match[1]}`),
	...DRILLS.DRILLS.map((drill) => `typing_trainer.drill.${drill}`),
	...SESSION.MODES.map((mode) => `typing_trainer.mode.${mode}`),
	...DATA.model.fingers.map((finger) => `typing_trainer.finger.${finger}`),
	...TYPING.LEVELS.map((level) => `typing_trainer.level.${level}`),
	...['wpm', 'raw', 'accuracy', 'errors', 'time'].map((stat) => `typing_trainer.stat.${stat}`),
	...['no_typable_word', 'no_typable_passage', 'corpus_unavailable'].map(
		(code) => `typing_trainer.error.${code}`
	),
	...[...page.match(/LANGUAGE_CORPORA = Object\.freeze\(\{([^}]*)\}\)/)[1].matchAll(/(\w+):/g)].map(
		(match) => `typing_trainer.language.${match[1]}`
	)
]);
assert.ok(used.has('typing_trainer.language.fr'), 'the languages are read from the page');
const placeholders = (text) =>
	[...String(text).matchAll(/\{(\w+)\}/g)].map((match) => match[1]).sort();
for (const key of used) assert.equal(typeof english[key], 'string', `en.json has ${key}`);
for (const name of locales) {
	const strings = JSON.parse(fs.readFileSync(path.join(LOCALES_DIR, name), 'utf8'));
	for (const key of Object.keys(english).filter((entry) => entry.startsWith('typing_trainer.'))) {
		assert.equal(typeof strings[key], 'string', `${name} has ${key}`);
		same(
			placeholders(strings[key]),
			placeholders(english[key]),
			`${name} ${key} keeps the placeholders`
		);
	}
}

// The site lists the tab and frames the page.
const nav = fs.readFileSync(
	path.join(REPO_ROOT, repoPaths.rel('site.lib'), 'js', 'siteNavigation.js'),
	'utf8'
);
assert.ok(
	nav.includes("route: '/lab/ergotype'") && nav.includes("product: 'trainer'"),
	'the Lab lists the trainer under its product name'
);
const route = fs.readFileSync(
	path.join(REPO_ROOT, repoPaths.rel('site.routes'), 'lab', 'ergotype', '+page.svelte'),
	'utf8'
);
assert.ok(
	route.includes("publicRoot(repoPaths, 'lab.ui')}/ergotype/index.html"),
	'the tab frames the page'
);
assert.ok(
	route.includes('products.trainer.current.display'),
	'the tab names the product from the manifest'
);

keyvizReady
	.then(() =>
		console.log(
			'[OK] typing trainer: mapping, strict mode, drills, statistics, board and wiring hold.'
		)
	)
	.catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
