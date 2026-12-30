// tools/test/web-layout-editor-mutation/test-mutation-layout-board-reader.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Board Reader Tests
 * DESCRIPTION:
 * What the layout editor shows on the keys of a layer such as the navigation
 * one: board_keys.js runs in a vm context with the real editor model, layer
 * model and layer actions.
 *
 * WHAT IS CHECKED:
 * 1. A key's mapping: the edited system's own, else the shared one, else, when
 *    all systems are edited, this computer's.
 * 2. The keys that hold the drawn layer.
 * 3. The sign, words, name and corner character of an action or a sent key.
 * 4. The keys offered under a board that does not draw them or draws them too
 *    small, and when the Esc and F row is drawn.
 * 5. The character the magnifier shows.
 * 6. On all systems, the mark and the words of a key some systems map otherwise.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');

const context = vm.createContext({ document: { addEventListener() {} } });
context.window = context;
for (const [file, name] of [
	['layer_editor/_generated/layer_data.js', 'LAYER_EDITOR_DATA'],
	['layer_editor/layer_model.js', 'LayerModel'],
	['layout_editor/editor_model.js', 'LayoutEditorModel'],
	['layout_editor/board_keys.js', 'LayoutEditorBoardKeys']
]) {
	const filename = shared('ui', ...file.split('/'));
	vm.runInContext(`${fs.readFileSync(filename, 'utf8')}\nthis.${name} = ${name};`, context, {
		filename
	});
}
const Board = context.LayoutEditorBoardKeys;
const ACTIONS = context.LAYER_EDITOR_DATA.actions;
const plain = (value) => (value === null ? null : JSON.parse(JSON.stringify(value)));
// A catalogue label starts with its icon, as the shipped ones do.
const t = (key, values) =>
	key.startsWith('sg_actions.') ? `↑ ${key}` : `«${key}${values ? ` ${values.systems}` : ''}»`;

const KEYS = [
	{ kind: 'key', code: 'KeyA', character: true, geometry: {} },
	{ kind: 'key', code: 'KeyB', character: true, geometry: {} },
	{ kind: 'key', code: 'Tab', geometry: {} },
	{ kind: 'key', code: 'CapsLock', geometry: {} },
	{ kind: 'key', code: 'ArrowUp', geometry: {} },
	{ kind: 'key', code: 'MediaPlay' },
	{ kind: 'button', code: 'MouseLeft', geometry: {} }
];
const NAMES = { KeyA: 'a', KeyB: '𝛼', Tab: 't', CapsLock: 'Caps' };

const document_ = () => ({
	layers: [
		{ id: 'base', required: [], keys: { KeyA: { action: 'arrow_up' } } },
		{
			id: 'nav',
			required: ['navmod'],
			keys: { KeyA: { text: 'shared' }, KeyB: { text: 'both' } },
			platform_keys: {
				windows: { KeyB: { text: 'win' }, Tab: { text: 'wintab' } },
				linux: { CapsLock: { text: 'lin' } }
			}
		}
	],
	modifiers: [
		{ id: 'navmod', keys: ['CapsLock', 'MediaPlay'] },
		{ id: 'other', keys: ['AltRight'] },
		{ id: 'navmod' }
	]
});

/** A reader of the board, with the page's names and legends stubbed. */
function reader(view) {
	return Board.reader({
		doc: document_(),
		layer: 'nav',
		platform: null,
		ownPlatform: undefined,
		data: {
			keys: KEYS,
			actions: ACTIONS,
			platform_names: context.LAYER_EDITOR_DATA.platform_names
		},
		t,
		keyName: (code) => NAMES[code] || code,
		legend: (mapping) => `legend of ${mapping.action || mapping.key || mapping.text || ''}`,
		...view
	});
}

/** A document whose navigation layer maps only the given codes. */
function mappedOnly(...codes) {
	const keys = Object.fromEntries(codes.map((code) => [code, { text: 'x' }]));
	return { layers: [{ id: 'nav', keys }] };
}

// ==================================
// ======= 1/ A key's mapping =======
// ==================================

test('a key shows the mapping of the edited system, else the shared one', () => {
	const read = (platform, code, ownPlatform) =>
		plain(reader({ platform, ownPlatform }).mapping(code));
	assert.deepEqual(read('windows', 'KeyB'), { mapping: { text: 'win' }, scope: 'windows' });
	assert.deepEqual(read('windows', 'KeyA'), { mapping: { text: 'shared' }, scope: 'all' });
	assert.equal(read('linux', 'Tab', 'windows'), null, 'another system is never borrowed');
});

test('on all systems, a key mapped for this computer alone shows that mapping', () => {
	const view = reader({ ownPlatform: 'windows' });
	assert.deepEqual(plain(view.mapping('Tab')), { mapping: { text: 'wintab' }, scope: 'windows' });
	assert.deepEqual(plain(view.mapping('KeyB')), { mapping: { text: 'both' }, scope: 'all' });
	assert.equal(view.mapping('CapsLock'), null, 'a mapping of another system stays unseen');
	assert.equal(reader({}).mapping('Tab'), null, 'a page that knows no system borrows none');
});

test('with no layer drawn, no key has a mapping', () => {
	assert.equal(reader({ layer: null }).mapping('KeyA'), null);
});

test('on all systems, a key says which systems map it otherwise, and has a mark', () => {
	const view = reader({});
	assert.equal(view.systems('KeyB'), '(«layout_editor.board.differs Windows»)');
	assert.equal(view.badge('KeyB'), '≠');
	assert.equal(
		view.systems('CapsLock'),
		'(«layout_editor.board.differs Linux»)',
		'an empty key too'
	);
	for (const code of ['KeyA', 'ArrowUp'])
		assert.deepEqual([view.systems(code), view.badge(code)], ['', undefined], code);
});

test('several systems are named together, and one with the shared mapping is not', () => {
	const doc = document_();
	const own = { KeyB: { text: 'other' } };
	doc.layers[1].platform_keys = { linux: own, macos: { KeyB: { text: 'both' } }, windows: own };
	const view = reader({ doc });
	assert.equal(view.systems('KeyB'), '(«layout_editor.board.differs Windows, Linux»)');
	doc.layers[1].platform_keys.windows = {};
	assert.equal(reader({ doc }).systems('KeyB'), '(«layout_editor.board.differs Linux»)');
});

test('this computer’s own mapping is said so, with the systems that have another', () => {
	const doc = document_();
	const view = () => reader({ doc, ownPlatform: 'windows' });
	assert.equal(view().systems('Tab'), '(«layout_editor.scope.windows»)');
	assert.equal(view().badge('Tab'), undefined);
	doc.layers[1].platform_keys.linux.Tab = { text: 'lintab' };
	assert.equal(
		view().systems('Tab'),
		'(«layout_editor.scope.windows», «layout_editor.board.differs Linux»)'
	);
	assert.equal(view().badge('Tab'), '≠');
});

test('one system edited, or no layer drawn, marks nothing', () => {
	for (const view of [reader({ platform: 'windows' }), reader({ layer: null })])
		assert.deepEqual([view.systems('KeyB'), view.badge('KeyB')], ['', undefined]);
});

test('the note names every system the given keys differ on, none without a mark', () => {
	const el = (tag, attributes, children = []) => ({ tag, ...attributes, children });
	const note = (codes) => plain(reader({}).note(el, codes));
	assert.equal(note(['KeyA', 'ArrowUp']), null);
	assert.deepEqual(note(['CapsLock', 'KeyB', 'Tab']), {
		tag: 'p',
		class: 'le-note le-differs',
		children: [
			{ tag: 'b', 'aria-hidden': 'true', text: '≠', children: [] },
			' «layout_editor.board.differs Windows, Linux»'
		]
	});
});

// ==========================================
// ======= 2/ Keys that hold a layer ========
// ==========================================

test('the keys of the modifiers a layer requires hold it', () => {
	assert.deepEqual([...reader({}).holding()], ['CapsLock', 'MediaPlay']);
	assert.deepEqual([...reader({ layer: 'base' }).holding()], []);
	assert.deepEqual([...reader({ layer: null }).holding()], []);
});

test('a source without layers, modifiers or requirement holds nothing', () => {
	const held = (doc) => [...reader({ doc }).holding()];
	assert.deepEqual(held({}), []);
	assert.deepEqual(held({ layers: [{ id: 'nav', required: ['navmod'] }] }), []);
	assert.deepEqual(
		held({ layers: [{ id: 'nav' }], modifiers: [{ id: 'navmod', keys: ['CapsLock'] }] }),
		[]
	);
});

// ======================================
// ======= 3/ Signs and words ===========
// ======================================

test('an action shows its sign, its short words, its whole name and the usual character', () => {
	const view = reader({});
	for (const [id, sign] of [
		['arrow_up', '↑'],
		['maximize', '▣']
	]) {
		assert.deepEqual(plain(view.action('KeyA', { action: id })), {
			sign,
			words: t(ACTIONS[id].short_key),
			name: `legend of ${id}`,
			corner: 'A'
		});
	}
});

test('an unknown action keeps only the texts it has', () => {
	const view = reader({ legend: () => '' });
	assert.deepEqual(plain(view.action('Tab', { action: 'nope' })), { words: 'nope' });
});

test('a sent key shows its name over « key », a shortcut its name alone', () => {
	const view = reader({});
	const sent = { sign: 'legend of Enter', words: t('layer_short.key'), name: 'legend of Enter' };
	assert.deepEqual(plain(view.action('Tab', { key: 'Enter' })), sent);
	assert.deepEqual(plain(view.action('Tab', { key: 'Enter', modifiers: [] })), sent);
	assert.deepEqual(plain(view.action('Tab', { key: 'Enter', modifiers: ['ctrl'] })), {
		words: 'legend of Enter',
		name: 'legend of Enter'
	});
});

test('a key that types a text, or nothing, shows no action', () => {
	const view = reader({});
	assert.equal(view.action('KeyA', { text: 'x' }), null);
	assert.equal(view.action('KeyA', { dead_key: 'acute' }), null);
	assert.equal(view.action('KeyA', { disabled: true }), null);
	assert.equal(view.action('KeyA', null), null);
	assert.equal(view.action('KeyA', undefined), null);
});

test('the corner holds the one character a character key usually types', () => {
	const corner = (view, code) => reader(view).action(code, { key: 'Enter' }).corner;
	assert.equal(corner({}, 'KeyA'), 'A');
	assert.equal(corner({}, 'KeyB'), '𝛼'.toUpperCase(), 'one character beyond the BMP counts as one');
	assert.equal(corner({ layer: 'base' }, 'KeyA'), undefined, 'the base layer needs no reminder');
	assert.equal(corner({}, 'Tab'), undefined, 'a key that types no character has none');
	assert.equal(corner({ keyName: (code) => code }, 'KeyA'), undefined, 'an unnamed key has none');
	assert.equal(corner({ keyName: () => 'ab' }, 'KeyA'), undefined, 'a long name is no character');
});

// =======================================================
// ======= 4/ Keys under the board and the F row =========
// =======================================================

test('a board offers the keys it lacks that the layer uses or is held by', () => {
	const view = reader({ ownPlatform: 'linux' });
	const offered = (drawn, small = [], hidden = []) =>
		plain(view.offBoard(new Set(drawn), new Set(small), new Set(hidden))).map((key) => key.code);
	assert.deepEqual(offered([]), ['KeyA', 'KeyB', 'CapsLock']);
	assert.deepEqual(offered(['KeyA', 'CapsLock']), ['KeyB']);
	assert.deepEqual(offered([], [], ['KeyB', 'CapsLock']), ['KeyA']);
});

test('a key drawn too small is offered, used or not, unless the keyboard lacks it', () => {
	const view = reader({});
	const offered = (small, hidden = []) =>
		plain(
			view.offBoard(new Set(['KeyA', 'KeyB', 'CapsLock']), new Set(small), new Set(hidden))
		).map((key) => key.code);
	assert.deepEqual(offered(['ArrowUp']), ['ArrowUp']);
	assert.deepEqual(offered(['ArrowUp'], ['ArrowUp']), []);
	assert.deepEqual(offered(['MediaPlay', 'MouseLeft']), [], 'only drawable keyboard keys');
});

test('the Esc and F row is drawn when the layer uses Esc or F1 to F12', () => {
	const shows = (...codes) => reader({ doc: mappedOnly(...codes) }).showsFunctionRow(null);
	for (const code of ['Escape', 'F1', 'F6', 'F12']) assert.equal(shows(code), true, code);
	for (const code of ['F0', 'F13', 'KeyA']) assert.equal(shows(code), false, code);
	assert.equal(shows(), false);
});

test('what was asked about the Esc and F row wins over what the layer uses', () => {
	assert.equal(reader({ doc: mappedOnly() }).showsFunctionRow(true), true);
	assert.equal(reader({ doc: mappedOnly('Escape') }).showsFunctionRow(false), false);
});

// ===================================
// ======= 5/ The magnifier ==========
// ===================================

test('the magnifier shows the text of a key, or what its dead key types alone', () => {
	const doc = {
		dead_keys: [{ id: 'mute' }, { id: 'acute', terminator: '´' }]
	};
	const shown = (mapping, source = doc) => Board.characters(mapping, source);
	assert.equal(shown({ text: 'é' }), 'é');
	assert.equal(shown({ dead_key: 'acute' }), '´');
	assert.equal(shown({ dead_key: 'mute' }), '');
	assert.equal(shown({ dead_key: 'unknown' }), '');
	assert.equal(shown({ dead_key: 'acute' }, {}), '');
	assert.equal(shown({ action: 'arrow_up', found: 'x' }), '');
	assert.equal(shown(null), '');
	assert.equal(shown(undefined), '');
});
