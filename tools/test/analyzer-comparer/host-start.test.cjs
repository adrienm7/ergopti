// tools/test/analyzer-comparer/host-start.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's start
 * DESCRIPTION:
 * A framing parent, the site's standalone <main>, tables that arrive early, the
 * host's store, a saved blend and the undo history.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	own,
	open,
	words,
	strings,
	read,
	corpusOf,
	libraryEntry,
	SAMPLE,
	dom,
	tr,
	names,
	item,
	input
} = require('./host-helpers.cjs');

const HEIGHT = 'ergopti-layout-analysis:height';
const turn = () => new Promise((done) => setTimeout(done, 10));
/** A library layout under another id and name, the visitor's own. */
const mine = (id, name) => ({ ...libraryEntry('qwerty'), id, name, origin: 'user' });
const rejections = [];
process.on('unhandledRejection', (error) => rejections.push(error));

async function framing() {
	const realParent = window.parent;
	const sent = [];
	try {
		// Framed: the height is told once the page is laid out, the observer's first
		// call, and again when the body changes size.
		const page = await open({
			autostart: true,
			before(p) {
				window.parent = { postMessage: (message, origin) => sent.push({ message, origin }) };
				p.document.documentElement.rect = { x: 0, y: 0, width: 800, height: 1234 };
			}
		});
		const watching = page.observers.filter(
			({ kind, observer }) => kind === 'ResizeObserver' && observer.targets.has(page.document.body)
		);
		assert.equal(watching.length, 1);
		watching[0].observer.callback([]);
		assert.deepEqual(sent, [{ message: { type: HEIGHT, height: 1234 }, origin: '*' }]);
		page.document.documentElement.rect.height = 99;
		watching[0].observer.callback([]);
		assert.deepEqual(sent[1], { message: { type: HEIGHT, height: 99 }, origin: '*' });
		assert.equal(page.$('la-corpus').value, 'sample', 'the standalone page mounted itself');

		// A host that mounts the Comparer itself asks for no height.
		sent.length = 0;
		await open({
			before() {
				window.parent = { postMessage: (message) => sent.push(message) };
			}
		});
		assert.deepEqual(sent, []);
	} finally {
		window.parent = realParent;
	}
	// A page on its own has no parent to tell.
	const alone = await open({ autostart: true });
	assert.deepEqual(alone.posted, []);
}

/** A browser without ResizeObserver is told the height once. */
async function framingWithoutObserver() {
	const realParent = window.parent;
	const realObserver = window.ResizeObserver;
	const sent = [];
	try {
		await open({
			autostart: true,
			before() {
				window.parent = { postMessage: (message) => sent.push(message.type) };
				window.ResizeObserver = undefined;
			}
		});
		assert.deepEqual(sent, ['ergopti-layout-analysis:height']);
	} finally {
		window.parent = realParent;
		window.ResizeObserver = realObserver;
	}
}

async function early() {
	const page = await open({
		autostart: true,
		before: (p) => (p.document.readyState = 'loading')
	});
	const api = page.api;
	for (const [method, argument] of [
		['setCorpus', { id: 'x', tables: {} }],
		['addLayouts', []],
		['compare', []],
		['setFormat', '75'],
		['openSheet', 'text'],
		['useShared', {}],
		['onResults', () => {}]
	])
		assert.throws(() => api[method](argument), {
			message: 'layout_analysis: the Comparer is not mounted'
		});
	// The app's tables and their state arrive before the page is read.
	const emit = (type, detail) => page.document.dispatchEvent(new dom.CustomEvent(type, { detail }));
	emit('studio-ngrams-state', { state: 'loading' });
	emit('studio-ngrams', corpusOf('x', SAMPLE).tables);
	emit('DOMContentLoaded');
	await page.settle();
	assert.equal(page.$('la-corpus').value, 'my_typing');

	const waiting = await open({
		autostart: true,
		before: (p) => (p.document.readyState = 'loading')
	});
	waiting.document.dispatchEvent(
		new dom.CustomEvent('studio-ngrams-state', { detail: { state: 'failed', reason: 'why' } })
	);
	waiting.document.dispatchEvent(new dom.Event('DOMContentLoaded'));
	await waiting.settle();
	const option = waiting.$('la-corpus').options.find((o) => o.value === 'my_typing');
	assert.equal(option.textContent, tr('layout_analysis.corpus.my_typing_unavailable'));
	assert.equal(option.title, 'why');
	assert.equal(waiting.$('la-corpus').value, 'sample');
}

/** Waits for what the page does after it has settled (a link read, a store). */
async function until(page, condition, what) {
	for (let i = 0; i < 300 && !condition(); i++) await turn();
	await page.settle();
	assert.ok(condition(), what);
}

async function hostStore() {
	const kept = mine('kept', 'Kept');
	const page = await open({ host: { store: { list: () => Promise.resolve([kept]) } } });
	await until(page, () => names(page).includes('Kept'), 'the stored layout is listed');
	assert.ok(item(page, 'Kept').classList.contains('la-own'), 'it is the user’s to manage');
	assert.ok(item(page, 'Kept').querySelector('input').checked);
	assert.ok(!item(page, own.name).classList.contains('la-own'));

	// The store answers after the first comparison, whose own status is then written.
	let refuse;
	const answer = new Promise((_resolve, reject) => (refuse = reject));
	const failed = await open({ host: { store: { list: () => answer } } });
	refuse(new Error('disk'));
	await failed.settle();
	assert.equal(failed.text('la-status'), tr('layout_analysis.status.store_failed'));
}

async function savedBlends() {
	const D = read('LAYOUT_ANALYSIS_DATA');
	const [first, second] = D.corpora;
	const recipe = [
		{ id: first.id, weight: 3 },
		{ id: second.id, weight: 1 }
	];
	const page = await open({ saved: { corpus: 'blend', blend: recipe } });
	await until(page, () => page.$('la-corpus').value === 'blend', 'the blend is mixed again');
	assert.equal(page.$('la-blend-weight-0').value, '3');
	assert.equal(page.$('la-blend-corpus-1').value, second.id);
	assert.ok(!page.text('la-blend-status').includes(tr('layout_analysis.blend.lost')));

	// A blend of an own text that is gone says so, unless a link names another text.
	const lost = [{ id: 'gone', weight: 1 }];
	const saved = { corpus: 'blend', blend: lost };
	const alone = await open({ saved });
	assert.equal(alone.text('la-blend-status'), tr('layout_analysis.blend.lost'));
	const other = await open({ saved, search: '?corpus=sample' });
	assert.equal(other.text('la-blend-status'), '');
	const mixed = await open({ saved, search: `?blend=${first.id}:1` });
	await until(mixed, () => mixed.$('la-corpus').value === 'blend', 'the link’s blend');
	assert.ok(!mixed.text('la-blend-status').includes(tr('layout_analysis.blend.lost')));
	const fine = await open({ saved: { corpus: 'sample' } });
	assert.equal(fine.text('la-blend-status'), '');

	// A blend that cannot be loaded says so, and the error still reaches the report.
	delete (window.LAYOUT_ANALYSIS_CORPORA || {})[first.id];
	rejections.length = 0;
	const failed = await open({
		saved: { corpus: 'blend', blend: recipe },
		before: (p) => p.failScripts.add(first.script.split('/').pop())
	});
	await until(
		failed,
		() => failed.text('la-blend-status') === tr('layout_analysis.blend.failed'),
		'the failure is said'
	);
	assert.equal(rejections.length, 1);
}

async function history() {
	const page = await open();
	let count = 0;
	page.api.onResults(() => count++);
	const undo = page.$('la-undo');
	const share = page.$('la-share');
	assert.ok(undo.parentNode.nextElementSibling === share, 'the buttons sit before the link’s');
	const can = () => page.$('la-undo').getAttribute('aria-disabled') === 'false';
	assert.equal(can(), false);

	// A fingering edit is a step, and the layouts are typed again on it.
	const F = read('window.LAYOUT_ANALYSIS_FINGERING');
	const before = count;
	const empty = F.snapshot();
	page.one('#la-fingering select').value = 'angle';
	await page.fire(page.one('#la-fingering select'), 'change');
	assert.notDeepEqual(F.snapshot(), empty, 'the profile changed');
	assert.ok(count > before, 'compared again');
	assert.equal(
		page.$('la-undo').getAttribute('aria-label'),
		tr('edit_history.undo_step', { step: tr('edit_history.step.fingering') })
	);

	// Ctrl+Z undoes from the page or from nowhere, not from elsewhere or unseen.
	const changed = () => JSON.stringify(F.snapshot()) !== JSON.stringify(empty);
	const key = async (from) => {
		await page.fire(from, 'keydown', { key: 'z', ctrlKey: true });
	};
	const outside = page.document.createElement('button');
	page.document.body.append(outside);
	outside.focus();
	await key(outside);
	assert.ok(changed(), 'focus elsewhere');
	page.$('la-share').focus();
	page.root.setAttribute('hidden', '');
	await key(page.$('la-share'));
	assert.ok(changed(), 'the page is hidden');
	page.root.removeAttribute('hidden');
	await key(page.$('la-share'));
	assert.ok(!changed(), 'undone from inside');
	for (const from of [page.document.body, page.document.documentElement]) {
		await page.fire(from, 'keydown', { key: 'y', ctrlKey: true });
		assert.ok(changed(), 'redone');
		page.document.activeElement?.blur?.();
		if (from.focus) from.focus();
		await key(from);
		assert.ok(!changed(), from.localName);
	}

	// The buttons' words follow the page's language.
	window._i18n_strings = strings('fr');
	page.document.dispatchEvent(new dom.Event('i18n:applied'));
	await page.settle();
	assert.equal(page.$('la-undo').textContent, words(strings('fr'), 'edit_history.undo'));
}

async function main() {
	// The first mount loads the page’s scripts, which the corpora are built with.
	await open();
	await framing();
	await framingWithoutObserver();
	await early();
	await hostStore();
	await savedBlends();
	await history();
	console.log("the comparer's start: OK");
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
