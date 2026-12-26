// tools/test/test-lib-hotstring-word-lists.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Word Lists Test
 * DESCRIPTION:
 * Reads planted word lists of both formats, with and without the forms typed around
 * a word, and masks some of their words.
 *
 * ROOT CAUSE ENCODED:
 * The conflict tags come from these lists. A word lost in the folding, or a
 * frequency counted on the wrong total, untags a trigger that ruins a word.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const lists = require('../lib/hotstrings/hotstring-word-lists.cjs');

for (const [text, folded] of [
	['Don\u2019T', "don't"],
	['\u02bcA', "'a"],
	['E\u0301TE\u0301', 'été'],
	['PLAIN ~!', 'plain ~!'],
	['', ''],
	['ÀÉ', 'àé'],
	['A\tÉ', 'a\té']
])
	assert.equal(lists.fold(text), folded, text);

const own = ({ words, sorted, reversed, joined }) => ({
	words: [...words].sort(),
	sorted,
	reversed,
	joined
});
assert.deepEqual(own(lists.lookups(new Set(['ba', 'ab', 'é😀']))), {
	words: ['ab', 'ba', 'é😀'],
	sorted: ['ab', 'ba', 'é😀'],
	reversed: ['ab', 'ba', '😀é'].sort(),
	joined: 'ab\nba\né😀'
});
assert.deepEqual(
	lists.lookups(new Set(['cat']), { words: ["can't", 'cat'], endings: ["'s", "'"] }).sorted,
	["can't", 'cat', "cat'", "cat's"],
	'an ending goes on a word of the dictionary only'
);

const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-words-'));
try {
	const plant = (name, text) => {
		const file = path.join(folder, name);
		fs.writeFileSync(file, text);
		return {
			path: path.relative(REPO_ROOT, file).split(path.sep).join('/'),
			sha256: crypto.createHash('sha256').update(text).digest('hex')
		};
	};
	const words = { ...plant('words.txt', 'Cat%\n\n  dog+!\r\na!b\n%\nÉté\n'), format: 'words' };
	const plain = lists.readWordList(words);
	assert.deepEqual(plain.sorted, ['a!b', 'cat', 'dog', 'été']);
	assert.deepEqual(Object.keys(plain).sort(), ['joined', 'reversed', 'sorted', 'words']);

	const text = 'The 60\n of 30 \nalone\nthree part 5\ncat 10\n';
	const counted = { ...plant('counted.txt', text), format: 'counted' };
	const table = lists.readWordList(counted);
	assert.deepEqual(table.sorted, ['alone', 'cat', 'of', 'the', 'three']);
	assert.deepEqual(
		[...table.frequency],
		[
			['the', 600000],
			['of', 300000],
			['cat', 100000]
		],
		'a frequency is per million of the counted lines'
	);

	const forms = { words: ["can't"], endings: ["'s"], common: { ...counted, top: 2 } };
	const rich = lists.readWordList({ ...words, forms });
	assert.deepEqual(rich.sorted, [
		'a!b',
		"a!b's",
		"can't",
		'cat',
		"cat's",
		'dog',
		"dog's",
		'été',
		"été's"
	]);
	assert.deepEqual([...rich.dictionary].sort(), ['a!b', 'cat', 'dog', 'été']);
	assert.equal(rich.forms, forms);
	assert.deepEqual([...rich.common.keys()], ['the', 'of'], 'the most frequent ones, up to the top');
	assert.equal(rich.frequency, undefined);
	const first = lists.readWordList({
		...words,
		forms: { ...forms, common: { ...counted, top: 1 } }
	});
	assert.deepEqual([...first.common.keys()], ['the']);
	const wide = lists.readWordList({
		...words,
		forms: { ...forms, common: { ...counted, top: 9 } }
	});
	assert.deepEqual(
		[...wide.common.keys()],
		['the', 'of'],
		'a word of the list is not a name it lacks'
	);

	assert.throws(
		() => lists.readWordList({ ...words, sha256: '0'.repeat(64) }),
		(error) => error.message.includes(words.path) && error.message.includes(words.sha256)
	);
	assert.throws(() => lists.readWordList({ ...words, format: 'csv' }), /unknown format csv/);
	assert.throws(
		() =>
			lists.readWordList({ ...words, forms: { ...forms, common: { ...counted, sha256: 'x' } } }),
		/differs from sources\.json/
	);

	const list = { ...lists.lookups(new Set(['iraqi', 'qatar', 'aqi', 'cat'])), dictionary: 'kept' };
	const masked = (...masks) => lists.withoutMasked(list, masks);
	assert.deepEqual(masked({ trigger: 'iraq', word: true }).sorted, ['aqi', 'cat', 'qatar']);
	assert.deepEqual(masked({ trigger: 'raq', word: true }).sorted, ['aqi', 'cat', 'iraqi', 'qatar']);
	const inside = masked({ trigger: 'qi', word: false }, { trigger: 'ca', word: true });
	assert.deepEqual(own(inside), {
		words: ['qatar'],
		sorted: ['qatar'],
		reversed: ['rataq'],
		joined: 'qatar'
	});
	assert.equal(inside.dictionary, 'kept');

	const real = fs.readFileSync;
	fs.readFileSync = (file, ...rest) =>
		file === lists.SOURCES
			? JSON.stringify({
					lists: [
						{ ...counted, language: 'aa' },
						{ ...words, language: 'bb' }
					]
				})
			: real(file, ...rest);
	try {
		assert.deepEqual(lists.wordList('bb').sorted, plain.sorted);
		assert.throws(() => lists.wordList('cc'), /no word list for cc/);
	} finally {
		fs.readFileSync = real;
	}
	const { lists: declared } = JSON.parse(fs.readFileSync(lists.SOURCES, 'utf8'));
	assert.ok(declared.length > 0, 'the real sources are where the module reads them');
} finally {
	fs.rmSync(folder, { recursive: true, force: true });
}
console.log('[OK] hotstring word lists: both formats, their forms and their masks.');
