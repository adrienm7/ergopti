// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-live-legends.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — What the Keys and Refusals Say
 * DESCRIPTION:
 * The legend of each kind of mapping on the board, the names chords are written
 * with, the shortcuts the history buttons name for each OS, the export format
 * the viewer keeps and the words of a refusal.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot, createStorage } = require('../lib/mutation-layout-editor-page.cjs');

const EXPORT_KEY = 'ergopti.studio.export_format';
const FORMAT_KEY = 'ergopti.studio.keyboard_format.v1';

/** A page showing a layout whose base keys hold one mapping of each kind. */
async function everyKind() {
	const page = await boot();
	const doc = page.doc();
	const typed = [{ input: 'a', text: 'á' }];
	doc.magic = [{ id: 'magic', rules: [{ after: 'a', types: 'bb' }] }];
	doc.dead_keys = [
		...doc.dead_keys,
		{ id: 'acute_mark', name: 'Acute', terminator: '´', rules: typed },
		{ id: 'silent', name: 'Silent key', terminator: '', rules: typed },
		{ id: 'nameless', terminator: '', rules: typed }
	];
	Object.assign(doc.layers.find((layer) => layer.id === 'base').keys, {
		KeyB: { dead_key: 'acute_mark' },
		KeyC: { dead_key: 'silent' },
		KeyD: { dead_key: 'nameless' },
		KeyE: { action: 'copy' },
		KeyF: {
			key: 'KeyC',
			modifiers: ['control', 'shift', 'alt', 'meta', 'caps_lock', 'kana']
		},
		KeyG: { repeat: 1 },
		KeyH: { repeat: 2 },
		KeyI: { magic: 'magic' },
		KeyJ: { disabled: true },
		KeyK: { key: 'KeyL', modifiers: ['control'] },
		KeyL: { text: ' ' }
	});
	page.window.__doc = doc;
	await page.openFile('kinds.toml', page.run('LayoutSourceIO.serialize(__doc)'));
	assert.deepEqual(page.message(), { kind: 'ok', text: 'kinds.toml opened.' });
	return page;
}

// =================================
// ======= 1/ Board legends ========
// =================================

test('each kind of mapping writes its legend on its key', async () => {
	const page = await everyKind();
	const expected = {
		KeyB: 'KeyB: ´´',
		KeyC: 'KeyC: Silent keySilent key',
		KeyD: 'KeyD: namelessnameless',
		KeyE: 'KeyE: copycopy',
		KeyG: 'KeyG: ↻↻',
		KeyH: 'KeyH: ↻²↻²',
		KeyI: 'KeyI: ◆◆',
		KeyJ: 'KeyJ: ⊘⊘'
	};
	for (const [code, text] of Object.entries(expected)) assert.equal(page.keyText(code), text, code);
});

test('only a dead key with a bare accent is drawn as a dead key', async () => {
	const page = await everyKind();
	const dead = (code) => page.key(code).classList.contains('keyviz-dead');
	assert.deepEqual(['KeyB', 'KeyC', 'KeyD', 'KeyE'].map(dead), [true, false, false, false]);
});

test('a chord names each modifier as the keycaps do, then its key', async () => {
	const page = await everyKind();
	assert.ok(
		page
			.keyText('KeyF')
			.startsWith('KeyF: Ctrl + Shift + Alt + Win / ⌘ / Super + Caps Lock + kana + KeyC')
	);
	// The key of a chord reads as the character the base layer types there.
	assert.ok(page.keyText('KeyK').startsWith('KeyK: Ctrl + ␣'), page.keyText('KeyK'));
});

// ================================
// ======= 2/ Shortcut names ======
// ================================

test('the history buttons name the chords of the host, or of both kinds of keyboard', async () => {
	const expected = [
		[{}, 'Undo (Ctrl+Z, ⌘Z)', 'Redo (Ctrl+Y, Ctrl+Shift+Z, ⌘Y, ⇧⌘Z)'],
		[{ platform: 'macos' }, 'Undo (⌘Z)', 'Redo (⌘Y, ⇧⌘Z)'],
		[{ platform: 'linux' }, 'Undo (Ctrl+Z)', 'Redo (Ctrl+Y, Ctrl+Shift+Z)']
	];
	for (const [host, undo, redo] of expected) {
		const page = await boot({ host });
		assert.equal(page.get('#le-undo').getAttribute('title'), undo);
		assert.equal(page.get('#le-redo').getAttribute('title'), redo);
	}
});

// =====================================
// ======= 3/ What is remembered =======
// =====================================

test('the export format chosen last is the one shown after a reload', async () => {
	const first = await boot();
	await first.openTool('export');
	assert.equal(first.get('#le-export-format').value, 'toml');
	first.choose('#le-export-format', 'xkb');
	const again = await boot({ storage: first.env.storage });
	assert.equal(first.env.storage.items.get(EXPORT_KEY), 'xkb');
	await again.openTool('export');
	assert.equal(again.get('#le-export-format').value, 'xkb');
});

test('blocked storage starts on the source format and keeps the choice on the page', async () => {
	const storage = createStorage({ [EXPORT_KEY]: 'klc' });
	storage.closed = true;
	const page = await boot({ storage });
	await page.openTool('export');
	assert.equal(page.get('#le-export-format').value, 'toml');
	page.choose('#le-export-format', 'xkb');
	assert.equal(page.get('#le-export-format').value, 'xkb');
	assert.equal(page.message(), null);
});

test('the keyboard format saved last is shown, and an unknown one is not', async () => {
	for (const [saved, shown] of [
		['full', 'full'],
		['60', '60'],
		['bogus', 'tkl']
	]) {
		const page = await boot({ storage: { [FORMAT_KEY]: saved } });
		assert.equal(page.get('#le-board-format').value, shown, saved);
	}
});

test('the analysis measures on the keyboard format of the editor', async () => {
	const page = await boot({ analysis: true, storage: { [FORMAT_KEY]: 'full' } });
	const engine = page.window.LAYOUT_ANALYSIS;
	const real = engine.analyse;
	const formats = [];
	engine.analyse = (layout, tables, options) => {
		formats.push(options.format);
		return real(layout, tables, options);
	};
	await page.advance(2000);
	await page.until(() => formats.length > 0);
	assert.equal(formats[0], 'full');
});

test('the analysis offers to compare and to optimize only where the host can', async () => {
	const without = await boot({
		analysis: true,
		host: { compare: undefined, optimize: undefined }
	});
	await without.advance(2000);
	assert.equal(without.$('.la-panel-compare'), null);
	assert.equal(without.$('.la-panel-optimize'), null);
	const both = await boot({ analysis: true, host: { compare: () => {}, optimize: () => {} } });
	await both.advance(2000);
	assert.equal(both.text('.la-panel-compare'), 'Compare with other layouts');
	assert.equal(both.text('.la-panel-optimize'), 'Optimize this layout');
});

// ============================
// ======= 4/ Fields ==========
// ============================

test('a checkbox sits in its label, a field on a line with its own', async () => {
	const page = await boot();
	const box = page.get('#le-function-row');
	assert.equal(box.parentNode.getAttribute('class'), 'le-check');
	assert.equal(box.parentNode.textContent, 'Show the Esc and F1 to F12 row');
	await page.selectKey('KeyB');
	page.choose('#le-kind', 'repeat');
	const field = page.get('#le-repeat');
	assert.equal(field.parentNode.getAttribute('class'), 'le-context-field');
	assert.equal(field.parentNode.children[0].getAttribute('for'), 'le-repeat');
});

// ============================
// ======= 5/ Refusals ========
// ============================

test('a refusal is said in words, with its code when it has none, and its path', async () => {
	const cases = [
		[new Error('boom'), 'Refused (unexpected).'],
		[{ code: 'zzz_unknown' }, 'Refused (zzz_unknown).'],
		[{ code: 'zzz_unknown', path: 'layers[0]' }, 'Refused (zzz_unknown). (layers[0])'],
		[{ code: 'nav_hold_key_missing', path: '' }, 'Choose the key held for the layer first.']
	];
	for (const [error, text] of cases) {
		const page = await boot({ host: { saveFile: () => Promise.reject(error) } });
		page.click('#le-save');
		await page.settle();
		assert.deepEqual(page.message(), { kind: 'error', text });
	}
});

// ====================================
// ======= 6/ Names in edits ==========
// ====================================

/** Drags one board key onto another with the pointer, as keyviz reads it. */
function drag(page, from, to) {
	const key = (code) => page.get(`#le-board [data-code="${code}"]`);
	page.document.elementFromPoint = () => key(to);
	const end = { clientX: 100, clientY: 100 };
	page.fire(key(from).querySelector('.keyviz-button'), 'pointerdown', {
		button: 0,
		clientX: 0,
		clientY: 0
	});
	page.fire(key(to), 'pointermove', end);
	page.fire(key(to), 'pointerup', end);
}

test('a move names a dead key that types nothing by its name, else by its id', async () => {
	for (const [code, name] of [
		['KeyC', 'Silent key'],
		['KeyD', 'nameless']
	]) {
		const page = await everyKind();
		drag(page, code, 'KeyB');
		assert.ok(
			page.get('#le-undo').getAttribute('aria-label').startsWith(`Undo: move ${name} ↔ ´ (`),
			page.get('#le-undo').getAttribute('aria-label')
		);
	}
});

test('a chord names its key by the whole word that key types', async () => {
	const page = await everyKind();
	const doc = page.doc();
	doc.layers.find((layer) => layer.id === 'base').keys.KeyL = { text: 'mutated' };
	page.window.__doc = doc;
	await page.openFile('word.toml', page.run('LayoutSourceIO.serialize(__doc)'));
	assert.ok(page.keyText('KeyK').startsWith('KeyK: Ctrl + mutated'), page.keyText('KeyK'));
});

test('the score names an emptied key after the key itself', async () => {
	const page = await boot();
	page.run(`
		const create = LAYOUT_ANALYSIS_PANEL.create;
		LAYOUT_ANALYSIS_PANEL.create = (options) => {
			const panel = create(options);
			const listen = panel.onResult.bind(panel);
			panel.onResult = (listener) => { window.__result = listener; listen(listener); };
			return panel;
		};
		const root = document.getElementById('layout-editor');
		root.replaceChildren();
		window.__editor = LayoutEditorPage.mount(root, {});
	`);
	await page.settle();
	await page.selectKey('KeyB');
	page.choose('#le-kind', 'text');
	page.type('#le-text', 'z');
	page.click('#le-apply');
	page.choose('#le-kind', 'none');
	page.click('#le-apply');
	page.run('__result({ score: 30, rank: 1, count: 2, change: 1 })');
	assert.ok(page.text('.le-score-change').includes('z → z '), page.text('.le-score-change'));
});

test('a refused import file is told what the editor reads', async () => {
	const page = await boot();
	page.click('#le-tabs-import');
	await page.chooseFiles('#le-tabs-import-file', [{ name: 'photo.png', content: 'x' }]);
	const { text } = page.message();
	assert.ok(text.includes('photo.png: Import takes the same files as “Open…” (.toml, '), text);
});
