// tools/test/analyzer-comparer/analysers-markup.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Markup And Handover Between Pages
 * DESCRIPTION:
 * The bar of tabs the Comparer and the Optimiser share, the views and sheets
 * the Comparer mounts, and comparer/shared_view.js, which hands the text and
 * keyboard in use from one of the two pages to the other.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, strings } = require('../lib/comparer-mount.cjs');

const EN = strings('en');

// The tab, its hue, the view it opens and the key of its name.
const TABS = [
	['ranking', 'blue', 'overview', 'layout_analysis.group.ranking'],
	['layout', 'yellow', 'details', 'layout_analysis.group.layout'],
	['duel', 'violet', 'duel', 'layout_analysis.group.duel'],
	['measures', 'red', 'fingers', 'layout_analysis.group.measures'],
	['optimize', 'teal', 'prepare', 'layout_editor.studio.tab.optimize']
];

// Each tab's views, in the order of their steps.
const VIEWS = {
	ranking: ['overview', 'table', 'pareto', 'analysers'],
	layout: ['details', 'load', 'chains', 'trace', 'typing', 'figures'],
	duel: ['duel', 'heatmaps'],
	measures: ['fingers', 'bigrams', 'trigrams', 'rows', 'misc', 'custom']
};
const HUE = Object.fromEntries(TABS.map(([id, hue]) => [id, `subject-${hue}`]));

/** The bar as a reader's browser reads it, against what each page holds. */
function tabBar() {
	// prefix, the tab the page holds, the tabs that stay on the page.
	for (const [prefix, own, here] of [
		['la', null, ['ranking', 'layout', 'duel', 'measures']],
		['lo', 'optimize', ['optimize']]
	]) {
		const parsed = new DOMParser().parseFromString(window.LAYOUT_ANALYSIS_TABS(prefix, own));
		const nav = parsed.querySelector('nav');
		assert.equal(nav.className, 'page-tabs');
		assert.equal(nav.getAttribute('aria-labelledby'), `${prefix}-title`);
		assert.equal(parsed.querySelector('ul').id, `${prefix}-tabs`);
		assert.deepEqual(
			Array.from(parsed.querySelectorAll('li'), (li) => {
				const button = li.querySelector('button');
				return [
					li.className,
					button.id,
					button.getAttribute('type'),
					button.getAttribute('data-view'),
					button.getAttribute('data-tab-of'),
					button.getAttribute('data-go'),
					button.getAttribute('data-i18n')
				];
			}),
			TABS.map(([id, hue, view, name]) => [
				`subject-${hue}`,
				`${prefix}-group-${id}`,
				'button',
				here.includes(id) ? view : null,
				here.includes(id) ? id : null,
				here.includes(id) ? null : view,
				name
			])
		);
	}
}

/** Every step leads to a view of its own tab, in that tab's hue. */
function mountedViews(page) {
	for (const [tab, views] of Object.entries(VIEWS)) {
		assert.equal(page.$(`la-group-${tab}`).getAttribute('data-tab-of'), tab);
		const steps = page.one(`nav[data-steps-of="${tab}"]`);
		assert.ok(steps.classList.contains(HUE[tab]), tab);
		assert.equal(steps.getAttribute('aria-labelledby'), `la-group-${tab}`);
		assert.deepEqual(
			Array.from(steps.querySelectorAll('button'), (b) => [b.id, b.getAttribute('data-view')]),
			views.map((view) => [`la-tab-${view}`, view])
		);
		for (const view of views) {
			const section = page.$(`view_${view}`);
			assert.equal(section.getAttribute('data-tab'), tab, view);
			assert.ok(section.classList.contains(HUE[tab]), view);
			assert.equal(page.$(`la-tab-${view}`).textContent, EN[`layout_analysis.tab.${view}`], view);
		}
	}
	// One sheet per filter, each closed by its own button.
	for (const side of ['text', 'board', 'layouts', 'score', 'help']) {
		const sheet = page.$(`la-side-${side}`);
		assert.equal(page.one(`.la-open[data-side="${side}"]`).getAttribute('aria-controls'), sheet.id);
		assert.equal(sheet.getAttribute('aria-labelledby'), `la-side-${side}-title`);
		assert.equal(sheet.querySelector('.la-side-close').textContent, EN['common.close']);
	}
	// The shortcuts option of the text sheet, in the Comparer's own classes.
	const box = page.$('la-shortcuts-box');
	assert.equal(box.querySelector('input').id, 'la-shortcuts');
	assert.equal(box.querySelector('p').className, 'la-check');
	assert.equal(page.$('la-shortcuts-help').className, 'la-muted');
	assert.equal(page.$('la-shortcuts-list').className, 'la-column-list');
	assert.equal(page.one('#la-shortcuts-list legend').className, 'la-sr-only');
}

/** A button of the other page's tab, alone under a root and wired anew. */
function pressed(root, name, host) {
	const button = document.createElement('button');
	button.setAttribute('data-go', 'table');
	root.replaceChildren(button);
	window.LAYOUT_ANALYSIS_SHARED_VIEW.wire(
		root,
		name,
		() => ({ corpus: 'fr', keyboard: 'iso' }),
		host
	);
	button.click();
}

/** The app's window hands over through its own host, and nothing else. */
function hostedHandover(page) {
	const root = document.createElement('div');
	for (const view of ['prepare', null]) {
		const button = document.createElement('button');
		if (view) button.setAttribute('data-go', view);
		root.append(button);
	}
	const [go, other] = root.children;
	let inUse = { corpus: 'first', keyboard: 'iso' };
	const hosted = [];
	window.LAYOUT_ANALYSIS_SHARED_VIEW.wire(
		root,
		'optimizer',
		() => inUse,
		(value) => hosted.push(value)
	);
	// What is shared is read when the tab is pressed, not when it is wired.
	inUse = { corpus: 'fr', keyboard: 'ansi' };
	other.click();
	go.click();
	assert.deepEqual(hosted, [{ view: 'prepare', corpus: 'fr', keyboard: 'ansi' }]);
	assert.equal(page.sessionStorage.length, 0);
	assert.deepEqual(page.location.navigations, []);
}

/** A page alone, or in the site's frame: this tab's storage, then the other page. */
function handover(page, [name, key, path, message]) {
	const shared = window.LAYOUT_ANALYSIS_SHARED_VIEW;
	const root = document.createElement('div');
	const store = page.sessionStorage;
	const handed = { view: 'table', corpus: 'fr', keyboard: 'iso' };
	const { origin } = page.location;
	const address = `${origin}/studio/${path}/index.html?lang=fr`;
	page.location.navigations.length = 0;
	pressed(root, name);
	assert.deepEqual(page.location.navigations, [address]);
	// Each page's own waiting place, under the Studio's prefix.
	const stored = store.key(0);
	assert.equal(stored.slice(stored.indexOf('.')), key);
	assert.deepEqual(JSON.parse(store.getItem(stored)), handed);
	// Taken once.
	assert.deepEqual(shared.take(name), handed);
	assert.equal(shared.take(name), null);
	assert.equal(store.length, 0);

	// In a frame the site's page is told, and nothing navigates.
	const posted = [];
	const top = window.parent;
	window.parent = { postMessage: (data, origin) => posted.push([data, origin]) };
	page.location.navigations.length = 0;
	pressed(root, name);
	window.parent = top;
	assert.equal(typeof message, 'string');
	assert.deepEqual(posted, [[{ type: message }, origin]]);
	assert.deepEqual(page.location.navigations, []);

	// A refused storage still opens the other page.
	store.closed = true;
	pressed(root, name);
	assert.deepEqual(page.location.navigations, [address]);
	assert.equal(shared.take(name), null);
	store.closed = false;
	store.clear();
	return stored;
}

/** Both pages' handovers, and a damaged one read as none. */
function handovers(page) {
	const files = window.LAYOUT_ANALYSIS_FILES;
	hostedHandover(page);
	handover(page, [
		'optimizer',
		'.studio.optimizer_view.v1',
		'layout_optimizer',
		files.OPEN_OPTIMIZER_MESSAGE
	]);
	const comparerKey = handover(page, [
		'comparer',
		'.studio.comparer_view.v1',
		'layout_analysis',
		files.OPEN_COMPARER_MESSAGE
	]);
	page.sessionStorage.setItem(comparerKey, '{not json');
	assert.equal(window.LAYOUT_ANALYSIS_SHARED_VIEW.take('comparer'), null);
}

/** The shared text and keyboard chosen as a reader would, when listed. */
function choosing() {
	const shared = window.LAYOUT_ANALYSIS_SHARED_VIEW;
	const box = document.createElement('div');
	const select = (values) => {
		const node = document.createElement('select');
		for (const value of values) {
			const option = document.createElement('option');
			option.value = value;
			node.append(option);
		}
		box.append(node);
		node.value = values[0];
		return node;
	};
	const corpora = select(['en', 'fr']);
	const keyboards = select(['iso', 'ansi']);
	const changes = [];
	box.addEventListener('change', (event) => changes.push(event.target.value));
	for (const [corpus, keyboard, expected, heard] of [
		['fr', 'ansi', ['fr', 'ansi'], ['fr', 'ansi']],
		['fr', 'ansi', ['fr', 'ansi'], []],
		['de', 'ortho', ['fr', 'ansi'], []],
		['en', 'ansi', ['en', 'ansi'], ['en']]
	]) {
		changes.length = 0;
		shared.choose(corpora, keyboards, { corpus, keyboard });
		assert.deepEqual([corpora.value, keyboards.value], expected, `${corpus} ${keyboard}`);
		assert.deepEqual(changes, heard, `${corpus} ${keyboard}`);
	}
}

async function main() {
	const page = await mount({ width: 0, search: '?lang=fr' });
	tabBar();
	mountedViews(page);
	handovers(page);
	choosing();
	console.log('analysers markup: ok');
}

main().catch((e) => {
	console.error(e);
	process.exit(1);
});
