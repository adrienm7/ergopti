// tools/test/lib/inflected-words-rules.cjs

/**
 * ==============================================================================
 * MODULE: Words Of A Language From Free Lists
 * DESCRIPTION:
 * Holds inflected-words.cjs to its rules on small lists: which words are known,
 * how frequent each is, which spelling of a word stays, which endings are added.
 * Run by test-dictionaries.cjs.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { inflectedWords } = require('../../lib/inflected-words.cjs');

const normalize = (word) => (/^\p{L}+$/u.test(word) ? word.toLowerCase() : null);
const FORMS = [
	'Haus\tHaus\tN;NOM;SG',
	'Haus\tHäuser\tN;NOM;PL',
	'groß\tgroß\tADJ',
	'groß\tgross\tADJ',
	'Masse\tMasse\tN',
	'Maß\tMaße\tN',
	'loben\tlobest\tV;SBJV;SG;2',
	'gehen\tgehest\tV;SBJV;SG;2',
	'laden\tgeladen\tV.PTCP;PST',
	'malen\tgemalt\tV.PTCP;PST',
	'Fisch\tFisch\tN;NOM;SG',
	'an sein\tan sein\tV'
].join('\n');
const SENTENCES = [
	'Heute ist das Haus groß.',
	'Heute gehest du.',
	'Heute sind Gäste geladen, Haus an Haus.',
	'Ein russischer Fisch.',
	'Ein Tippfeler.'
].join('\n');
const SUBTITLES = 'haus 60\ngroß 30\ngross 2\nmasse 4\nmaße 3\nhaus 1\n';
const RULES = {
	min_sentences: 2,
	only_used: ['V;SBJV'],
	adjectives: { add: ['e', 'er'], suffixes: ['isch'], kinds: ['V.PTCP'] },
	one_spelling: { pairs: [['ß', 'ss']], ratio: 3 }
};

/** Checks the choice between two spellings where the usual one is not the first. */
function checkSpellings() {
	const german = inflectedWords(
		{ sentences: '', subtitles: 'muss 90\nmuß 1\nmesse 5\n', words: 'muss\nmuß\nmesse' },
		{ min_sentences: 1, one_spelling: RULES.one_spelling },
		normalize
	);
	assert.deepEqual([...german.keys()], ['muss', 'messe'], 'the spelling people write stays');

	const adjectives = inflectedWords(
		{ sentences: 'Das ist russischer Tee.', subtitles: 'tee 1\n', words: 'russischer\nTee' },
		{ min_sentences: 9, adjectives: RULES.adjectives },
		normalize
	);
	assert.deepEqual(
		[...adjectives.keys()],
		['russischer', 'tee', 'russische'],
		'one ending a text has gives the others'
	);

	const accents = { unlisted: 2, listed: 3, common: 100 };
	const spanish = inflectedWords(
		{
			forms: [
				'comentar\tcomento\tV;IND;PRS;1;SG',
				'comentar\tcomento\tN',
				'comentar\tcomentó\tV;IND;PST;3;SG'
			].join('\n'),
			sentences: 'Él comentó.\nElla comentó.\nComentó más.\nSé.\nSè. Sè.\nCampaña, campaña.',
			subtitles: 'comento 5\ncomentó 5\nse 50\nsé 9\nsè 1\ncampana 2\ncampaña 9\n',
			words: 'se\nsé\nsè\ncampana\ncampaña'
		},
		{ min_sentences: 9, bare_ratio: accents },
		normalize
	);
	assert.ok(spanish.has('comento'), 'what a person says of themselves stays');
	assert.ok(!spanish.has('se'), 'the accented spelling the sentences use most judges');
	assert.ok(spanish.has('campana'), '« ñ » is a letter of its own');
}

const texts = { forms: FORMS, sentences: SENTENCES, subtitles: SUBTITLES };
/** Checks every rule. */
function checkInflectedWords() {
	const words = inflectedWords(texts, RULES, normalize);
	const has = (word) => words.has(word);

	assert.ok(has('häuser'), 'a listed form is known though no text has it');
	assert.ok(has('heute'), 'a word of several sentences is known');
	assert.ok(!has('tippfeler'), 'a word of one sentence is not');
	assert.ok(!has('an sein'), 'two words are no word');

	assert.ok(!has('lobest'), 'a verb form nobody writes is left out');
	assert.ok(has('gehest'), 'unless a text has it');

	assert.ok(has('groß') && !has('gross'), 'the usual spelling stays alone');
	assert.ok(has('masse') && has('maße'), 'two words both used stay');

	assert.ok(has('geladene') && has('geladener'), 'a participle a text has takes the endings');
	assert.ok(!has('gemalte'), 'one no text has does not');
	assert.ok(!has('fischer'), 'nor does a noun that ends like an adjective');

	const total = 100;
	assert.equal(words.get('haus'), (61 / total) * 1e6, 'the subtitles rank a word they have');
	assert.equal(
		words.get('heute'),
		(2 / total) * 1e6,
		'one they lack is no more frequent than their last'
	);
	assert.equal(words.get('häuser'), 0, 'a word no text has is ranked last');

	const italian = inflectedWords(
		{
			forms: 'cosare\tcosi\tV;SBJV\nfilmare\tfilmo\tV;IND\nzappare\tzappo\tV;IND',
			words: 'nave\n',
			words_used: 'barca\nzattera\n',
			sentences: `${'Così va.\n'.repeat(1)}Così, così!\nLa barca filma.\nFilmare è così.\nTanto è così, puo.\nPiu così.`,
			subtitles: 'così 50\ncosi 40\nfilmò 1\nperò 5\npero 3\nciao 4\n'
		},
		{
			min_sentences: 1,
			used_lemmas: true,
			spoken_alone: true,
			bare_ratio: { unlisted: 2, listed: 3, common: 100 }
		},
		normalize
	);
	assert.ok(!italian.has('cosi'), 'an obscure form of a common accented word is forgotten');
	assert.ok(italian.has('filmo'), 'a verb form stays beside a rare accented word');
	assert.ok(!italian.has('zappo'), 'the forms of a verb no text uses are left out');
	assert.ok(italian.has('nave'), 'a word of a list is known');
	assert.ok(italian.has('barca') && !italian.has('zattera'), 'or only when a text has it');
	assert.ok(italian.has('ciao'), 'a word of the subtitles alone is known');

	checkSpellings();
	const plain = inflectedWords(texts, { min_sentences: 1 }, normalize);
	assert.ok(
		plain.has('gross') && plain.has('lobest') && plain.has('tippfeler'),
		'no rule, no choice'
	);
}

module.exports = { checkInflectedWords };
