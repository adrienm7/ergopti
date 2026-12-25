// tools/test/analyzer-comparer/state-host.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer and Its Host
 * DESCRIPTION:
 * The mount's refusals, the host's corpora and layouts and the state of
 * « My typing » as the app reports it, before and after the mount.
 * ==============================================================================
 */

'use strict';

require('./state-fast-ids.cjs');
const assert = require('node:assert/strict');
const { mount, corpusOf, read, dom } = require('../lib/comparer-mount.cjs');
const {
	say,
	value,
	options,
	ticked,
	boxOf,
	nameOf,
	ownLayout,
	IDLE
} = require('./state-helpers.cjs');

/** The mount's own refusals, the host of the options and « My typing » early. */
async function mountContract() {
	const early = [];
	const p = await mount({
		saved: { selected: ['qwerty'] },
		host: null,
		search: '?layouts=qwerty&corpus=fr_swann',
		mountOptions: { host: { corpora: [corpusOf('given')] } },
		before: () => {
			// The app's events arrive once the script listens, before the mount.
			let api;
			Object.defineProperty(window, 'LAYOUT_ANALYSIS_COMPARER', {
				configurable: true,
				set: (next) => {
					api = next;
					early.length = 0;
				},
				get: () => {
					if (early.length === 0) {
						early.push(true);
						document.dispatchEvent(
							new dom.CustomEvent('studio-ngrams-state', {
								detail: { state: 'loading' }
							})
						);
					}
					return api;
				}
			});
		}
	});
	const mine = options(p, 'la-corpus').find((o) => o.value === 'my_typing');
	assert.equal(mine.textContent, say('layout_analysis.corpus.my_typing_loading'));
	assert.equal(mine.disabled, true);
	assert.ok(
		options(p, 'la-corpus').some((o) => o.value === 'given'),
		'the host of the options'
	);
	assert.equal(p.root.classList.contains('layout-analysis'), true);
	const state = (detail) =>
		p.fire(p.document, 'studio-ngrams-state', { detail }).then(() => {
			const entry = options(p, 'la-corpus').find((o) => o.value === 'my_typing');
			return entry ? [entry.textContent, entry.title, entry.disabled] : null;
		});
	assert.deepEqual(await state({ state: 'failed', reason: 'no store' }), [
		say('layout_analysis.corpus.my_typing_unavailable'),
		'no store',
		true
	]);
	assert.equal(await state({ state: 'ready' }), null);
	await state({ state: 'loading', reason: 'x' });
	assert.equal(await state(null), null);
	const api = p.api;
	assert.throws(() => api.mount(null), /mount needs an element/);
	assert.throws(() => api.mount({}), /mount needs an element/);
	assert.throws(() => api.mount(p.root), /already mounted/);
	Object.defineProperty(window, 'LAYOUT_ANALYSIS_COMPARER', {
		configurable: true,
		writable: true,
		value: api
	});
}

/** The host's corpus on a first visit, its layouts beside the library's. */
async function hostFirst() {
	const E = read('LAYOUT_ANALYSIS');
	const rows = ownLayout('host_1', 'Host layout');
	const p = await mount({
		saved: { selected: ['qwerty', 'host_1'] },
		host: { corpora: [corpusOf('first'), corpusOf('second', 'abc')], layouts: [rows] }
	});
	assert.equal(value(p, 'la-corpus'), 'first');
	assert.deepEqual(ticked(p).sort(), ['Host layout', nameOf('qwerty')].sort());
	assert.match(p.text('la-status'), /^2\s+layouts\s+compared/);
	assert.equal(
		boxOf(p, 'Host layout').closest('.la-layout-item').classList.contains('la-own'),
		false,
		'the host’s layouts are not the list’s to remove'
	);
	assert.ok(E);
}

async function main() {
	// The first mount loads the page scripts the helpers read.
	await mount({ saved: IDLE });
	await mountContract();
	await hostFirst();
	console.log('[OK] the Comparer’s host contract');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
