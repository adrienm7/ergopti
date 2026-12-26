// tools/lib/inflected-words.cjs

/**
 * ==============================================================================
 * MODULE: Words Of A Language From Free Lists
 * DESCRIPTION:
 * The words of a language that has no lexicon with frequencies under a free
 * licence: a list of words or the inflected forms of UniMorph (taken from
 * Wiktionary), and the words several sentences of Tatoeba use, which brings those
 * that do not inflect. Film subtitles rank them. Used by build-dictionaries.cjs.
 *
 * FEATURES & RATIONALE:
 * 1. A word of Tatoeba needs several sentences: a mistake seldom comes back.
 * 2. One spelling: where a language wrote or writes a word in two ways (« daß »
 *    and « dass », « gross » and « groß »), the listed pairs keep the usual one, so
 *    the other is corrected. Two words that are both used (« Masse », « Maße »)
 *    stay.
 * 3. A form list is uneven: it has verb forms nobody writes, left out unless a
 *    text has them, and lacks endings of adjectives (« ukrainischer »), added where
 *    the language makes them all the same way. The forms of a verb no text uses at
 *    all can be left out too.
 * 4. The subtitles have words no other source has, and words without their
 *    accents (« perche »): they bring a word only when it is not another one bare.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');

const repoPaths = require('./repo-paths.cjs');

const sha256 = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');

const PER_MILLION = 1e6;
/** How UniMorph says the first person singular of the present. */
const FIRST_PERSON = ['IND', 'PRS', '1', 'SG'];
const WORD = /\p{L}+/gu;

/**
 * Adds to the number a map holds for a word.
 * @param {Map<string, number>} counts The numbers.
 * @param {string} word The word.
 * @param {number} by How many.
 */
const count = (counts, word, by) => counts.set(word, (counts.get(word) ?? 0) + by);

/**
 * The words of FrequencyWords, « word count » per line, with their share.
 * @param {string} text The list.
 * @returns {Map<string, number>} The occurrences per million.
 */
function subtitleShares(text) {
	const counts = new Map();
	for (const line of text.split('\n')) {
		const [word, times] = line.split(' ');
		if (times) count(counts, word.toLowerCase(), Number(times));
	}
	const total = [...counts.values()].reduce((sum, times) => sum + times, 0);
	return new Map([...counts].map(([word, times]) => [word, (times / total) * PER_MILLION]));
}

/**
 * How many sentences use each word, and its share of the words written.
 * @param {string} text One sentence per line.
 * @returns {{sentences: Map<string, number>, shares: Map<string, number>}} The two.
 */
function sentenceCounts(text) {
	const sentences = new Map();
	const words = new Map();
	let total = 0;
	for (const line of new Set(text.split('\n'))) {
		const found = (line.normalize('NFC').match(WORD) ?? []).map((word) => word.toLowerCase());
		total += found.length;
		for (const word of found) count(words, word, 1);
		for (const word of new Set(found)) count(sentences, word, 1);
	}
	for (const [word, times] of words) words.set(word, (times / total) * PER_MILLION);
	return { sentences, shares: words };
}

/**
 * Removes the less usual spelling of a word written in two ways.
 * @param {Map<string, number>} words Each word with its occurrences per million.
 * @param {{pairs: string[][], ratio: number}} rule The letters that alternate, the usual ones
 *   first where nothing tells, and how many times as frequent the usual spelling is.
 */
function keepUsualSpelling(words, { pairs, ratio }) {
	for (const [usual, other] of pairs) {
		for (const [word, share] of [...words]) {
			if (!word.includes(other)) continue;
			const twin = word.replaceAll(other, usual);
			if (!words.has(twin)) continue;
			const against = words.get(twin);
			if (against >= share * ratio) words.delete(word);
			else if (share >= against * ratio) words.delete(twin);
		}
	}
}

/**
 * The forms of a UniMorph list with what each can be.
 * @param {string} text « lemma TAB form TAB kind » per line.
 * @param {(word: string) => string|null} normalise The word in lower case, or null.
 * @returns {{kinds: Map<string, string[]>, lemmas: Map<string, Set<string>>}} The kinds of each form, and the words it is a form of.
 */
function readForms(text, normalise) {
	const kinds = new Map();
	const lemmas = new Map();
	for (const line of text.split('\n')) {
		const [lemma, form, kind] = line.split('\t');
		const word = kind && normalise(form);
		if (!word) continue;
		if (!kinds.has(word)) {
			kinds.set(word, []);
			lemmas.set(word, new Set());
		}
		kinds.get(word).push(kind);
		lemmas.get(word).add(lemma.toLowerCase());
	}
	return { kinds, lemmas };
}

/**
 * The listed forms worth knowing: those a text has, and the others unless the rules leave them out.
 * @param {string} text The UniMorph list.
 * @param {(word: string) => boolean} isUsed Whether a text has a word.
 * @param {{only_used?: string[], used_lemmas?: boolean}} rules What a kind says when its forms need a text; whether one form or the lemma must be in one.
 * @param {(word: string) => string|null} normalise The word in lower case, or null.
 * @returns {{words: string[], kinds: Map<string, string[]>}} The words, and what each form can be.
 */
function chooseForms(text, isUsed, rules, normalise) {
	const { kinds, lemmas } = readForms(text, normalise);
	const seldom = rules.only_used ?? [];
	const isSeldom = (kind) => seldom.some((part) => kind.includes(part));
	const words = [...kinds.keys()].filter((word) => {
		if (isUsed(word)) return true;
		if (rules.used_lemmas && ![...lemmas.get(word)].some(isUsed)) return false;
		return !kinds.get(word).every(isSeldom);
	});
	return { words, kinds };
}

/** A word without its accents. */
const bare = (word) => word.normalize('NFD').replace(/\p{M}/gu, '');

/**
 * Ranks a word that another one is with an accent (« cosi », « così ») by the
 * sentences, since subtitles lose accents, and forgets it when the sentences
 * hardly have it: it is that other word, mistyped. A word of a list, for instance
 * an obscure verb form (« cosi »), must be much rarer than a common word to be
 * forgotten: « filmo » stays beside « filmò ». What a person says of themselves now
 * (« comento », « comentó ») always stays: messages say it more than these texts.
 * @param {Map<string, number>} words Each word with its occurrences per million.
 * @param {Map<string, number>} shares What the sentences say.
 * @param {{isListed: (word: string) => boolean, isMine: (word: string) => boolean}} of Whether
 *   a list has a word; whether it is a verb in the first person of the present.
 * @param {{unlisted: number, listed: number, common: number}} ratio How many times as frequent the
 *   accented word is, then; how many times per million a common word comes.
 */
function trustAccents(words, shares, { isListed, isMine }, ratio) {
	const accented = new Map();
	for (const word of words.keys()) {
		if (bare(word) === word) continue;
		const share = shares.get(word) ?? 0;
		const known = accented.get(bare(word));
		if (!known || known.share < share) accented.set(bare(word), { share, word });
	}
	for (const [word, { share: most, word: other }] of accented) {
		if (!words.has(word)) continue;
		const share = shares.get(word) ?? 0;
		// « ñ » is a letter of its own: « campana » is no « campaña » mistyped.
		const isSure = most >= ratio.common && !other.includes('ñ');
		const isMistyped = isListed(word)
			? isSure && most >= share * ratio.listed
			: most >= share * ratio.unlisted;
		if (isMistyped && !isMine(word)) words.delete(word);
		else words.set(word, Math.min(share, words.get(word)));
	}
}

/**
 * The words of the subtitles that are not a known word without its accents.
 * @param {Iterable<string>} spoken The words of the subtitles.
 * @param {Map<string, number>} words The words known.
 * @param {(word: string) => string|null} normalise The word in lower case, or null.
 * @returns {string[]} Those to add.
 */
function spokenAlone(spoken, words, normalise) {
	const known = new Set([...words.keys()].map(bare));
	return [...spoken].filter((word) => normalise(word) && !known.has(bare(word)));
}

/**
 * The missing endings of the adjectives of a language that makes them all alike.
 * @param {Iterable<string>} words The words known.
 * @param {Map<string, string[]>} kinds What each listed form can be.
 * @param {(word: string) => boolean} isUsed Whether a text has a word.
 * @param {{add: string[], suffixes: string[], kinds: string[]}} rule The endings; how an
 *   adjective ends; the kinds that take the endings too when a text has them.
 * @returns {string[]} The words to add.
 */
function adjectiveForms(words, kinds, isUsed, rule) {
	const is = (word, kind) => (kinds.get(word) ?? []).some((one) => one.startsWith(kind));
	const stems = new Set();
	for (const word of words) {
		if (isUsed(word) && rule.kinds.some((kind) => is(word, kind))) stems.add(word);
		for (const ending of ['', ...rule.add]) {
			const stem = word.slice(0, word.length - ending.length);
			const alike = rule.suffixes.some((suffix) => stem.endsWith(suffix) && stem !== suffix);
			if (alike && word.endsWith(ending) && isUsed(word) && !is(stem, 'N') && !is(word, 'N'))
				stems.add(stem);
		}
	}
	return [...stems].flatMap((stem) => rule.add.map((ending) => stem + ending));
}

/**
 * The words of a language.
 * @param {{forms?: string, words?: string, words_used?: string, sentences: string, subtitles: string}} texts
 *   The sources: UniMorph, a list of words, a list of which only those of a text are taken, then the two texts.
 * @param {{min_sentences: number, one_spelling?: object, only_used?: string[], used_lemmas?: boolean, spoken_alone?: boolean, bare_ratio?: object, adjectives?: object}} rules The record's rules.
 * @param {(word: string) => string|null} normalise The word in lower case, or null when it holds something else than letters.
 * @returns {Map<string, number>} Each word with its occurrences per million.
 */
function inflectedWords(texts, rules, normalise) {
	const spoken = subtitleShares(texts.subtitles);
	const written = sentenceCounts(texts.sentences);
	// The subtitles stop at their 50,000th word: one they lack is rarer than it.
	const rare = Math.min(...spoken.values());
	const words = new Map();
	const isUsed = (word) => spoken.has(word) || written.sentences.has(word);
	const add = (word) =>
		words.set(word, spoken.get(word) ?? Math.min(rare, written.shares.get(word) ?? 0));
	const forms = chooseForms(texts.forms ?? '', isUsed, rules, normalise);
	const listed = (text) => (text ?? '').split('\n').map((word) => normalise(word));
	forms.words.forEach(add);
	listed(texts.words).filter(Boolean).forEach(add);
	listed(texts.words_used)
		.filter((word) => word && isUsed(word))
		.forEach(add);
	for (const [word, times] of written.sentences)
		if (times >= rules.min_sentences && normalise(word)) add(word);
	if (rules.spoken_alone) spokenAlone(spoken.keys(), words, normalise).forEach(add);
	if (rules.adjectives)
		adjectiveForms([...words.keys()], forms.kinds, isUsed, rules.adjectives).forEach(add);
	if (rules.bare_ratio) {
		const list = new Set(listed(texts.words));
		const isListed = (word) => forms.kinds.has(word) || list.has(word);
		const isMine = (word) =>
			(forms.kinds.get(word) ?? []).some((kind) =>
				FIRST_PERSON.every((part) => kind.split(';').includes(part))
			);
		trustAccents(words, written.shares, { isListed, isMine }, rules.bare_ratio);
	}
	if (rules.one_spelling) keepUsualSpelling(words, rules.one_spelling);
	return words;
}

/**
 * The words of a language built from free lists.
 * @param {object} source The language's sources.json record.
 * @param {string} folder Where the inputs that are not in the repository are.
 * @param {(word: string) => string|null} normalise The word in lower case, or null.
 * @returns {Map<string, number>} Each word with its occurrences per million.
 */
function listedWords(source, folder, normalise) {
	const texts = {};
	for (const { name, path: committed, role, sha256: pin } of source.inputs) {
		const file = committed
			? path.join(repoPaths.REPO_ROOT, repoPaths.expand(committed))
			: path.join(folder, name);
		const bytes = fs.readFileSync(file);
		if (sha256(bytes) !== pin) throw new Error(`${file}: SHA-256 ${sha256(bytes)}, pinned ${pin}`);
		const text = (name.endsWith('.gz') ? zlib.gunzipSync(bytes) : bytes).toString('utf8');
		// Two lists of one role are read as one.
		texts[role] = role in texts ? `${texts[role]}\n${text}` : text;
	}
	return inflectedWords(texts, source.rules, normalise);
}

/**
 * The words people write on purpose in messages though no dictionary has them.
 * @param {string} file The list, for its name in a refusal.
 * @param {string} text Its content.
 * @param {(word: string) => string|null} normalise The word in lower case, or null.
 * @returns {string[]} The words.
 */
function typedAsIs(file, text, normalise) {
	const words = text.split('\n').filter((line) => line && !line.startsWith('#'));
	for (const word of words) {
		if (normalise(word) !== word)
			throw new Error(`${file}: « ${word} » is not a word in lower case`);
	}
	return words;
}

module.exports = { inflectedWords, listedWords, typedAsIs };
