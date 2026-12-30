// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-late.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Late Languages, Late Layouts and Missing Parts
 * DESCRIPTION:
 * What a restored or opened layout keeps when the language or the start layout
 * arrives after it, a start that fails, a refused save when the page is left,
 * and a page without its analysis, its Comparer or a resize observer.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');
const { typeOnKey } = require('../lib/mutation-layout-editor-open-save.cjs');

const NAME = 'My layout (based on Ergopti)';
const BASE = layer('base', [], 'KeyA = { text = "a" }');
const names = (page) => page.tabs().map((tab) => tab.name);

/** The language arrives, with these words changed. */
async function language(page, words = {}) {
	Object.assign(page.window._i18n_strings, words);
	page.document.dispatchEvent(new page.window.Event('i18n:applied'));
	await page.settle();
}

/** A store that answers `load` and records every save. */
function store(load, save = () => Promise.resolve()) {
	const saved = [];
	return { saved, load, save: (text) => save(saved.push(text)) };
}

/** The start copy of Ergopti as the workspace stores it, changed by `change`. */
async function storedStart(change) {
	const page = await boot();
	await page.advance(1000);
	const stored = JSON.parse(page.stored());
	change(stored.tabs[0]);
	return JSON.stringify(stored);
}

/** A layout as another Studio tool sends one. */
const sent = (page) => {
	page.window.__sent = page.editor.current();
	return { ...page.run('LAYOUT_ANALYSIS_PANEL.layoutFromEditorDoc(__sent)'), name: 'Sent' };
};

/** Makes the start copy fail as a source the engine refuses does. */
const failStart = (page) =>
	page.run(
		"LayoutSourceIO.startFrom = () => { throw { code: 'source_platform', path: 'start' }; };"
	);

// ====================================
// ======= 1/ Names kept ==============
// ====================================

test('a start copy the user named keeps its name while it is marked unsaved', async () => {
	const workspace = await storedStart((tab) => {
		tab.text = tab.text.replace(NAME, 'Mine');
		tab.dirty = true;
	});
	const page = await boot({ workspace });
	assert.deepEqual(names(page), ['Mine •']);
	await language(page);
	assert.deepEqual(names(page), ['Mine •']);
});

test('a layout the host opened keeps its name when the language arrives', async () => {
	const initial = (await boot()).source().replace(NAME, 'Mine');
	for (const workspace of [undefined, store(() => Promise.resolve(null))]) {
		const page = await boot({ host: { initial, workspace } });
		await language(page);
		assert.deepEqual(names(page), ['Mine']);
	}
});

test('an edit made before the language arrives is kept, undone or not', async () => {
	const words = 'layout_editor.default_name';
	for (const undone of [false, true]) {
		const page = await boot({ host: { startFrom: undefined, workspace: undefined } });
		delete page.window._i18n_strings[words];
		page.click('#le-tab-add');
		await page.settle();
		await typeOnKey(page, 'KeyA', 'é');
		if (undone) page.click('#le-undo');
		await language(page, { [words]: 'My layout' });
		if (undone) page.click('#le-redo');
		assert.deepEqual(page.doc().layers[0].keys.KeyA, { text: 'é' });
	}
});

test('the score chip and a refused workspace speak the language that arrives', async () => {
	const page = await boot({ workspace: 'x' });
	await language(page, {
		'layout_analysis.table.score': 'Note',
		'layout_editor.tabs.restore_failed': 'Broken: {reason}'
	});
	assert.equal(page.text('.le-score-label'), 'Note');
	assert.match(page.message().text, /^Broken: /);
});

test('the score is not announced again when its words did not change', async () => {
	const page = await openSource(BASE);
	const [spoken] = page.get('#le-score-live').childNodes;
	await language(page);
	assert.equal(page.get('#le-score-live').childNodes[0], spoken);
});

// ====================================
// ======= 2/ Starts ==================
// ====================================

test('a layout another tool sends waits for the start layout, then opens beside it', async () => {
	for (const load of [() => Promise.resolve(null), () => Promise.reject(new Error('closed'))]) {
		let arrive;
		const page = await boot({
			host: (standard) => ({
				...standard,
				workspace: store(load),
				loadSources: () =>
					new Promise((resolve) => (arrive = () => resolve(standard.loadSources())))
			})
		});
		const opened = page.editor.openLayout(sent(page));
		await page.settle();
		arrive();
		await opened;
		await page.settle();
		assert.deepEqual(names(page), [NAME, 'Sent •']);
	}
});

test('restored tabs whose start source is unknown still take another tool’s layout', async () => {
	const workspace = await storedStart(() => {});
	const page = await boot({ workspace, host: { startFrom: 'nowhere' } });
	await page.editor.openLayout(sent(page));
	assert.deepEqual(names(page), [NAME, 'Sent •']);
	assert.equal(page.message(), null);
});

test('a host with no start source reads no list for the restored tabs', async () => {
	const workspace = await storedStart(() => {});
	const page = await boot({ workspace, host: { startFrom: undefined } });
	await page.settle();
	assert.deepEqual(names(page), [NAME]);
	assert.equal(page.hostCalls.filter((call) => call.name === 'loadSources').length, 0);
});

test('a start layout that cannot be made says why', async () => {
	let arrive;
	const page = await boot({
		host: (standard) => ({
			...standard,
			workspace: undefined,
			loadSources: () => new Promise((resolve) => (arrive = () => resolve(standard.loadSources())))
		})
	});
	failStart(page);
	arrive();
	await page.settle();
	assert.equal(page.message().kind, 'error');
	assert.match(page.message().text, /\(start\)$/);
});

test('a restored tab that cannot be compared with its start says why', async () => {
	const workspace = await storedStart((tab) => {
		tab.text = tab.text.replace(NAME, 'Mine');
	});
	let arrive;
	const page = await boot({
		workspace,
		host: (standard) => ({
			...standard,
			loadSources: () => new Promise((resolve) => (arrive = () => resolve(standard.loadSources())))
		})
	});
	failStart(page);
	arrive();
	await page.settle();
	assert.equal(page.message().kind, 'error');
	assert.deepEqual(names(page), ['Mine']);
});

test('a store that cannot be read is said on a page with nothing to start from', async () => {
	const workspace = store(() => Promise.reject({ code: 'workspace_store_failed', path: 'x' }));
	const page = await boot({ host: { workspace, startFrom: undefined } });
	assert.equal(page.message().kind, 'error');
	assert.match(page.message().text, /\(x\)$/);
});

test('a first text the host gives that does not read is an error', async () => {
	const page = await boot({ host: { initial: 'not a layout' } });
	assert.equal(page.message().kind, 'error');
	assert.equal(page.doc().layout.id, 'my_layout');
});

test('a start source named without a letter still gives an identifier', async () => {
	const page = await boot({
		host: (standard) => ({
			...standard,
			startFrom: '★',
			loadSources: async () =>
				(await standard.loadSources()).map((source) => ({
					...source,
					id: source.id === 'ergopti' ? '★' : source.id
				}))
		})
	});
	assert.equal(page.doc().layout.id, 'layout_custom');
});

// ====================================
// ======= 3/ Leaving and undoing =====
// ====================================

test('leaving the page after a refused save does not try it again', async () => {
	const workspace = store(
		() => Promise.resolve(null),
		(count) => (count === 2 ? Promise.reject(new Error('quota')) : Promise.resolve())
	);
	const page = await boot({ host: { workspace } });
	await page.advance(1000);
	await typeOnKey(page, 'KeyA', 'é');
	await page.advance(1000);
	assert.equal(workspace.saved.length, 2);
	page.window.dispatchEvent(new page.window.Event('pagehide'));
	await page.settle();
	assert.equal(workspace.saved.length, 2);
});

test('a store the browser may clear is said at once, without waiting for an edit', async () => {
	let refuse;
	const workspace = store(() => Promise.resolve(null));
	workspace.persist = () => new Promise((resolve, reject) => (refuse = reject));
	const page = await boot({ host: { workspace } });
	await page.advance(1000);
	const before = page.text('#le-autosave');
	refuse(new Error('no'));
	await page.settle();
	const warning = page.t('layout_editor.tabs.autosave.not_persistent');
	assert.equal(page.text('#le-autosave'), `${before} ${warning}`);
});

test('Ctrl+Z while the editor is hidden undoes nothing', async () => {
	const page = await openSource(BASE);
	await typeOnKey(page, 'KeyA', 'é');
	page.active.blur();
	page.get('#layout-editor').getClientRects = () => [];
	page.press(null, 'z', { ctrl: true });
	assert.equal(page.doc().layers[0].keys.KeyA.text, 'é');
});

// ====================================
// ======= 4/ Missing parts ===========
// ====================================

/** Mounts the editor again on this page after changing its window. */
async function mountedAgain(page, change) {
	page.run(`
		${change}
		const root = document.getElementById('layout-editor');
		root.replaceChildren();
		window.__editor = LayoutEditorPage.mount(root, {});
	`);
	await page.advance(1000);
}

test('a page without the analysis or a resize observer draws and publishes nothing', async () => {
	const page = await boot();
	// The first editor sends its tabs before it is replaced.
	await page.advance(1000);
	await mountedAgain(
		page,
		'window.LAYOUT_ANALYSIS_PANEL = undefined; window.ResizeObserver = undefined;'
	);
	assert.ok(page.$('#le-board'));
	assert.equal(page.$('#le-score-chip'), null);
	assert.deepEqual(
		page.env.console.filter(({ text }) => /is not analy.ed/.test(text)),
		[]
	);
});

test('« Compare » hands over the listed tab silently, or its copy without a Comparer', async () => {
	const got = [];
	const page = await boot({ host: { compare: (layout) => void got.push(layout.id) } });
	page.fire('#la-panel-compare', 'click');
	assert.deepEqual(got, ['editor_ergopti_custom']);
	const copies = () => page.env.console.filter(({ text }) => /compared as a copy/.test(text));
	assert.equal(copies().length, 0);
	await typeOnKey(page, 'KeyA', 'é');
	page.run('window.LAYOUT_ANALYSIS_FILES = undefined;');
	page.fire('#la-panel-compare', 'click');
	assert.equal(got.length, 2);
});

test('an n-gram shown by the analysis marks its keys on the board', async () => {
	const page = await boot();
	await mountedAgain(
		page,
		`const create = LAYOUT_ANALYSIS_PANEL.create;
		LAYOUT_ANALYSIS_PANEL.create = (options) => {
			const panel = create(options);
			const listen = panel.onHighlight.bind(panel);
			panel.onHighlight = (listener) => { window.__mark = listener; listen(listener); };
			return panel;
		};`
	);
	page.run("__mark(['KeyA', 'KeyS'])");
	const marked = page.$$('#le-board .la-ngram-key').map((key) => key.getAttribute('data-code'));
	assert.deepEqual(marked.sort(), ['KeyA', 'KeyS']);
	page.run('__mark(null)');
	assert.equal(page.$$('#le-board .la-ngram-key').length, 0);
});

test('a change of width cancels only the frame it asked for itself', async () => {
	const page = await boot();
	await page.advance(1000);
	await mountedAgain(
		page,
		`window.__cancelled = [];
		window.requestAnimationFrame = () => 7;
		window.cancelAnimationFrame = (id) => window.__cancelled.push(id);`
	);
	const root = page.get('#layout-editor');
	const [observer] = page.env.observers.filter((entry) => entry.targets.has(root)).slice(-1);
	for (const width of [800, 640]) observer.callback([{ contentRect: { width } }]);
	// The first drawing asks for a frame too: nothing to cancel, then its own each time.
	assert.equal(page.window.__cancelled.join(), '0,7,7');
});

test('the score chip has its words before the first analysis ends', async () => {
	const page = await boot({ analysis: true });
	// Mounted once the language is there: nothing else draws the chip yet.
	page.run(`
		const root = document.getElementById('layout-editor');
		root.replaceChildren();
		LayoutEditorPage.mount(root, {});
	`);
	assert.equal(page.text('.le-score-value'), '—');
	assert.equal(page.text('.le-score-label'), 'Score');
});
