/**
 * ==============================================================================
 * MODULE: Android Emoji Names
 * DESCRIPTION:
 * Packs the names and the keywords of the emojis (words.txt) as the index
 * EmojiNames.java searches: each word once, then where it stands.
 *
 * FEATURES & RATIONALE:
 * 1. The same words come back from emoji to emoji: written once each, in order,
 *    they take a fifth less of the APK than line by line, and the phone looks a
 *    word up instead of reading the names of every emoji.
 * 2. A place is an emoji and one of its eight slots: one for each language of
 *    the names, the last for the keywords.
 * 3. Numbers of one kind stay together, the first place of a word is cut in two
 *    bytes, and the parts stand in the order that compresses best (4 KB less than
 *    the worst one).
 *
 * LAYOUT: five integers (emojis, words, letters, bytes of the counts, places),
 * then for each word the high byte of its first place, the letters it shares with
 * the one before, those it adds, how many places it has, the way to each of the
 * others, the low byte of the first, and the letters added.
 * ==============================================================================
 */

import fs from 'node:fs';
import repoPaths from '#paths';

const tuning = JSON.parse(
	fs.readFileSync(
		repoPaths.abs('packages', 'features/touch-keyboard/catalog/common/tuning.json'),
		'utf8'
	)
);

/** The slots of an emoji: as many names as languages, then the keywords. */
const { slots: SLOTS, bits: GROUP } = tuning.emojiNames;
const KEYWORDS = SLOTS - 1;
const PLACES_MOST = 2 ** 16 - 1;
const LETTERS_MOST = 2 ** 8 - 1;

/** A number in as few bytes as it takes, seven bits each, the lowest first. */
function small(number) {
	const bytes = [];
	let left = number;
	for (; left >> GROUP > 0; left >>= GROUP) bytes.push((left & ((1 << GROUP) - 1)) | (1 << GROUP));
	return [...bytes, left];
}

/** Every word, with its places in order; one said twice in a name keeps both, since they count in its length. */
function placed(text) {
	const places = new Map();
	const put = (word, place) => {
		if (!places.has(word)) places.set(word, []);
		places.get(word).push(place);
	};
	const lines = text.replace(/\n$/, '').split('\n');
	lines.forEach((line, emoji) => {
		const [names, keywords] = line.split('|');
		const all = names.split(';');
		if (keywords === undefined || all.length > KEYWORDS)
			throw new Error(`emoji names, line ${emoji + 1}: ${line}`);
		all.forEach((name, slot) => {
			for (const word of name.split(' ').filter(Boolean)) put(word, emoji * SLOTS + slot);
		});
		for (const word of new Set(keywords.split(' ').filter(Boolean)))
			put(word, emoji * SLOTS + KEYWORDS);
	});
	if (lines.length * SLOTS > PLACES_MOST) throw new Error(`${lines.length} emojis are too many`);
	return { emojis: lines.length, places };
}

/**
 * Packs the names and keywords of the emojis.
 * @param {string} text One line for each emoji: its names between semicolons, a bar, its keywords.
 * @returns {Buffer} The file EmojiNames.java reads.
 */
export function packNames(text) {
	const { emojis, places } = placed(text);
	const words = [...places].map(([word, at]) => ({ letters: Buffer.from(word, 'utf8'), at }));
	words.sort((a, b) => Buffer.compare(a.letters, b.letters));
	const shared = [];
	const added = [];
	const letters = [];
	let before = Buffer.alloc(0);
	for (const { letters: own } of words) {
		if (own.length > LETTERS_MOST) throw new Error(`emoji word too long: ${own}`);
		let same = 0;
		while (same < before.length && before[same] === own[same]) same++;
		shared.push(same);
		added.push(own.length - same);
		letters.push(own.subarray(same));
		before = own;
	}
	const tails = Buffer.concat(letters);
	const counts = words.flatMap(({ at }) => small(at.length));
	const total = words.reduce((sum, { at }) => sum + at.length, 0);
	const head = Buffer.alloc(5 * 4);
	[emojis, words.length, tails.length, counts.length, total].forEach((n, i) =>
		head.writeInt32BE(n, 4 * i)
	);
	return Buffer.concat([
		head,
		Buffer.from([
			...words.map(({ at }) => at[0] >> 8),
			...shared,
			...added,
			...counts,
			...words.flatMap(({ at }) => at.slice(1).flatMap((place, i) => small(place - at[i]))),
			...words.map(({ at }) => at[0] & 0xff)
		]),
		tails
	]);
}
