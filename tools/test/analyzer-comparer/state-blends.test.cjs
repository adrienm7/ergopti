// tools/test/analyzer-comparer/state-blends.test.cjs

/**
 * ==============================================================================
 * MODULE: The Blend the Comparer Saved
 * DESCRIPTION:
 * A saved blend is kept while every part still reads, mixed again when it was
 * the corpus compared, and said lost when it cannot be.
 * ==============================================================================
 */

'use strict';

require('./state-fast-ids.cjs');
const assert = require('node:assert/strict');
const { mount, read } = require('../lib/comparer-mount.cjs');
const { say, resave, IDLE, value } = require('./state-helpers.cjs');

/** Saved blends: kept when every part still reads, mixed again or said lost. */
async function savedBlends() {
	const custom = { hash: 'h', tables: read('LAYOUT_ANALYSIS').ngramsFromText('abc') };
	const part = (id, weight = 1) => ({ id, weight });
	const cases = [
		[[part('custom')], {}, null],
		[[part('custom')], { custom }, [part('custom')]],
		[[part('blend')], {}, null],
		[[part('sample')], {}, [part('sample')]],
		[[part('nope')], {}, null],
		[[part('sample', -1), part('sample')], {}, null],
		[[part('sample', 0)], {}, null],
		[[part('sample'), part('sample'), part('sample'), part('sample')], {}, null],
		[[null], {}, null]
	];
	for (const [blend, more, expected] of cases) {
		const p = await mount({ saved: { corpus: 'custom', selected: [], ...more, blend } });
		if (more.custom) {
			await p.settle();
		}
		await resave(p);
		assert.deepEqual(p.saved().blend, expected, JSON.stringify(blend));
	}
	const lost = await mount({ saved: { corpus: 'blend', selected: [], blend: [part('custom')] } });
	assert.equal(lost.text('la-blend-status'), say('layout_analysis.blend.lost'));
	const linked = await mount({
		saved: { corpus: 'blend', selected: [], blend: null },
		search: '?corpus=fr_swann'
	});
	assert.equal(linked.text('la-blend-status'), '');
	const again = await mount({
		saved: { corpus: 'blend', selected: [], blend: [part('sample', 4)] }
	});
	assert.equal(value(again, 'la-corpus'), 'blend', 'the blend compared last time is mixed again');
	assert.equal(value(again, 'la-blend-weight-0'), '4');
}

async function main() {
	// The first mount loads the page scripts the helpers read.
	await mount({ saved: IDLE });
	await savedBlends();
	console.log('[OK] the Comparer’s saved blends');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
