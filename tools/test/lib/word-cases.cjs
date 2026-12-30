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
		['language_of', 'language-of'],
		['alternatives', 'alternatives']
	]) {
		for (const c of vectors[table]) {
			lines.push({
				line: question(kind, c),
				expected: c.answer?.join('|'),
				where: `${kind} « ${c.before} »`
			});
		}
	}
	for (const story of vectors.learning) {
		lines.push({ line: 'forget-all', where: story.name });
		for (const step of story.steps) {
			const [kind] = Object.keys(step);
			const value = step[kind];
			if (ASKED_IN_STORIES.includes(kind)) {
				lines.push({
					line: question(kind, value),
					expected: value.answer?.join('|'),
					where: `${story.name}: ${kind} « ${value.before} »`
				});
			} else if (kind === 'words') {
				lines.push({ line: 'words', expected: value.join('|'), where: `${story.name}: words` });
			} else if (kind === 'learn') {
				for (let i = 0; i < value.times; i++) {
					lines.push({
						line: ['learn', value.language, value.before, value.word].join('\t'),
						where: story.name
					});
				}
			} else if (kind === 'coarse') {
				lines.push({ line: ['coarse', coarseText(value)].join('\t'), where: story.name });
			} else lines.push({ line: [kind, value].join('\t'), where: story.name });
		}
	}
	return lines;
}

module.exports = { coarseText, keyboardLines, replayLines };
