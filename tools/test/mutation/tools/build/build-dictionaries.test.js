// tools/test/mutation/tools/build/build-dictionaries.test.js

/**
 * ==============================================================================
 * MODULE: Dictionary Builder Mutation Suite
 * DESCRIPTION:
 * Pins {tools.build}/build-dictionaries.cjs on synthetic inputs held in memory:
 * the charset and the French and English word readers.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import {
	CHARSET,
	AV,
	builder,
	charsetOf,
	render,
	section,
	iso,
	neighbourLines,
	EN_TXT,
	EN_TYPED,
	tree,
	english
} from './lib/dictionaries.js';

test('only the five helpers are exported', () => {
	assert.deepEqual(Object.keys(builder().exports), [
		'fold',
		'normalizeWord',
		'readCharset',
		'withLigature',
		'zipf10'
	]);
});

test('« oe » becomes « œ » where French writes it, and only there', () => {
	const { withLigature } = builder().exports;
	const written = {
		coeur: 'cœur',
		manoeuvre: 'manœuvre',
		oeil: 'œil',
		oedème: 'œdème',
		foetus: 'fœtus',
		coeliaque: 'cœliaque',
		stoechiométrie: 'stœchiométrie',
		myxoedème: 'myxœdème'
	};
	for (const [listed, word] of Object.entries(written)) assert.equal(withLigature(listed), word);
	const kept = ['moelle', 'coexister', 'poe', 'foehn', 'groenlandais', 'coercition', 'phoenix'];
	for (const word of kept) assert.equal(withLigature(word), word);
	// A root counts at the start of a word only.
	for (const word of ['xfoet', 'xcoel', 'xstoec', 'xmyxoe']) assert.equal(withLigature(word), word);
});

test('the charset reads its letters in file order, skipping comments and blanks', () => {
	const letters = charsetOf(builder());
	assert.deepEqual([...letters.keys()], ['b', 'a', 'é', 'e', 'c', 'd', 'à', 'z']);
	assert.deepEqual(letters.get('é'), { upper: 'É', base: 'e' });
});

test('a charset line missing any of its three fields is refused', () => {
	for (const line of [' A a', 'a  a', 'a A']) {
		const tool = builder({ [CHARSET]: `${line}\n` });
		assert.throws(() => tool.exports.readCharset(), {
			message: `charset.txt: malformed line « ${line} »`
		});
	}
});

test('normalizeWord composes, lowers and refuses unknown characters', () => {
	const tool = builder();
	const charset = charsetOf(tool);
	assert.equal(tool.exports.normalizeWord('E\u0301Ba', charset), 'éba');
	assert.equal(tool.exports.normalizeWord('ab’c', charset), null);
	assert.equal(tool.exports.normalizeWord('', charset), '');
	assert.equal(tool.exports.fold('éàbz', charset), 'eabz');
});

test('zipf10 is ten times the zipf value, at least 1 for a counted word', () => {
	const { zipf10 } = builder().exports;
	assert.equal(zipf10(0), 0);
	assert.equal(zipf10(-1), 0);
	assert.equal(zipf10(Number.NaN), 0);
	assert.equal(zipf10(1e-9), 1);
	assert.equal(zipf10(1), 30);
	assert.equal(zipf10(2), 33);
	assert.equal(zipf10(1000), 60);
});

test('French words keep the highest frequency of each known form', () => {
	for (const eol of ['\n', '\r\n']) {
		const tsv = [
			'x\t1_Mot\t11_FreqOrtho',
			'0\tAb\t1',
			'0\tab\t1000',
			'0\tcd\t1000',
			'0\tcd\t1',
			'0\tq\t5',
			'',
			''
		].join(eol);
		const tool = builder({ '/lex': tsv });
		const words = tool.internals.frenchWords('/lex', charsetOf(tool));
		assert.deepEqual(
			[...words],
			[
				['ab', 60],
				['cd', 60]
			]
		);
	}
});

test('the Lexique columns may come first', () => {
	for (const [header, row] of [
		['1_Mot\t11_FreqOrtho', 'ab\t1'],
		['11_FreqOrtho\t1_Mot', '1\tab']
	]) {
		const tool = builder({ '/lex': `${header}\n${row}\n` });
		assert.deepEqual([...tool.internals.frenchWords('/lex', charsetOf(tool))], [['ab', 30]]);
	}
});

test('a marker inside an English word does not rescue it', () => {
	const tool = builder({ '/words': 'c%d\n', '/counts': 'cd 1\n' });
	assert.deepEqual([...tool.internals.englishWords('/words', '/counts', charsetOf(tool))], []);
});

test('words of equal frequency are ordered by code point', () => {
	const text = render([
		['cab', 40],
		['bab', 40],
		['dab', 40]
	]);
	assert.deepEqual(section(text, 'frequent'), ['40\tbab cab dab']);
});

test('neighbours follow the charset order, whatever the key order', () => {
	const lines = neighbourLines({
		K1: ['c', iso(2, 0)],
		K2: ['a', iso(2, 1)],
		K3: ['b', iso(2, 2)],
		K4: ['d', iso(3, 1)]
	});
	assert.deepEqual(lines, ['b a', 'a bcd', 'c a', 'd a']);
});

test('a word matching any forbidden pattern is dropped', () => {
	const av = JSON.stringify({ bundle: { forbidden: { a: '^ca', b: '^ba' } } });
	const tool = builder(tree([english()], { [AV]: av }));
	tool.internals.main([]);
	assert.deepEqual(section(tool.fs.store.get(EN_TXT), 'lexicon'), ['ab\tab']);
});

test('words typed on purpose are known without a frequency', () => {
	const tool = builder(tree([english()], { [EN_TYPED]: '# why\n\ncaca\nab\n' }));
	tool.internals.main([]);
	const text = tool.fs.store.get(EN_TXT);
	assert.ok(section(text, 'lexicon').some((line) => line.endsWith('caca')));
	assert.equal(section(text, 'frequent').join(' ').includes('caca'), false);
	assert.ok(section(text, 'frequent').join(' ').includes('ab'));
});

test('a word typed on purpose that is no word in lower case is refused', () => {
	for (const word of ['Ab', 'a1']) {
		const tool = builder(tree([english()], { [EN_TYPED]: `${word}\n` }));
		assert.throws(() => tool.internals.main([]), {
			message: `${EN_TYPED}: « ${word} » is not a word in lower case`
		});
	}
});

test('a Lexique table without either column is refused', () => {
	for (const header of ['1_Mot\tother', 'other\t11_FreqOrtho']) {
		const tool = builder({ '/lex': `${header}\n` });
		assert.throws(() => tool.internals.frenchWords('/lex', charsetOf(tool)), {
			message: 'Lexique: 1_Mot or 11_FreqOrtho column missing'
		});
	}
});

test('English words strip list markers and rank by merged subtitle counts', () => {
	const tool = builder({
		'/words': ['ab!+', 'cd%', 'za', 'a%b', 'de', 'bq', ''].join('\n'),
		// Lines lacking a word or a count add nothing to the total.
		'/counts': ['Ab 1', 'ab 1', 'cd 999998', 'de 0', ' 500000', 'zz', ''].join('\n')
	});
	const words = tool.internals.englishWords('/words', '/counts', charsetOf(tool));
	assert.deepEqual(
		[...words],
		[
			['ab', 33],
			['cd', 90],
			['za', 0],
			['de', 0]
		]
	);
});

test('an English word listed twice keeps one entry', () => {
	const tool = builder({ '/words': 'ab\nAb!\n', '/counts': 'ab 1\n' });
	const words = tool.internals.englishWords('/words', '/counts', charsetOf(tool));
	assert.deepEqual([...words], [['ab', 90]]);
});
