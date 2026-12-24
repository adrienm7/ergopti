// apps/ergotype/tests/web/unit/page-options.test.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Page Options Tests
 * DESCRIPTION:
 * What the trainer opens with and offers: the layout, drill and settings taken
 * from the address and the stored choices, the lists and their order, the
 * strings, and what each setting changes, stores and starts again.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const {
	getGeometry,
	openPage,
	plain,
	say,
	settle,
	uncaught,
	DEFAULT_LABELS
} = require('./page-fixture.cjs');

const DEFAULTS = {
	layout: 'ergopti',
	drill: 'words_100',
	finger: 'li',
	language: 'fr',
	text: 'fr_swann',
	mode: 'strict',
	native: false,
	equivalences: { ignoreCase: false, ignoreAccents: false, nbspAsSpace: true, apostrophes: true },
	keyboard: 'below',
	sound: 'off',
	errorSound: false,
	hideStats: false
};
const CHECKBOXES = {
	ignoreCase: 'tr-ignore-case',
	ignoreAccents: 'tr-ignore-accents',
	nbspAsSpace: 'tr-nbsp',
	apostrophes: 'tr-apostrophes'
};

/** Each layout group of the list: its name, then its layouts. */
const groups = (page) =>
	page
		.$('tr-layout')
		.children.map((group) => [
			group.label,
			...group.children.map((node) => `${node.value}=${node.textContent}`)
		]);

/** Opens a page that must refuse its data or its root. */
const refuses = (options, message) =>
	assert.rejects(openPage({ wait: false, ...options }), { message });

// ============================
// ======= 1/ Opening =========
// ============================

test('a first visit opens Ergopti, the 100 words and the default settings', async () => {
	const page = await openPage();
	assert.deepEqual(page.saved(), DEFAULTS);
	assert.equal(page.$('tr-layout').value, 'ergopti');
	assert.equal(page.$('tr-drill').value, 'words_100');
	assert.equal(page.$('tr-language').value, 'fr');
	assert.equal(page.$('tr-text-source').value, 'fr_swann');
	assert.equal(page.$('tr-mode').value, 'strict');
	assert.equal(page.$('tr-keyboard-position').value, 'below');
	assert.equal(page.$('tr-sound').value, 'off');
	assert.equal(page.$('tr-finger').value, 'li');
	assert.equal(page.$('tr-native').checked, false);
	assert.equal(page.$('tr-native').disabled, false);
	assert.equal(page.$('tr-native-note').hidden, true);
	assert.equal(page.$('tr-error-sound').checked, false);
	assert.equal(page.$('tr-hide-stats').checked, false);
	for (const [name, id] of Object.entries(CHECKBOXES))
		assert.equal(page.$(id).checked, DEFAULTS.equivalences[name], name);
	assert.equal(page.$('tr-finger-field').hidden, true);
	assert.equal(page.$('tr-text-field').hidden, true);
	assert.equal(page.$('tr-error').hidden, true);
	assert.equal(page.text('tr-error'), '');
	assert.equal(page.root.dataset.mounted, 'true');
	assert.equal(page.root.dataset.keyboard, 'below');
	assert.equal(page.root.dataset.stats, 'shown');
	assert.equal(page.$('tr-import-file').disabled, false);
	assert.equal(page.progress().join(''), Array(25).fill('ba').join(' '));
});

test('every stored choice is taken back', async () => {
	const prefs = {
		layout: 'azerty',
		drill: 'finger',
		finger: 'lm',
		language: 'fr',
		text: 'fr_bovary',
		mode: 'insert',
		native: true,
		equivalences: { ignoreCase: true, ignoreAccents: true, nbspAsSpace: false, apostrophes: false },
		keyboard: 'above',
		sound: 'soft',
		errorSound: true,
		hideStats: true
	};
	const page = await openPage({ prefs });
	assert.deepEqual(page.saved(), prefs);
	assert.equal(page.$('tr-layout').value, 'azerty');
	assert.equal(page.$('tr-drill').value, 'finger');
	assert.equal(page.$('tr-finger').value, 'lm');
	assert.equal(page.$('tr-text-source').value, 'fr_bovary');
	assert.equal(page.$('tr-mode').value, 'insert');
	assert.equal(page.$('tr-native').checked, true);
	assert.equal(page.$('tr-native').disabled, false);
	for (const [name, id] of Object.entries(CHECKBOXES))
		assert.equal(page.$(id).checked, prefs.equivalences[name], name);
	assert.equal(page.$('tr-keyboard-position').value, 'above');
	assert.equal(page.$('tr-sound').value, 'soft');
	assert.equal(page.$('tr-error-sound').checked, true);
	assert.equal(page.$('tr-hide-stats').checked, true);
	assert.equal(page.root.dataset.keyboard, 'above');
	assert.equal(page.root.dataset.stats, 'hidden');
	assert.equal(page.$('tr-finger-field').hidden, false);
	assert.equal(page.$('tr-text-field').hidden, true);
});

test('stored choices the page does not know are left for the defaults', async () => {
	const page = await openPage({
		prefs: {
			layout: 'gone',
			drill: 'numbers',
			finger: 'xx',
			language: 'de',
			text: 'gone',
			mode: 'lenient',
			native: 'yes',
			equivalences: { ignoreCase: 'yes', ignoreAccents: true, unknown: true },
			keyboard: 'left',
			sound: 'bell',
			errorSound: 'yes',
			hideStats: 'yes'
		}
	});
	assert.deepEqual(page.saved(), {
		...DEFAULTS,
		equivalences: { ...DEFAULTS.equivalences, ignoreAccents: true }
	});
});

test('a storage that is blocked or unreadable keeps no choice and stops nothing', async () => {
	const blocked = await openPage({ blockedStorage: true });
	assert.equal(blocked.$('tr-layout').value, 'ergopti');
	assert.equal(blocked.field().dataset.trainState, 'ready');
	blocked.pick('tr-keyboard-position', 'above');
	assert.equal(blocked.root.dataset.keyboard, 'above');
	const garbled = await openPage({ prefs: '{not json' });
	assert.deepEqual(garbled.saved(), DEFAULTS);
});

test('the address names the layout and the language', async () => {
	const named = await openPage({ search: '?layout=zeta&lang=de', prefs: { layout: 'azerty' } });
	assert.equal(named.$('tr-layout').value, 'zeta');
	assert.equal(named.window._i18n_locale, 'de');
	const unknown = await openPage({ search: '?layout=gone', prefs: { layout: 'azerty' } });
	assert.equal(unknown.$('tr-layout').value, 'azerty');
	assert.equal(unknown.window._i18n_locale, undefined);
	assert.equal((await openPage({ search: '?layout=gone' })).$('tr-layout').value, 'ergopti');
	for (const lang of ['', 'fra', 'f', 'FR', '1fr', 'fr1'])
		assert.equal(
			(await openPage({ search: `?lang=${lang}`, wait: false })).window._i18n_locale,
			undefined,
			`« ${lang} » is no language`
		);
});

test('the page refuses a missing or used root and data it cannot train with', async () => {
	const root = 'typing trainer: mount needs one fresh root';
	await refuses({ before: (window, page) => page.root.remove() }, root);
	await refuses({ before: (window, page) => (page.root.dataset.mounted = 'true') }, root);
	await refuses(
		{ data: (data) => data.layouts.shift() },
		'typing trainer: the library has no ergopti layout'
	);
	const corpus = 'typing trainer: no fr corpus fr_books_words';
	await refuses({ data: (data) => data.corpora.splice(2, 1) }, corpus);
	await refuses({ data: (data) => (data.corpora[2].language = 'en') }, corpus);
	// The editor's list, read on open, is refused for the same reason.
	const origin = 'typing trainer: azerty has the unknown origin attic';
	const reasons = await uncaught(() =>
		refuses({ data: (data) => (data.layouts[2].origin = 'attic') }, origin)
	);
	assert.deepEqual(
		reasons.map((reason) => reason.message),
		[origin]
	);
});

// ============================
// ======= 2/ Lists ===========
// ============================

test('the layouts are grouped by origin, each group sorted by name', async () => {
	const page = await openPage({
		data: (data) =>
			data.layouts.push({ ...data.layouts[2], id: 'abc', name: 'Abc', origin: 'registry' })
	});
	assert.deepEqual(groups(page), [
		[say('layout_analysis.filter.origin_registry'), 'abc=Abc', 'ergopti=Ergopti', 'zeta=Zeta'],
		[say('layout_analysis.filter.origin_reference'), 'azerty=Azerty'],
		[say('.origin_library'), 'slim=Slim', 'thin=Thin']
	]);
	const bare = await openPage({ data: (data) => data.layouts.splice(1) });
	assert.deepEqual(groups(bare), [
		[say('layout_analysis.filter.origin_registry'), 'ergopti=Ergopti']
	]);
});

test('each choice is listed in its order, in its own words', async () => {
	const page = await openPage();
	const worded = (family, names) => names.map((name) => [name, say(`.${family}.${name}`)]);
	assert.deepEqual(
		page.list('tr-drill'),
		worded('drill', [
			'home_row',
			'top_row',
			'bottom_row',
			'left_hand',
			'right_hand',
			'finger',
			'bigrams',
			'words_100',
			'words_1000',
			'text'
		])
	);
	assert.deepEqual(page.list('tr-language'), worded('language', ['fr']));
	assert.deepEqual(page.list('tr-mode'), worded('mode', ['strict', 'insert']));
	assert.deepEqual(
		page.list('tr-keyboard-position'),
		worded('keyboard_position', ['below', 'above', 'hidden'])
	);
	assert.deepEqual(
		page.list('tr-sound'),
		worded('sound', ['off', 'typewriter', 'mechanical', 'soft'])
	);
	// The thumbs only press Space; no key of this fingering is the right little finger's.
	assert.deepEqual(
		page.list('tr-finger'),
		worded('finger', ['lp', 'lr', 'lm', 'li', 'ri', 'rm', 'rr'])
	);
	// Public-domain literature of the language, with its text.
	assert.deepEqual(page.list('tr-text-source'), [
		['fr_swann', 'Swann'],
		['fr_bovary', 'Bovary']
	]);
});

test('the finger list follows the layout, on its first finger without a left index', async () => {
	const page = await openPage();
	page.pick('tr-layout', 'zeta');
	assert.deepEqual(
		page.list('tr-finger').map(([finger]) => finger),
		['ri', 'rm', 'rp']
	);
	assert.equal(page.$('tr-finger').value, 'ri');
	assert.equal(page.saved().finger, 'ri');
	// A finger both layouts have is kept.
	page.pick('tr-layout', 'ergopti');
	assert.equal(page.$('tr-finger').value, 'ri');
});

test("the finger stored for the layout on open is read with that layout's fingering", async () => {
	const page = await openPage({ prefs: { layout: 'zeta', finger: 'rp' } });
	assert.equal(page.$('tr-finger').value, 'rp');
	assert.equal(page.saved().finger, 'rp');
});

// ============================
// ======= 3/ Strings =========
// ============================

test('the markup, the title and the board are worded, again when the strings change', async () => {
	const page = await openPage();
	const nodes = page.root.querySelectorAll('[data-i18n]');
	assert.ok(nodes.length > 25, 'the page has its labels');
	for (const node of nodes) assert.equal(node.textContent, say(node.dataset.i18n));
	assert.equal(page.document.title, say('.title'));
	assert.equal(page.text('tr-board-title'), say('.board_title', { name: 'Ergopti' }));

	const before = page.board.updates.length;
	Object.assign(page.window._i18n_strings, {
		'typing_trainer.title': 'Trainer',
		'typing_trainer.board_title': 'Board of {name}',
		'typing_trainer.mode.strict': 'Strict',
		'typing_trainer.stat.wpm': 'Speed',
		'layout_analysis.filter.origin_registry': 'Ours',
		'keyviz.tap': 'touch'
	});
	page.document.dispatch('i18n:applied');
	assert.equal(page.document.title, 'Trainer');
	assert.equal(page.root.querySelector('h1').textContent, 'Trainer');
	assert.equal(page.text('tr-board-title'), 'Board of Ergopti');
	assert.equal(page.list('tr-mode')[0][1], 'Strict');
	assert.equal(groups(page)[0][0], 'Ours');
	assert.equal(page.$('tr-stats').querySelector('dt').textContent, 'Speed');
	assert.equal(page.board.updates.length, before + 1);
	const change = page.board.updates.at(-1);
	assert.deepEqual(Object.keys(change.options), ['labels']);
	assert.equal(change.options.labels.tap, 'touch');
});

test("the board's words come from the catalogue's keyviz keys, one by one", async () => {
	const page = await openPage({
		before(window) {
			delete window._i18n_strings['keyviz.hold'];
			// A family of words is never replaced by one word of its name.
			window._i18n_strings['keyviz.layers'] = 'layers';
		}
	});
	const { labels } = plain(page.board.mounts[0].config.options);
	const family = (name, words) =>
		Object.fromEntries(words.map((word) => [word, say(`keyviz.${name}.${word}`)]));
	assert.deepEqual(labels.hands, family('hand', ['left', 'right']));
	assert.deepEqual(labels.fingers, family('finger', ['pinky', 'ring', 'middle', 'index', 'thumb']));
	assert.equal(labels.layers.shift_option, say('keyviz.layer.shift_option'));
	assert.equal(labels.legends.caps_lock, say('keyviz.legend.caps_lock'));
	assert.equal(Object.hasOwn(labels, 'hold'), false, 'a missing word is left to keyviz');
	assert.equal(labels.finger, say('keyviz.finger_label'));
	assert.equal(labels.deadKeyOpen, say('keyviz.dead_key_open'));
	assert.equal(labels.tableDeadCaption, say('keyviz.table_dead_caption'));
	const single = Object.keys(DEFAULT_LABELS).filter(
		(name) => typeof DEFAULT_LABELS[name] === 'string'
	);
	assert.deepEqual(
		Object.keys(labels).sort(),
		[...single.filter((name) => name !== 'hold'), 'fingers', 'hands', 'layers', 'legends'].sort()
	);
});

test('without its strings yet, the page shows its keys and the board its own words', async () => {
	const page = await openPage({ before: (window) => delete window._i18n_strings });
	assert.equal(page.document.title, 'typing_trainer.title');
	assert.deepEqual(plain(page.board.mounts[0].config.options.labels), {
		layers: {},
		legends: {},
		hands: {},
		fingers: {}
	});
});

// ============================
// ======= 4/ Settings ========
// ============================

test('a drill shows its own field, is stored and starts a new text', async () => {
	const page = await openPage({ text: 'sa.' });
	assert.equal(page.$('tr-text-field').hidden, false);
	page.pick('tr-drill', 'finger');
	assert.equal(page.$('tr-finger-field').hidden, false);
	assert.equal(page.$('tr-text-field').hidden, true);
	assert.equal(page.saved().drill, 'finger');
	assert.equal(page.field().disabled, true, 'the old text is no longer typed');
	await settle();
	assert.match(page.progress().join(''), /^[t ]+$/, 'the left index types t');
	page.pick('tr-finger', 'lp');
	assert.equal(page.saved().finger, 'lp');
	await settle();
	assert.match(page.progress().join(''), /^[ab ]+$/, 'the left little finger types a and b');
	page.pick('tr-drill', 'text');
	assert.equal(page.$('tr-text-field').hidden, false);
	await settle();
	assert.equal(page.progress().join(''), 'sa.');
	page.texts['texts/fr_bovary.txt'] = 'et.';
	page.pick('tr-text-source', 'fr_bovary');
	assert.equal(page.saved().text, 'fr_bovary');
	await settle();
	assert.equal(page.progress().join(''), 'et.');
});

test('the language is stored and starts a new text', async () => {
	const page = await openPage();
	page.random = () => 0.5;
	page.pick('tr-language', 'fr');
	assert.equal(page.field().disabled, true);
	assert.equal(page.saved().language, 'fr');
	await settle();
	assert.equal(page.progress().join('').slice(0, 5), 'sa sa');
});

test('the error mode starts the same text again', async () => {
	const page = await openPage({ text: 'ab.' });
	page.press('KeyA');
	assert.deepEqual(page.progress(), ['a', '', 'b', '.']);
	page.pick('tr-mode', 'insert');
	assert.equal(page.saved().mode, 'insert');
	assert.deepEqual(page.progress(), ['', '', 'a', 'b.']);
	page.press('KeyD');
	assert.deepEqual(page.progress(), ['', 'e', 'a', 'b.'], 'a wrong character is shown');
	// Before any text there is nothing to start again.
	const early = await openPage({ wait: false });
	early.pick('tr-mode', 'insert');
	assert.equal(early.saved().mode, 'insert');
	await settle();
	assert.equal(early.field().disabled, false);
});

test('the system toggle is stored and starts the same text again', async () => {
	const page = await openPage({ text: 'ab.' });
	page.press('KeyA');
	page.pick('tr-native', true);
	assert.equal(page.saved().native, true);
	assert.deepEqual(page.progress(), ['', '', 'a', 'b.']);
	page.pick('tr-native', false);
	assert.equal(page.saved().native, false);
	const early = await openPage({ wait: false });
	early.pick('tr-native', true);
	assert.equal(early.saved().native, true);
	await settle();
});

test('each equivalence is stored alone and judges a new text', async () => {
	for (const [name, id] of Object.entries(CHECKBOXES)) {
		const page = await openPage();
		const on = !DEFAULTS.equivalences[name];
		page.pick(id, on);
		assert.deepEqual(page.saved().equivalences, { ...DEFAULTS.equivalences, [name]: on });
		assert.equal(page.field().disabled, true, `${name}: a new text is written`);
		await settle();
		assert.equal(page.field().disabled, false);
	}
	// The no-break space of the text is typed with Space, until asked otherwise.
	const page = await openPage({ text: 'a\u00a0b.' });
	assert.equal(page.progress().join(''), 'a\u00a0b.');
	page.pick('tr-nbsp', false);
	await settle();
	assert.equal(page.text('tr-error'), say('.error.no_typable_passage'));
});

test('the keyboard place and the live measures change at once, the text left alone', async () => {
	const page = await openPage({ text: 'ab.' });
	page.press('KeyA');
	page.pick('tr-keyboard-position', 'hidden');
	assert.equal(page.root.dataset.keyboard, 'hidden');
	assert.equal(page.saved().keyboard, 'hidden');
	page.pick('tr-hide-stats', true);
	assert.equal(page.root.dataset.stats, 'hidden');
	assert.equal(page.saved().hideStats, true);
	page.pick('tr-hide-stats', false);
	assert.equal(page.root.dataset.stats, 'shown');
	assert.equal(page.saved().hideStats, false);
	page.pick('tr-error-sound', true);
	assert.equal(page.saved().errorSound, true);
	assert.deepEqual(page.progress(), ['a', '', 'b', '.']);
});

test('the list about to be read loads the layouts that are only names', async () => {
	const page = await openPage();
	assert.deepEqual(page.wanted(), []);
	page.$('tr-layout').focus();
	assert.deepEqual(page.wanted(), ['../layout_analysis/_generated/layouts.js']);
});

// ============================
// ======= 5/ Board ===========
// ============================

test("the board is mounted once with the layout's keys, then updated", async () => {
	const page = await openPage();
	assert.equal(page.board.mounts.length, 1);
	const { container, config } = page.board.mounts[0];
	assert.equal(container, page.$('tr-board'));
	assert.equal(config.model.name, 'Ergopti');
	assert.deepEqual(plain(config.model.keys.KeyA.base), { kind: 'text', text: 'a' });
	assert.equal(config.geometry, getGeometry('iso'));
	const { labels, ...options } = plain(config.options);
	assert.equal(typeof labels, 'object');
	assert.deepEqual(options, {
		name: 'Ergopti',
		slots: ['base', 'shift'],
		keycap: true,
		deadKey: null,
		keys: { Space: { caption: 'Ergopti' } }
	});
	const { look, magnifier, legend, table, colorLegend } = config;
	assert.deepEqual(
		[look, magnifier, legend, table, colorLegend],
		['classic', false, false, false, 'fingers']
	);

	page.paint();
	const before = page.board.updates.length;
	page.pick('tr-layout', 'zeta');
	assert.equal(page.board.mounts.length, 1);
	assert.equal(page.board.updates.length, before + 1);
	const change = page.board.updates.at(-1);
	assert.deepEqual(Object.keys(change).sort(), ['geometry', 'look', 'model', 'options']);
	assert.equal(change.geometry, getGeometry('ansi'));
	assert.equal(change.options.name, 'Zeta');
	assert.deepEqual(
		plain(change.options.keys),
		{ Space: { caption: 'Zeta' } },
		'no mark of the old text'
	);
	assert.equal(page.text('tr-board-title'), say('.board_title', { name: 'Zeta' }));
	page.pick('tr-layout', 'azerty');
	assert.equal(page.board.updates.at(-1).geometry, getGeometry('iso'));
});

test('the accessibility menu gives the board its contrast look, and takes it back', async () => {
	const page = await openPage();
	page.rootAttribute('data-a11y-contrast', 'high');
	assert.deepEqual(plain(page.board.updates.at(-1)), { look: 'contrast' });
	page.pick('tr-layout', 'azerty');
	assert.equal(page.board.updates.at(-1).look, 'contrast');
	page.rootAttribute('data-a11y-contrast', 'normal');
	assert.deepEqual(plain(page.board.updates.at(-1)), { look: 'classic' });
	// Before the board is there, the change is read when it is mounted.
	const early = await openPage({ search: '?layout=thin' });
	early.rootAttribute('data-a11y-contrast', 'high');
	assert.equal(early.board.mounts.length, 0);
	await early.layoutsArrive();
	assert.equal(early.board.mounts[0].config.look, 'contrast');
});

test('a layout with an unknown board or fingering is refused by name', async () => {
	const page = await openPage({
		data(data) {
			data.layouts[1].geometry = 'round';
			data.layouts[2].fingering = 'feet';
		}
	});
	await assert.rejects(page.pick('tr-layout', 'zeta').results[0], {
		message: 'typing trainer: zeta has the unknown board round'
	});
	await assert.rejects(page.pick('tr-layout', 'azerty').results[0], {
		message: 'typing trainer: no fingering feet'
	});
	await assert.rejects(page.pick('tr-layout', 'gone').results[0], {
		message: 'typing trainer: no layout '
	});
});
