// tools/test/lib/word-cases.cjs

/**
 * ==============================================================================
 * MODULE: The Shared Word Cases As Lines
 * DESCRIPTION:
 * Turns the shared cases of the word engines (context.cases.json) into the
 * lines of ReplayContextCases (« operation TAB arguments », one answer line
 * each), with the answer each one recorded: test-word-context.cjs asks them
 * to the Java, Swift and Lua engines, test-word-engine-host.cjs to the Windows
 * word engine host.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');

const RULES = path.join(
	repoPaths.abs('dictionary.package'),
	'catalog',
	'languages',
	'context.toml'
);
/** What a line writes for the line breaks and the tabs of a text. */
const LINE_BREAK = '\u001e';
const TAB = '\u001f';

/** A key as ReplayContextCases reads it; the characters that part its fields go by their number. */
const keyText = (key) =>
	key
		.map((field) =>
			String(field).replace(
				/[,;]/g,
				(sign) => `U+${sign.codePointAt(0).toString(16).padStart(4, '0')}`
			)
		)
		.join(',');

/** The questions a story may ask between two of its steps. */
const ASKED_IN_STORIES = ['suggest', 'correct', 'mend', 'join', 'alternatives'];

/** The coarse words of each language as ReplayContextCases reads them, « fr=un,deux;en=one ». */
const coarseText = (words) =>
	Object.entries(words)
		.map(([language, list]) => `${language}=${list.join(',')}`)
		.join(';');

/** A whole text as one field of a line. */
const inOneField = (text) => text.replaceAll('\n', LINE_BREAK).replaceAll('\t', TAB);

/** A text with one passage changed; a passage that is not there is an error of the case. */
function changed(text, old, made, from = 0) {
	const at = text.indexOf(old, from);
	assert.ok(at >= 0, `the changed text holds « ${old} »`);
	return text.slice(0, at) + made + text.slice(at + old.length);
}

/** The rules of the keyboard with the changes of a case, each « section, passage, what stands there instead ». */
function rulesText(changes) {
	return changes.reduce(
		(text, [section, old, made]) => {
			const from = text.indexOf(`\n[${section}]\n`);
			assert.ok(from >= 0, `the rules have [${section}]`);
			return changed(text, old, made, from);
		},
		fs.readFileSync(RULES, 'utf8')
	);
}

/**
 * The two files of a language of a few words.
 * @param {object} words What a case says of them (context.cases.json, description).
 * @returns {{dictionary: string, context: string}} The files, with the damage of the case.
 */
function vocabularyTexts(words) {
	const { language, frequent = [], listed = [], accents = [], offered, pairs, damage = [] } = words;
	const section = (name, lines) => [`@${name}`, ...lines];
	const said = offered.flatMap((line) => line.slice(line.indexOf(':') + 1).split(' ')).length;
	const texts = {
		dictionary: [
			'# Words',
			'@format 1',
			`@language ${language}`,
			...section('frequent', frequent),
			...section('lexicon', listed),
			...section('accents', accents),
			'@completions',
			'@end',
			''
		].join('\n'),
		context: [
			'# Context',
			'@format 2',
			`@language ${language}`,
			...section('words', offered),
			...section('pairs', pairs),
			'@triples',
			...section('classes', ['00'.repeat(said + (words.others ?? 0))]),
			...section('grammar', ['00'.repeat(words.scores ?? 4)]),
			'@end',
			''
		].join('\n')
	};
	for (const [file, old, made] of damage) texts[file] = changed(texts[file], old, made);
	return texts;
}

/** A question to an engine. */
const question = (kind, c) =>
	[
		kind,
		c.languages.join(','),
		[...c.languages, ...(c.typed ?? [])].join(','),
		c.keyboard,
		c.strength,
		c.before,
		c.touches?.join(',') ?? '',
		c.count ?? '',
		c.next ?? '',
		c.beyond ?? '',
		(c.strays ?? []).map((stray) => stray.join(',')).join(';')
	].join('\t');

/** The lines of a story's step, by its kind, for those that are no question and say more than one word. */
const STEPS = {
	words: (list) => [{ line: 'words', expected: list.join('|'), about: 'words' }],
	learn: ({ language, before, word, times }) =>
		Array.from({ length: times }, () => ({ line: ['learn', language, before, word].join('\t') })),
	rules: (changes) => [{ line: ['rules', inOneField(rulesText(changes))].join('\t') }],
	vocabulary: (words) => {
		const { dictionary, context } = vocabularyTexts(words);
		return [
			{
				line: ['vocabulary', words.language, ...[dictionary, context].map(inOneField)].join('\t'),
				expected: words.answer ?? '',
				about: `the words of ${words.language}`
			}
		];
	},
	accepts: ({ language, answer }) => [
		{ line: ['accepts', language].join('\t'), expected: answer, about: `the rules of ${language}` }
	],
	each: ({ language, words, answer }) => [
		{
			line: ['each', language, words.join(',')].join('\t'),
			expected: answer?.join('|'),
			about: 'each word'
		}
	],
	saved: (list) => [
		{ line: 'saved', expected: list.join('|').replaceAll('\t', TAB), about: 'saved' }
	],
	coarse: (words) => [{ line: ['coarse', coarseText(words)].join('\t') }]
};

/** The lines of one step of a story. */
function storyLines(name, step) {
	const [kind] = Object.keys(step);
	const value = step[kind];
	if (ASKED_IN_STORIES.includes(kind)) {
		return [
			{
				line: question(kind, value),
				expected: value.answer?.join('|'),
				where: `${name}: ${kind} « ${value.before} »`
			}
		];
	}
	const made = STEPS[kind]?.(value) ?? [{ line: [kind, value].join('\t') }];
	return made.map(({ about, ...line }) => ({ ...line, where: about ? `${name}: ${about}` : name }));
}

/**
 * The lines that give ReplayContextCases the recorded keyboards, one of which every question names.
 * @param {Record<string, [string, number, number, number, number][]>} keyboards The keyboards of context.cases.json.
 * @returns {{line: string, where: string}[]} The lines.
 */
function keyboardLines(keyboards) {
	return Object.entries(keyboards).map(([name, keys]) => ({
		line: ['keyboard', name, keys.map(keyText).join(';')].join('\t'),
		where: `keyboard ${name}`
	}));
}

/**
 * The shared cases as the lines of ReplayContextCases, each with where its answer goes.
 * @param {object} vectors The content of context.cases.json.
 * @returns {{line: string, expected?: string, where: string}[]} The lines.
 */
function replayLines(vectors) {
	const lines = keyboardLines(vectors.keyboards);
	for (const c of vectors.context) {
		lines.push({
			line: ['context', c.language, c.before].join('\t'),
			expected: c.answer?.join('|'),
			where: `context « ${c.before} »`
		});
	}
	for (const c of vectors.each) {
		lines.push({
			line: ['each', c.language, c.words.join(',')].join('\t'),
			expected: c.answer?.join('|'),
			where: `each word of ${c.language}`
		});
	}
	for (const [table, kind] of [
		['suggest', 'suggest'],
		['correct', 'correct'],
		['mend', 'mend'],
		['join', 'join'],
		['next_letters', 'next-letters'],
		['alternatives', 'alternatives'],
		['language_of', 'language-of']
	]) {
		for (const c of vectors[table]) {
			lines.push({
				line: question(kind, c),
				expected: c.answer?.join('|'),
				where: `${kind} « ${c.before} »`
			});
		}
	}
	for (const story of [...vectors.learning, ...vectors.limits]) {
		lines.push({ line: 'forget-all', where: story.name });
		for (const step of story.steps) lines.push(...storyLines(story.name, step));
	}
	return lines;
}

module.exports = { coarseText, keyboardLines, replayLines };
