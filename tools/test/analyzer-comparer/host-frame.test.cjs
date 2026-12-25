// tools/test/analyzer-comparer/host-frame.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's frame
 * DESCRIPTION:
 * Its strings, the app's typing events, the sheets and the views shared with
 * the other Studio page.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	open,
	words,
	strings,
	corpusOf,
	SAMPLE,
	dom,
	tr,
	watch,
	names,
	input
} = require('./host-helpers.cjs');

const values = (select) => select.options.map((option) => option.value);
const options = (select) => select.options.map((option) => option.textContent);

/** Where a string of the markup lands, by the attribute that names its key. */
function translated(page, locale) {
	const L = strings(locale);
	const text = (key) => words(L, key);
	const all = (attribute) => {
		const found = page.all(`[${attribute}]`);
		assert.ok(found.length > 0, attribute);
		return found.map((node) => [node, node.getAttribute(attribute)]);
	};
	for (const [node, key] of all('data-i18n')) assert.equal(node.textContent, text(key), key);
	for (const [node, key] of all('data-i18n-placeholder'))
		assert.equal(node.placeholder, text(key), key);
	for (const [node, key] of all('data-i18n-aria-label'))
		assert.equal(node.getAttribute('aria-label'), text(key), key);
	for (const [node, key] of all('data-i18n-title')) assert.equal(node.title, text(key), key);
	for (const select of page.all('select[data-i18n-option-prefix]'))
		assert.deepEqual(
			options(select),
			values(select).map((v) => text(`${select.getAttribute('data-i18n-option-prefix')}.${v}`))
		);
	for (const [node, key] of all('data-i18n-text')) {
		const own = node.childNodes.filter((child) => child.nodeType === 3);
		assert.equal(own.map((child) => child.textContent).join(''), text(key), key);
		// The words come after an icon or a box, and before any other field.
		const at = node.childNodes.indexOf(own[0]);
		node.childNodes.forEach((child, index) => {
			if (child.nodeType !== 1) return;
			const leads =
				child.matches('svg, [aria-hidden="true"]') ||
				(child.localName === 'input' && child.type === 'checkbox');
			assert.equal(index < at, leads, `${key}: ${child.localName}`);
		});
	}
}

async function languages() {
	const page = await open({ saved: { userMetrics: [] } });
	const seen = watch(page);
	translated(page, 'en');
	const shape = () => page.all('[data-i18n-text]').map((node) => node.children.length);
	const fields = shape();
	const FR = strings('fr');
	const fr = (key, v) => words(FR, key, v);
	const before = seen.count;
	const stale = [
		'la-layouts-summary',
		'la-weight-list',
		'la-ideal-sum',
		'la-pick-count',
		'la-table-count'
	];
	for (const id of stale) page.$(id).textContent = 'stale';
	for (const id of [
		'la-row-family',
		'la-heat-metric',
		'la-form-list',
		'la-shortcut-ease',
		'la-preset-list'
	])
		page.$(id).replaceChildren();
	window._i18n_strings = FR;
	page.document.dispatchEvent(new dom.Event('i18n:applied'));
	await page.settle();
	translated(page, 'fr');
	assert.deepEqual(shape(), fields, 'every field and icon is kept');
	assert.equal(seen.count, before + 1);
	for (const id of stale) assert.notEqual(page.text(id), 'stale', id);
	assert.ok(page.text('la-weight-list').includes(fr('layout_analysis.weights.group.pairs')));
	assert.ok(page.text('la-preset-list').length > 0);
	assert.ok(page.$('la-shortcut-ease').children.length > 0);
	assert.ok(page.$('la-form-list').children.length > 0);
	assert.ok(page.$('la-row-family').options.length > 1);
	assert.ok(options(page.$('la-heat-metric')).includes(fr('layout_analysis.metric.sfb')));
	assert.ok(options(page.$('la-corpus')).includes(fr('layout_analysis.corpus.custom')));
	assert.equal(page.$('la-undo').textContent, fr('edit_history.undo'));
	assert.ok(
		page.$('view_overview').parentNode.textContent.includes(fr('layout_analysis.tab.overview'))
	);
}

async function typingEvents() {
	const page = await open();
	const corpus = page.$('la-corpus');
	const typing = () => corpus.options.find((option) => option.value === 'my_typing');
	const state = async (detail) => {
		page.document.dispatchEvent(new dom.CustomEvent('studio-ngrams-state', { detail }));
		await page.settle();
	};
	assert.equal(typing(), undefined);
	await state({ state: 'loading' });
	assert.equal(typing().textContent, tr('layout_analysis.corpus.my_typing_loading'));
	assert.equal(typing().disabled, true);
	await state({ state: 'failed', reason: 'no store' });
	assert.equal(typing().textContent, tr('layout_analysis.corpus.my_typing_unavailable'));
	assert.equal(typing().title, 'no store');
	await state(null);
	assert.equal(typing(), undefined);
	page.document.dispatchEvent(
		new dom.CustomEvent('studio-ngrams', { detail: corpusOf('x', SAMPLE).tables })
	);
	await page.settle();
	assert.equal(corpus.value, 'my_typing');
	assert.equal(typing().disabled, false);
}

async function sheets() {
	// Wide enough for a sheet beside the results.
	const page = await open({ width: 1280 });
	const button = (id) => page.one(`.la-open[data-side="${id}"]`);
	const side = (id) => page.$(`la-side-${id}`);
	const openSides = () =>
		['text', 'board', 'layouts', 'score', 'help'].filter((id) => !side(id).hidden);
	const expanded = (id) => button(id).getAttribute('aria-expanded');
	const beside = () => page.root.classList.contains('has-side');
	const focused = () => page.document.activeElement;

	assert.throws(() => page.api.openSheet('nope'), { message: 'layout_analysis: no sheet nope' });
	page.api.openSheet('board');
	assert.deepEqual(openSides(), ['board']);
	assert.equal(expanded('board'), 'true');
	assert.ok(beside());
	assert.equal(focused(), side('board').querySelector('h2'));
	page.api.openSheet('board');
	assert.deepEqual(openSides(), ['board'], 'an open sheet stays open');

	// One sheet at a time.
	await page.press(button('text'));
	assert.deepEqual(openSides(), ['text']);
	assert.equal(expanded('board'), 'false');
	assert.equal(focused(), side('text').querySelector('h2'));

	// Its own button closes it and takes the focus back.
	await page.press(button('text'));
	assert.deepEqual(openSides(), []);
	assert.equal(expanded('text'), 'false');
	assert.ok(!beside());
	assert.equal(focused(), button('text'));

	await page.press(button('help'));
	await page.press(side('help').querySelector('.la-side-close'));
	assert.deepEqual(openSides(), []);
	assert.equal(focused(), button('help'));

	await page.press(button('score'));
	const inside = side('score').querySelector('button');
	await page.fire(inside, 'keydown', { key: 'Tab' });
	assert.deepEqual(openSides(), ['score']);
	const taken = (event) => event.preventDefault();
	inside.addEventListener('keydown', taken);
	await page.fire(inside, 'keydown', { key: 'Escape' });
	assert.deepEqual(openSides(), ['score'], 'an Escape a field used keeps the sheet');
	inside.removeEventListener('keydown', taken);
	await page.fire(inside, 'keydown', { key: 'Escape' });
	assert.deepEqual(openSides(), []);
	assert.equal(focused(), button('score'));
}

/** A narrow page shows the open sheet alone; a resize seats it again. */
async function narrowSheets() {
	const page = await open({ width: 959 });
	const seated = () =>
		['has-side', 'has-side-alone'].filter((name) => page.root.classList.contains(name));
	page.api.openSheet('board');
	assert.deepEqual(seated(), ['has-side-alone']);
	page.document.boxWidth = 960;
	window.dispatchEvent(new Event('resize'));
	assert.deepEqual(seated(), ['has-side'], 'the sheet moves beside the results at 960 px');
	page.document.boxWidth = 959;
	window.dispatchEvent(new Event('resize'));
	assert.deepEqual(seated(), ['has-side-alone']);
	await page.press(page.one('.la-open[data-side="board"]'));
	assert.deepEqual(seated(), [], 'no sheet, no seat');
}

async function sharedViews() {
	const asked = [];
	const page = await open({
		saved: { tab: 'table' },
		search: '?tab=details',
		host: {
			corpora: [corpusOf('sample'), corpusOf('second', SAMPLE)],
			openOptimizer: (shared) => asked.push(shared)
		}
	});
	const seen = watch(page);
	assert.equal(page.$('view_details').hidden, false);
	page.api.setFormat('75');
	await page.press('la-all');
	assert.equal(page.saved().tab, 'table', 'a link’s view is not the visitor’s choice');

	page.api.useShared({ view: 'duel', corpus: 'second', keyboard: 'ortho' });
	await page.settle();
	assert.equal(page.$('view_duel').hidden, false);
	assert.equal(page.$('la-corpus').value, 'second');
	assert.equal(page.$('la-keyboard').value, 'ortho');
	assert.equal(seen.context.keyboard, 'ortho');
	await page.press('la-all');
	assert.equal(page.saved().tab, 'duel', 'the tab clicked on the other page is kept');

	await page.openView('load');
	assert.equal(page.saved().tab, 'load');
	await page.press(page.one('button[data-go]'));
	assert.deepEqual(asked, [{ view: 'prepare', corpus: 'second', keyboard: 'ortho' }]);
}

async function instance() {
	const page = await open();
	assert.throws(() => page.api.mount(null), { message: 'layout_analysis: mount needs an element' });
	assert.throws(() => page.api.mount({}), { message: 'layout_analysis: mount needs an element' });
	assert.throws(() => page.api.mount(page.root), {
		message: 'layout_analysis: the Comparer is already mounted'
	});
	const metrics = page.api.tabMetrics();
	assert.ok(metrics.fingers.length > 0);
	metrics.fingers.length = 0;
	assert.ok(page.api.tabMetrics().fingers.length > 0, 'a copy');
}

async function main() {
	// The first mount loads the page’s scripts, which the corpora are built with.
	await open();
	await languages();
	await typingEvents();
	await sheets();
	await narrowSheets();
	await sharedViews();
	await instance();
	console.log("the comparer's frame: OK");
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
