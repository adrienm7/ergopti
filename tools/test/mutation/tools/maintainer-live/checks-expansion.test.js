// tools/test/mutation/tools/maintainer-live/checks-expansion.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, What Typing Expands
 * DESCRIPTION:
 * The preview bubble and the expansion, asa typed fast, and a personal rule
 * against the shipped one, against a scripted screen.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { assertPass, assertVerdict, runCheck } from './lib/expect.cjs';

const PREVIEW = 'hotstring-preview-boundaries';
const ROWS = {
	'(asa': { completion: ' ', output: 'ASA' },
	asa: { completion: '§', output: 'ASA' },
	c: { completion: '¤', output: 'c’est' }
};
const TYPED = { '(asa': '(ASA ', asa: 'ASA§', c: 'c’est' };

/**
 * A screen whose bubble and expansion agree. `o` bends it, per typed word.
 * @param {object} [o] typed, computed, painted, errors, skip.
 */
function previewWorld(o = {}) {
	let word = '';
	const rows = (o2, key) => {
		const row = o2 && key in o2 ? o2[key] : [ROWS[key]];
		// A second row of the other kind must never be the one judged.
		const other = { completion: key === 'c' ? ' ' : '¤', output: 'other' };
		return [other, ...row];
	};
	return {
		skip: o.skip,
		script: {
			errors: o.errors,
			type: (lines) => {
				const text = lines.find(([kind]) => kind === 'text')?.[1];
				if (text && text !== '¤' && text !== '§') word = text;
			},
			run: {
				preview_state: () =>
					JSON.stringify({
						buffer: word,
						computed: rows(o.computed, word),
						visible: rows(o.painted ?? o.computed, word)
					}),
				edit_value: () => `value=${o.typed?.[word] ?? TYPED[word]}`
			}
		}
	};
}
const PREVIEW_PASS = [
	'a parenthesis before the word: "ASA" -> "(ASA "',
	'the custom delimiter §: "ASA" -> "ASA§"',
	'the magic key changed to ¤: "c’est" -> "c’est"'
].join('; ');

test('the preview passes when the bubble and the expansion agree', async () => {
	await assertPass(PREVIEW, previewWorld(), PREVIEW_PASS);
});

const paren = 'a parenthesis before the word';
for (const [name, o, detail] of [
	[
		'another text typed',
		{ typed: { '(asa': '(asa ASA' } },
		`${paren}: typed "(asa ASA", "(ASA " expected`
	],
	[
		'no preview row',
		{ computed: { asa: [] }, painted: {} },
		'the custom delimiter §: no preview row after "asa" (buffer "asa")'
	],
	[
		'a preview the key did not type',
		{ computed: { asa: [{ completion: '§', output: 'Asa' }] } },
		'the custom delimiter §: the preview offered "Asa", the key typed "ASA§"'
	],
	[
		'nothing painted',
		{ painted: { asa: [] } },
		'the custom delimiter §: the bubble painted nothing, the preview computed "ASA"'
	],
	[
		'another bubble',
		{ painted: { c: [{ completion: '¤', output: 'ces' }] } },
		'the magic key changed to ¤: the bubble painted "ces", the preview computed "c’est"'
	],
	[
		'the old magic key still answered',
		{ computed: { '(asa': [ROWS['(asa'], { completion: '★', output: 'x' }] } },
		`${paren}: a row still answers the old magic key ★`
	],
	['an error', { errors: ['[ERROR] p'] }, 'the log holds an error: [ERROR] p']
])
	test(`the preview check fails on ${name}`, async () => {
		await assertVerdict(PREVIEW, previewWorld(o), 'FAIL', detail);
	});

test('the preview check is not judged beside another driver', async () => {
	await assertVerdict(PREVIEW, previewWorld({ skip: 'busy' }), 'NOT EXECUTED', 'busy');
});

const ASA_ID = 'asa-space-fast';
const asaWorld = (o = {}) => ({
	skip: o.skip,
	script: { errors: o.errors, run: { edit_value: `value=${o.typed ?? 'ASA '.repeat(20)}` } }
});

test('asa typed fast twenty times must give ASA twenty times', async () => {
	const { verdict } = await runCheck(ASA_ID, asaWorld());
	const section = /\(section (\w+)\)$/.exec(verdict.detail)[1];
	await assertPass(ASA_ID, asaWorld(), `20 fast asa + Space typed 20 ASA (section ${section})`);
});

test('asa fast names the wrong words once each', async () => {
	const typed = `${'ASA '.repeat(17)}asa asa Asa `;
	await assertVerdict(
		ASA_ID,
		asaWorld({ typed }),
		'FAIL',
		`20 words, 3 not ASA (asa, Asa): "${typed}"`
	);
});

test('asa fast fails on an error and is not judged beside another driver', async () => {
	await assertVerdict(
		ASA_ID,
		asaWorld({ errors: ['[ERROR] a'] }),
		'FAIL',
		'the log holds an error: [ERROR] a'
	);
	await assertVerdict(ASA_ID, asaWorld({ skip: 'busy' }), 'NOT EXECUTED', 'busy');
});

const PERSONAL = 'personal-priority-and-left';
function personalWorld(o = {}) {
	return {
		skip: o.skip,
		script: (name) => {
			const values = name === 'bundled' ? [o.alone ?? 'sur '] : [o.won ?? 'SRU ', o.caret ?? '(X)'];
			return {
				errors: o.errors,
				run: { edit_value: values.map((value) => `value=${value}`) }
			};
		}
	};
}

test('a personal rule beats the shipped one and {Left} moves the caret', async () => {
	await assertPass(
		PERSONAL,
		personalWorld(),
		'bundled alone "sur ", personal priority 100 "SRU ", {Left} "(X)"'
	);
});

for (const [name, o, detail] of [
	[
		'a shipped rule not firing',
		{ alone: 'sru ' },
		'with no personal rule sru typed "sru ", "sur " expected'
	],
	[
		'the shipped rule winning',
		{ won: 'sur ' },
		'with the personal rule sru typed "sur ", "SRU " expected'
	],
	['a caret not moved', { caret: '()X' }, 'zqpar then X typed "()X", "(X)" expected'],
	['an error', { errors: ['[ERROR] q'] }, 'the log holds an error: [ERROR] q']
])
	test(`the personal priority check fails on ${name}`, async () => {
		await assertVerdict(PERSONAL, personalWorld(o), 'FAIL', detail);
	});

test('the personal priority check is not judged beside another driver', async () => {
	await assertVerdict(PERSONAL, personalWorld({ skip: 'busy' }), 'NOT EXECUTED', 'busy');
});

const FB = 'cascade-fb-item-50';
const ENDS = { '{SC039}': ' ', '{SC01C}': '\\n', '★': '★' };

/** Six drivers, each typing what its arrows and consumption say. */
function cascadeWorld(o = {}) {
	return {
		skip: o.skip,
		script: (name) => {
			const [, arrows, kept] = name.split('-');
			let end = '';
			return {
				errors: o.errors,
				type: (lines) => {
					end = lines.at(-2)[1];
				},
				run: {
					edit_value: () => {
						const word = arrows === '1' ? 'facebook' : 'Facebook';
						const value = word + (kept === 'c' ? '' : ENDS[end]);
						return `value=${o.typed?.(name, end, value) ?? value}`;
					}
				}
			};
		}
	};
}
const labels = [1, 2, 3].flatMap((arrows) =>
	['kept', 'consumed'].flatMap((kind) =>
		['Space', 'Enter', '★'].map((end) => {
			const word = arrows === 1 ? 'facebook' : 'Facebook';
			const tail = kind === 'kept' ? { Space: ' ', Enter: '\\n', '★': '★' }[end] : '';
			return `${arrows} arrow(s), ${kind}, ${end}="${word}${tail}"`;
		})
	)
);

test('fb expands at one, two and three arrows, consumed and not', async () => {
	await assertPass(FB, cascadeWorld(), labels.join(', '));
});

test('the cascade names the one press that typed something else', async () => {
	await assertVerdict(
		FB,
		cascadeWorld({ typed: (name, end) => (name === 'fb-2-c' && end === '★' ? 'fb★' : undefined) }),
		'FAIL',
		'2 arrow(s), consumed, ★: "fb★", "Facebook" expected'
	);
});

test('the cascade reports each driver error, and waits for a quiet desktop', async () => {
	await assertVerdict(
		FB,
		cascadeWorld({ errors: ['[ERROR] c'] }),
		'FAIL',
		Array(6).fill('the log holds an error: [ERROR] c').join('; ')
	);
	await assertVerdict(FB, cascadeWorld({ skip: 'busy' }), 'NOT EXECUTED', 'busy');
});

test('each cascade driver is stopped before the next one starts', async () => {
	const { lines } = await runCheck(FB, cascadeWorld());
	const marks = lines.filter((line) => / (start|stop)$/.test(line));
	assert.equal(marks.length, 12);
	assert.deepEqual(
		marks.map((line) => line.split(' ')[1]),
		Array(6).fill(['start', 'stop']).flat()
	);
});
