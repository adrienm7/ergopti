// tools/test/analyzer-formats/library_layouts.complete.test.cjs

/**
 * ==============================================================================
 * MODULE: Named Library Layout Tests
 * DESCRIPTION:
 * What board/library_layouts.js promises a page given only the names of the
 * library's layouts: they are completed in place from one script, loaded once,
 * and a failed load is said and tried again.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');
const { createDocument } = require('./dom.cjs');

/** A page holding a library, and the module loaded in it. */
function page(layouts, script = 'layouts.js') {
	const document = createDocument();
	const window = { LAYOUT_ANALYSIS_DATA: { layouts, layouts_script: script } };
	const library = load('board/library_layouts.js', 'LAYOUT_ANALYSIS_LIBRARY', {
		window,
		document
	});
	return { library, document, scripts: () => document.head.querySelectorAll('script') };
}

/**
 * The promise, or a failure when it settles no way: a promise left pending
 * would let Node exit successfully with the test unfinished.
 */
function settled(promise) {
	let timer;
	const late = new Promise((_, reject) => {
		timer = setTimeout(() => reject(new Error('a promise was left pending')), 1000);
	});
	return Promise.race([promise, late]).finally(() => clearTimeout(timer));
}

module.exports = async () => {
	// ==============================
	// ======= 1/ Whole =============
	// ==============================

	const whole = page([{ id: 'a', rows: {} }]);
	const [a] = [{ id: 'a', rows: {} }];
	assert.equal(whole.library.isWhole(a), true);
	assert.equal(whole.library.isWhole({ id: 'a' }), false);
	assert.equal(await settled(whole.library.complete(a)), a);
	whole.library.prepare();
	assert.equal(whole.scripts().length, 0, 'nothing to load');

	// ==============================
	// ======= 2/ Completing ========
	// ==============================

	const layouts = [{ id: 'a', rows: {} }, { id: 'b' }, { id: 'c' }];
	const named = page(layouts);
	const first = named.library.complete(layouts[1]);
	const other = named.library.complete(layouts[2]);
	named.library.prepare();
	assert.equal(named.scripts().length, 1, 'one load for every caller');
	const [node] = named.scripts();
	assert.equal(node.src, 'layouts.js');
	named.library.fill([
		{ id: 'c', rows: { KeyQ: ['c'] } },
		{ id: 'b', rows: { KeyQ: ['b'] }, dead: {} }
	]);
	node.onload();
	assert.equal(await settled(first), layouts[1]);
	assert.equal(await settled(other), layouts[2]);
	assert.deepStrictEqual(layouts[1], { id: 'b', rows: { KeyQ: ['b'] }, dead: {} });
	assert.deepStrictEqual(layouts[2], { id: 'c', rows: { KeyQ: ['c'] } });

	// The script loaded but left a layout without keys.
	const short = [{ id: 'lost' }];
	const gap = page(short);
	const asked = gap.library.complete(short[0]);
	gap.scripts()[0].onload();
	await assert.rejects(settled(asked), { message: 'library layouts: lost has no keys' });

	const bare = [{ id: 'b' }];
	await assert.rejects(settled(page(bare, '').library.complete(bare[0])), {
		message: 'library layouts: a layout has no keys and no script to load'
	});

	// ==============================
	// ======= 3/ Failed load =======
	// ==============================

	const retried = [{ id: 'b' }];
	const flaky = page(retried);
	const failed = flaky.library.complete(retried[0]);
	const [broken] = flaky.scripts();
	broken.onerror();
	await assert.rejects(settled(failed), { message: 'library layouts: layouts.js did not load' });
	assert.equal(flaky.scripts().length, 0, 'the failed script is taken away');
	const second = flaky.library.complete(retried[0]);
	assert.equal(flaky.scripts().length, 1, 'the next choice loads again');
	assert.notEqual(flaky.scripts()[0], broken);
	flaky.library.fill([{ id: 'b', rows: {} }]);
	flaky.scripts()[0].onload();
	assert.equal(await settled(second), retried[0]);

	// A load made ahead of a choice that fails is left to that choice to say.
	const unhandled = [];
	const note = (reason) => unhandled.push(reason);
	process.on('unhandledRejection', note);
	try {
		const early = page([{ id: 'a', rows: {} }, { id: 'b' }]);
		early.library.prepare();
		assert.equal(early.scripts().length, 1, 'one layout without keys is enough to load');
		early.scripts()[0].onerror();
		await new Promise((resolve) => setTimeout(resolve, 10));
		assert.deepStrictEqual(unhandled, []);
	} finally {
		process.removeListener('unhandledRejection', note);
	}
};
