// tools/test/mutation/tools/maintainer-live/checks-number-row.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, The Number Row Per Layout
 * DESCRIPTION:
 * Every ordering typed on every installed layout, the expected text built from
 * what the system says each key types.
 * ==============================================================================
 */

import test from 'node:test';

import { assertPass, assertVerdict } from './lib/expect.cjs';

// base/shift of the ten keys: a digit on the base level in the fourth key.
const KEYS = ['&/1', 'é/2', '"/3', '4/x', '(/5', '-/6', 'è/7', '_/8', 'ç/9', 'à/0'];
const TYPED = { native: '&é"4(-è_çà', digits: '1234567890', symbols: '&é"x(-è_çà' };
const ORDERS = ['native', 'digits', 'symbols'];

/**
 * A driver with two layouts typing what its ordering says.
 * @param {object} [o] layouts, keys, typed(order, hkl), errors.
 */
function world(o = {}) {
	return {
		skip: o.skip,
		script: (name) => {
			const order = name.replace('layouts-', '');
			let hkl = '';
			return {
				errors: o.errors,
				run: {
					keyboard_layouts: `layouts=${(o.layouts ?? ['040c', '0409']).join(' ')}`,
					edit_layout: (args) => {
						hkl = args[0];
					},
					layout_row: () => `hkl=${hkl} mode=${order} row=${(o.keys ?? KEYS).join(' ')}`,
					edit_value: () => `value=${o.typed?.(order, hkl) ?? TYPED[order]}`
				}
			};
		}
	};
}
const ID = 'number-row-layouts';
const seen = ORDERS.flatMap((order) =>
	['040c', '0409'].map((hkl) => `${order}/${hkl}=${order}`)
).join(', ');

test('number-row-layouts passes when every layout types its table', async () => {
	await assertPass(ID, world(), `typed as the system tables say: ${seen}`);
});

test('a key that types nothing or a dead key is not judged', async () => {
	for (const bad of ['dead/1', '/1']) {
		const keys = ['&/1', 'é/2', '"/3', bad, '(/5', '-/6', 'è/7', '_/8', 'ç/9', 'à/0'];
		const skipped = ['native', 'symbols'].flatMap((order) =>
			['040c', '0409'].map((hkl) => `${order}/${hkl}: a dead or empty key, not judged`)
		);
		const [native0, native1, symbols0, symbols1] = skipped;
		await assertVerdict(
			ID,
			world({ keys }),
			'PASS',
			`typed as the system tables say: ${[native0, native1, 'digits/040c=digits', 'digits/0409=digits', symbols0, symbols1].join(', ')}`
		);
	}
});

test('a layout typing something else is named with both texts', async () => {
	await assertVerdict(
		ID,
		world({ typed: (order, hkl) => (hkl === '0409' && order === 'digits' ? '123' : TYPED[order]) }),
		'FAIL',
		'digits on 0409 (digits): typed "123", expected "1234567890"'
	);
});

test('an error of any ordering is reported', async () => {
	await assertVerdict(
		ID,
		world({ errors: ['[ERROR] n'] }),
		'FAIL',
		ORDERS.map((order) => `${order}: the log holds an error: [ERROR] n`).join('; ')
	);
});

test('number-row-layouts needs another driver to be closed', async () => {
	await assertVerdict(ID, world({ skip: 'busy' }), 'NOT EXECUTED', 'busy');
});
