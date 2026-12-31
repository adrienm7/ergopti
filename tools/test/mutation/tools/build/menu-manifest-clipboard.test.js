// tools/test/mutation/tools/build/menu-manifest-clipboard.test.js

/**
 * ==============================================================================
 * MODULE: Clipboard Menu Choices Mutation Suite
 * DESCRIPTION:
 * Pins clipboard-menu-choices.cjs through the menu builder: the values
 * and labels of each limit of the clipboard history, and every disagreement
 * between the feature and clipboard.json, read by its message.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { CLIPBOARD, loadMenuBuilder } from './lib/menu-manifest.js';

const builder = loadMenuBuilder();

const VALUE = 'menu.clipboard_history.value.';
const LIMITS = {
	days: [
		[0, 1],
		1,
		[
			[1, 'day'],
			[0, 'no_limit']
		]
	],
	most: [
		[0, 200],
		200,
		[
			[200, 'copies', '200 '],
			[0, 'no_limit']
		]
	],
	longest: [
		[100000, 500000],
		100000,
		[
			[100000, 'characters', '100\u202f000 '],
			[500000, 'characters', '500\u202f000 ']
		]
	],
	heaviest: [
		[1000000, 4000000],
		1000000,
		[
			[1000000, 'characters', '1\u202f000\u202f000 '],
			[4000000, 'characters', '4\u202f000\u202f000 ']
		]
	],
	code_minutes: [
		[-1, 1],
		1,
		[
			[1, 'minute'],
			[-1, 'as_others']
		]
	],
	sensitive_minutes: [
		[-1, 0, 1],
		1,
		[
			[0, 'never'],
			[1, 'minute'],
			[-1, 'as_others']
		]
	],
	pictures_most: [
		[0, 10],
		10,
		[
			[10, 'pictures', '10 '],
			[0, 'no_limit']
		]
	],
	pictures_days: [
		[0, 7],
		7,
		[
			[7, 'week'],
			[0, 'no_limit']
		]
	],
	picture_megabytes: [
		[0, 4],
		4,
		[
			[4, 'megabytes', '4 '],
			[0, 'no_limit']
		]
	],
	pictures_megabytes: [
		[0, 64],
		64,
		[
			[64, 'megabytes', '64 '],
			[0, 'no_limit']
		]
	]
};

/** Projects one limit of the clipboard history. */
function limit(id, fields, run = builder) {
	const path = `clipboard.${id}`;
	const row = { type: 'choice', id: 'mode', path, i18n: 'm', choice_registry: path };
	const lines = Object.entries({ id, type: 'number', ...fields }).map(
		([key, value]) => `${key} = ${JSON.stringify(value)}`
	);
	run.projectChoices({ main: [row] }, ['[[features.clipboard]]', ...lines, ''].join('\n'));
	return row;
}

for (const [id, [preset_values, usual, choices]] of Object.entries(LIMITS))
	test(`the clipboard's ${id} offers the values of clipboard.json, in its order`, () => {
		const fields = { preset_values, default: usual, recommended: usual };
		assert.deepEqual(
			limit(id, fields).choices,
			choices.map(([value, word, label_prefix]) => ({
				value,
				i18n: VALUE + word,
				...(label_prefix && { label_prefix })
			}))
		);
		const message = `clipboard.${id}: the presets are those of clipboard.json, and the default is one of them`;
		for (const wrong of [
			{ preset_values: [...preset_values, 9999999] },
			{ default: 3 },
			{ recommended: 3 },
			{ type: 'string' }
		])
			assert.throws(() => limit(id, { ...fields, ...wrong }), { message });
	});

test('a duration no word names is refused', () => {
	const run = loadMenuBuilder({
		sources: {
			'/shared/clipboard/clipboard.json': JSON.stringify({
				...CLIPBOARD,
				days: [{ count: 1 }, { count: 2 }]
			})
		}
	});
	assert.throws(() => limit('days', { preset_values: [1, 2], default: 1, recommended: 1 }, run), {
		message: 'clipboard.days: no word names 2'
	});
});
