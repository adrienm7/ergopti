// tools/test/outside_lots/pages/small_page_parts.test.cjs

/**
 * ==============================================================================
 * MODULE: Small Page Parts Test
 * DESCRIPTION:
 * The parts the smaller windows are made of, each alone: what home row keys
 * write in the settings, what the hotstring palette folds, remembers, draws and
 * sends, how files of another program are read, and what a remap becomes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { pageScripts, plain } = require('../support/page_scripts.cjs');

// ================================
// ======= 1/ Home row keys =======
// ================================

const BOARD = {
	fingers: { left: ['KeyA', 'KeyS'], right: ['KeyJ'] },
	hands: { left: ['KeyA', 'KeyS', 'KeyT'], right: ['KeyJ', 'KeyY'] },
	presets: {
		first: { left: [], 0: 'ctrl', 1: 'alt' },
		second: { 0: 'alt', 1: 'ctrl' }
	},
	default_preset: { linux: 'first', windows: 'second' },
	defaults: {
		enabled: false,
		layer_one_shots: true,
		one_shot_hand: 'any',
		opposite_hand: true,
		hold_ms: 200,
		prior_idle_ms: 100,
		quick_tap_ms: 50
	}
};
const homeRow = () => pageScripts(['home_row/model.js'])('HomeRowModel');
const HANDS = { KeyA: 'left', KeyS: 'left', KeyT: 'left', KeyJ: 'right', KeyY: 'right' };
const FIRST = { KeyA: 'ctrl', KeyS: 'alt', KeyJ: 'ctrl' };

test('home row keys write only what differs from the defaults', () => {
	const model = homeRow();
	assert.deepEqual(plain(model.keysOf(BOARD, 'first')), FIRST);
	assert.deepEqual(plain(model.boardHands(BOARD)), HANDS);
	const settings = (change) => ({ ...BOARD.defaults, keys: FIRST, hands: HANDS, ...change });
	const stored = (change, platform = 'linux') =>
		plain(model.stored(settings(change), BOARD, platform));
	assert.deepEqual(stored({}), {});
	const changed = {
		enabled: true,
		layer_one_shots: false,
		one_shot_hand: 'other',
		opposite_hand: false,
		hold_ms: 1,
		prior_idle_ms: 2,
		quick_tap_ms: 3
	};
	for (const [name, value] of Object.entries(changed))
		assert.deepEqual(stored({ [name]: value }), { [name]: value });
	// The same keys are the other system's own order, or one to name.
	assert.deepEqual(stored({}, 'windows'), { preset: 'first' });
	assert.deepEqual(stored({ keys: { KeyA: 'alt', KeyS: 'ctrl', KeyJ: 'alt' } }), {
		preset: 'second'
	});
	assert.deepEqual(stored({ keys: { KeyA: 'shift' } }), {
		keys: { KeyA: 'shift', KeyS: '', KeyJ: '' }
	});
	assert.deepEqual(stored({ hands: { ...HANDS, KeyT: 'right' } }), { hands: { KeyT: 'right' } });
});

test('an order is known by its keys, an empty key being none', () => {
	const model = homeRow();
	assert.equal(model.orderOf(BOARD, { ...FIRST, KeyT: '' }), 'first');
	assert.equal(model.orderOf(BOARD, { ...FIRST, KeyT: 'shift' }), null);
	assert.equal(model.orderOf(BOARD, {}), null);
	assert.equal(model.same({ a: '' }, {}), true);
	assert.equal(model.same({}, { a: 'x' }), false);
	assert.equal(model.same({ a: 'x' }, { a: 'x' }), true);
});

test('the hands of a fingering profile are read, and nothing from another text', () => {
	const model = homeRow();
	const read = (value) =>
		plain(model.handsOfProfile(typeof value === 'string' ? value : JSON.stringify(value), BOARD));
	for (const nothing of ['text', {}, { profiles: {} }, { profiles: { a: null, b: {} } }])
		assert.equal(read(nothing), null);
	const fingers = { KeyT: 'r_index', KeyJ: 'l_index', KeyY: 'thumb', KeyA: 'l_pinky', KeyZ: 'l_x' };
	assert.deepEqual(read({ profiles: { a: {}, b: { fingers }, c: { fingers: {} } } }), {
		...HANDS,
		KeyT: 'right',
		KeyJ: 'left'
	});
	assert.deepEqual(read({ profiles: { a: { fingers: { KeyT: 'middle_r' } } } }), HANDS);
});

// =======================================
// ======= 2/ Palette: the search ========
// =======================================

const search = () =>
	pageScripts(['text', 'history'].map((name) => `hotstring_palette/search/${name}.js`))(
		'HOTSTRING_PALETTE_SEARCH_PARTS'
	);

test('a search reads like what it matches', () => {
	const { fold, triggerWord, wordOf } = search();
	assert.equal(fold('ÉÇ Œuf Æ ß Ø Ł Đ ı'), 'ec oeuf ae ss o l d i');
	assert.equal(fold('Œœ'), 'oeoe');
	assert.deepEqual([fold(null), fold(undefined), fold(0)], ['', '', '0']);
	assert.equal(fold('\u0300\u036f\u0370'), '\u0371');
	assert.equal(triggerWord(' É-2★ю '), 'e2ю');
	assert.equal(wordOf('--a--b--'), 'ab');
});

test('a pause is a word and a time of a day at most', () => {
	const { pauseMinutes, PAUSE_MAX_MINUTES } = search();
	assert.equal(PAUSE_MAX_MINUTES, 1440);
	const minutes = (query, words = ['pause', 'Arrêt']) => pauseMinutes(query, words);
	for (const [query, value] of [
		['pause 15', 15],
		[' PAUSE  15m ', 15],
		['arret 15min', 15],
		['pause 1h', 60],
		['pause 24h', 1440],
		['pause 1440', 1440],
		['pause 1', 1],
		['pause 1441', null],
		['pause 25h', null],
		['pause 0', null],
		['pause 00015', null],
		['pause 15s', null],
		['pause x15', null],
		['pause', null],
		['pause 15 m', null],
		['stop 15', null],
		['15', null]
	])
		assert.equal(minutes(query), value, query);
	assert.equal(pauseMinutes('pause 15', undefined), null);
});

test('the searches kept are the last twenty, each once', () => {
	const { remember, HISTORY_LIMIT } = search();
	assert.equal(HISTORY_LIMIT, 20);
	const kept = (...given) => plain(remember(...given));
	assert.deepEqual(kept(['a', 'b'], ' b '), ['b', 'a']);
	assert.deepEqual(kept(['a', ' ', '', 7, null, 'c'], ''), ['a', 'c']);
	assert.deepEqual(kept(undefined, undefined), []);
	assert.deepEqual(kept(null, 'a'), ['a']);
	const many = Array.from({ length: 25 }, (_, index) => `s${index}`);
	assert.deepEqual(kept(many, 'new'), ['new', ...many.slice(0, 19)]);
});

// ====================================
// ======= 3/ Palette: the page =======
// ====================================

/** A node that records what a page does to it. */
function node(tag) {
	return {
		tag,
		children: [],
		dataset: {},
		attributes: {},
		listeners: {},
		set textContent(text) {
			this.text = text;
			this.children = [];
		},
		get textContent() {
			return this.text;
		},
		appendChild(child) {
			this.children.push(child);
		},
		append(child) {
			this.children.push(child);
		},
		setAttribute(name, value) {
			this.attributes[name] = value;
		},
		removeAttribute(name) {
			delete this.attributes[name];
		},
		addEventListener(type, call) {
			this.listeners[type] = call;
		}
	};
}

/** The palette's page parts, on nodes made as they are asked for. */
function palette(state, more = {}) {
	const nodes = {};
	const el = (id) => (nodes[id] ??= node(id));
	const page = {
		el,
		state,
		active: 0,
		query: '',
		history: ['past'],
		busy: false,
		posted: [],
		shown: [],
		t: (key) => `t:${key}`,
		fill: (key, value) => `${key}=${value}`,
		pauseWords: () => ['pause'],
		results: () => page.shown,
		post: (message) => page.posted.push(plain(message)),
		pauseRow: (minutes) => `pause ${minutes}`,
		resultRow: (entry, index) => `${index}:${entry.id}`,
		...more
	};
	pageScripts(
		[
			...['text', 'query', 'match', 'commands', 'history'].map((name) => `search/${name}`),
			...['search', 'page/view', 'page/choice']
		].map((name) => `hotstring_palette/${name}.js`),
		{ HOTSTRING_PALETTE_PAGE: page, document: { createElement: node } }
	);
	return { page, nodes };
}
const STATE = {
	session: 's1',
	categories: [
		{ id: 'symbols', label: 'Symbols' },
		{ id: 'synonyms', label: 'Synonyms' }
	],
	keys: { modifier_label: 'Ctrl' }
};
const entries = (...ids) => ids.map((id) => ({ id }));

test('the palette draws what the search found, and names the active one', () => {
	const { page, nodes } = palette(STATE);
	page.shown = entries('a', 'b');
	page.active = 5;
	let into;
	page.el('result-1').scrollIntoView = (given) => (into = plain(given));
	page.render();
	assert.equal(page.active, 1);
	assert.deepEqual(nodes.results.children, ['0:a', '1:b']);
	assert.equal(nodes.status.text, 'hotstring_palette.count=2');
	assert.deepEqual(into, { block: 'nearest' });
	assert.deepEqual(nodes.results.attributes, { 'aria-activedescendant': 'result-1' });
	assert.deepEqual(nodes.search.attributes, {}, 'the field points once it moved');
	page.fieldPoints = true;
	page.active = -3;
	page.render();
	assert.equal(page.active, 0);
	assert.deepEqual(nodes.search.attributes, { 'aria-activedescendant': 'result-0' });
	assert.deepEqual(nodes.results.children, ['0:a', '1:b'], 'drawn anew, not twice');
	page.shown = [];
	page.render();
	assert.deepEqual([page.active, nodes.status.text], [0, 't:hotstring_palette.no_match']);
	assert.deepEqual([nodes.search.attributes, nodes.results.attributes], [{}, {}]);
	page.query = 'pause 15';
	page.render();
	assert.deepEqual(nodes.results.children, ['pause 15']);
	assert.equal(nodes.status.text, '');
	assert.deepEqual(nodes.results.attributes, { 'aria-activedescendant': 'result-pause' });
	page.state = { ...STATE, notice: 'refused' };
	page.render();
	assert.equal(nodes.status.text, 't:refused');
	page.state = null;
	page.render();
	assert.equal(nodes.status.text, '');
});

test('the pills offer the categories a « # » begins', () => {
	const { page, nodes } = palette(STATE);
	page.query = '#sy';
	page.render();
	const [label, ...pills] = nodes.pills.children;
	assert.equal(label, nodes['pills-label']);
	assert.equal(nodes.pills.hidden, false);
	assert.deepEqual(
		pills.map((pill) => [pill.tag, pill.type, pill.className, pill.dataset.id, pill.text]),
		[
			['button', 'button', 'pill first', 'symbols', '#Symbols'],
			['button', 'button', 'pill', 'synonyms', '#Synonyms']
		]
	);
	page.query = 'word';
	page.render();
	assert.deepEqual([nodes.pills.hidden, nodes.pills.children.length], [true, 1]);
	page.state = null;
	page.query = '#sy';
	page.render();
	assert.equal(nodes.pills.hidden, true);
	page.renderHint();
	assert.equal(nodes.hint.text, '');
	page.state = STATE;
	page.renderHint();
	assert.equal(nodes.hint.text, 'hotstring_palette.hint=Ctrl');
});

test('the palette sends one action, with its session and its history', () => {
	const sent = (act, more = {}, state = STATE) => {
		const { page } = palette(state, more);
		page.shown = entries('a', 'b');
		page.active = 1;
		act(page);
		assert.equal(page.busy, page.posted.length > 0 || more.busy === true);
		act(page);
		return page.posted;
	};
	const history = ['word', 'past'];
	assert.deepEqual(
		sent((page) => page.act('copy', { id: 'x' }), { query: 'word' }),
		[{ action: 'copy', session: 's1', id: 'x', history }]
	);
	assert.deepEqual(
		sent((page) => page.choose(), { query: 'word' }),
		[{ action: 'insert', session: 's1', id: 'b', history }]
	);
	assert.deepEqual(
		sent((page) => page.choose(), { query: 'pause 2h' }),
		[{ action: 'pause', session: 's1', minutes: 120, history: ['past'] }]
	);
	assert.deepEqual(
		sent((page) => page.cancel(), { query: 'word' }),
		[{ action: 'cancel', session: 's1', history: ['past'] }]
	);
	assert.deepEqual(
		sent((page) => page.cancel(), {}, null),
		[{ action: 'cancel', session: '', history: ['past'] }]
	);
	for (const act of [(page) => page.act('copy', { id: 'x' }), (page) => page.choose()]) {
		assert.deepEqual(sent(act, {}, null), []);
		assert.deepEqual(sent(act, { busy: true }), []);
	}
	assert.deepEqual(
		sent((page) => page.cancel(), { busy: true }),
		[]
	);
	assert.deepEqual(
		sent((page) => page.act('copy', undefined)),
		[]
	);
});

// ===================================================
// ======= 4/ Hotstrings of another program ==========
// ===================================================

/** Parts of the import, with what they ask of the others. */
function imports(files, parts = {}) {
	pageScripts(
		files.map((name) => `hotstring_import/${name}.js`),
		{ HOTSTRING_IMPORT_PARTS: parts }
	);
	return parts;
}

test('a category becomes a name of its own, a trigger one that is free', () => {
	const { foldName, sectionId, freeTrigger } = imports(['plan/names']);
	assert.equal(foldName('  Éte -- 2024! '), 'ete 2024');
	assert.deepEqual([foldName(''), foldName(null)], ['', '']);
	const taken = new Set(['mail']);
	const ids = ['Mail Pro', 'mail', 'Mail', '★', '★', 'a b c'].map((name) => sectionId(name, taken));
	assert.deepEqual(ids, ['mail_pro', 'mail_2', 'mail_3', 'imported', 'imported_2', 'a_b_c']);
	assert.ok(ids.every((id) => taken.has(id)));
	assert.equal(freeTrigger('x', new Set(['x', 'x2', 'x3'])), 'x4');
	assert.equal(freeTrigger('x', new Set()), 'x2');
});

test('a source is its files, or the ones of its only archive', () => {
	let decoded = 0;
	const archive = {
		'b/one.TXT': [1],
		'__MACOSX/b': [2],
		'b/': [],
		'a.tar.gz': [3],
		'.hidden': [4]
	};
	const parts = imports(['readers/files'], {
		isZip: (bytes) => bytes[0] === 'zip',
		deps: { zip: () => ({ unzipSync: () => archive }) },
		decodeText: (bytes) => {
			decoded += 1;
			return { text: `text ${bytes}`, replaced: bytes[0] === 4 };
		}
	});
	const of = (entries) => {
		const { name, files } = parts.makeSource('Mine', entries);
		assert.equal(name, 'Mine');
		return files;
	};
	const zip = { path: 'all.zip', bytes: ['zip'] };
	const files = of([zip]);
	assert.deepEqual(
		plain(files.map(({ path, name, extension, bytes }) => [path, name, extension, bytes])),
		[
			['.hidden', '.hidden', '', [4]],
			['a.tar.gz', 'a.tar.gz', 'gz', [3]],
			['b/one.TXT', 'one.TXT', 'txt', [1]]
		]
	);
	assert.equal(decoded, 0, 'nothing is read before it is asked for');
	assert.deepEqual([files[0].text, files[0].replaced, files[0].text], ['text 4', true, 'text 4']);
	assert.deepEqual([files[2].replaced, files[2].text, decoded], [false, 'text 1', 2]);
	assert.deepEqual(plain(of([zip, { path: 'x', bytes: [5] }]).map(({ path }) => path)), [
		'all.zip',
		'x'
	]);
	assert.deepEqual(plain(of([])), []);
});

test('rich text becomes the text a hotstring types', () => {
	let asked;
	const { htmlToText } = imports(['readers/html'], {
		decodeEntities: (text, options) => {
			asked = plain(options);
			return text.replaceAll('&lt;', '<');
		}
	});
	for (const [html, text] of [
		['<p>one</p><p>two</p>', 'one\ntwo'],
		['one<br>two<BR />three', 'one\ntwo\nthree'],
		['<div>a</div><h1>b</h1><h7>c</h7><table><tr><td>d</td></tr></table>e', 'a\nb\ncd\ne'],
		['<ul><li class="x">one</li><li>two</li></ul>', '• one\n• two'],
		['<link rel="x">kept', 'kept'],
		['<a href="https://x">words <b>here</b></a>', 'words here (https://x)'],
		["<A title='t' HREF = 'https://x'> https://x </A>", 'https://x'],
		['<a href="https://x"> <img> </a>', 'https://x'],
		['<abbr href="x">y</abbr>', 'y'],
		['<style>\nx{}\n</style><script>1</script>a<head><title>t</title></head>', 'a'],
		['a<br><br><br><br>b', 'a\n\nb'],
		['<br><br>a<br>', 'a'],
		['&lt;b> stays', '<b> stays']
	])
		assert.equal(htmlToText(html), text, html);
	assert.deepEqual(asked, { nbsp: '\u00a0' });
});

/** The import dialog's shared parts, on a document of its own. */
function wizard(more = {}) {
	const nodes = {};
	const document = {
		createElement: (tag) => Object.assign(node(tag), more.element),
		getElementById: (id) => (nodes[id] ??= node(id)),
		...more.document
	};
	const parts = pageScripts(['hotstring_import/wizard/page.js'], {
		document,
		navigator: more.navigator ?? {},
		HotstringEditorPort: {
			t: (key) => ({ one: 'a {x} b {x} {y}', 'import.copy_failed': 'failed' })[key]
		}
	})('HOTSTRING_IMPORT_WIZARD_PARTS');
	return { parts, nodes, document };
}

test('the import dialog builds its elements and fills its words', () => {
	const { parts, nodes } = wizard();
	const { state, t, el, rowKey, button, announce } = parts;
	assert.deepEqual(
		[state.sources, state.unread, state.planned, state.lastImport, state.built].map(plain),
		[[], [], null, null, false]
	);
	assert.deepEqual([state.renamed.size, state.excluded.size], [0, 0]);
	assert.deepEqual(
		[parts.MODAL_ID, parts.CHOOSE_FILES_ID],
		['import-modal', 'import-choose-files']
	);
	assert.equal(rowKey(2, { where: 'w', trigger: 't' }), '2\u0000w\u0000t');
	assert.equal(t('one', { x: 1, y: '{x}' }), 'a 1 b 1 {x}');
	assert.equal(t('one'), 'a {x} b {x} {y}');
	assert.throws(() => t('none'), { message: 'hotstring import: missing locale key none' });
	const click = () => {};
	const made = el(
		'div',
		{
			text: 'words',
			on: { click },
			className: 'c',
			hidden: true,
			title: 'T',
			a: null,
			b: undefined,
			c: false,
			d: 0
		},
		['one', null, 'two']
	);
	assert.equal(made.tag, 'div');
	assert.deepEqual([made.text, made.className], ['words', 'c']);
	assert.deepEqual(made.attributes, { hidden: '', title: 'T', d: 0 });
	assert.deepEqual([made.children, made.listeners.click], [['one', 'two'], click]);
	assert.deepEqual(el('p').children, []);
	const small = button('Go', click);
	assert.deepEqual(
		[small.tag, small.attributes, small.className, small.text, small.listeners.click],
		['button', { type: 'button' }, 'btn btn-sm btn-s', 'Go', click]
	);
	const big = button('Go', click, { className: 'btn', id: 'x' });
	assert.deepEqual([big.className, big.attributes.id], ['btn', 'x']);
	announce('said');
	assert.equal(nodes['import-status'].text, 'said');
});

test('a copy goes through the clipboard, else through a selected field', async () => {
	const copied = [];
	const good = wizard({
		navigator: { clipboard: { writeText: async (text) => void copied.push(text) } }
	});
	await good.parts.copy('mine', 'done');
	assert.deepEqual([copied, good.nodes['import-status'].text], [['mine'], 'done']);
	for (const works of [true, false]) {
		const did = [];
		const { parts, nodes } = wizard({
			element: {
				select() {
					did.push(['select', this.value]);
				},
				remove: () => did.push(['remove'])
			},
			document: {
				activeElement: works ? { focus: () => did.push(['focus']) } : null,
				execCommand(name) {
					did.push([name]);
					return works;
				}
			}
		});
		await parts.copy('mine', 'done');
		assert.deepEqual(did, [
			['select', 'mine'],
			['copy'],
			['remove'],
			...(works ? [['focus']] : [])
		]);
		assert.equal(nodes['import-status'].text, works ? 'done' : 'failed');
		const [field] = nodes['import-modal'].children;
		assert.deepEqual(
			[field.tag, field.className, field.attributes],
			['textarea', 'theme-sr-only', { 'aria-hidden': 'true' }]
		);
	}
});

// ==========================================
// ======= 5/ Remaps of another program =====
// ==========================================

test('a remap becomes a setting of ours, or says why not', () => {
	const parts = {
		KEY_TAP_ACTIONS: { escape: 'tap_escape', other: 'unknown' },
		REASON: { LAYER_NOT_AVAILABLE: 'layer', HOLD_NOT_AVAILABLE: 'hold' }
	};
	pageScripts(['remap_import/core/settings.js'], { REMAP_IMPORT_PARTS: parts });
	const catalog = {
		actions: new Set(['tap_escape', 'copy']),
		layers: new Set(['nav']),
		modifiers: new Set(['ctrl', 'shift', 'alt'])
	};
	const tap = (key, action) => parts.tapAction({ key, tap: action }, catalog);
	assert.equal(tap('caps', 'caps'), '');
	assert.equal(tap('caps', 'escape'), 'tap_escape');
	assert.equal(tap('caps', 'other'), undefined);
	assert.equal(tap('caps', 'copy'), 'copy');
	assert.equal(tap('caps', 'none'), 'none');
	const hold = (value) => plain(parts.holdSetting(value, catalog));
	assert.deepEqual(hold(null), { setting: { hold_modifier: '' } });
	assert.deepEqual(hold({ layer: 'nav' }), { setting: { hold_layer: 'nav' } });
	assert.deepEqual(hold({ layer: '' }), { reason: 'layer' });
	for (const odd of [{}, { modifiers: [] }, { modifiers: ['ctrl', 'hyper'] }])
		assert.deepEqual(hold(odd), { reason: 'hold' });
	assert.deepEqual(hold({ modifiers: ['alt', 'ctrl'] }), {
		setting: { hold_modifier: 'ctrl+alt' }
	});
});
