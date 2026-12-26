// apps/ergoptia/src/android/tools/make-emoji.mjs

/**
 * ==============================================================================
 * MODULE: Android Keyboard Emoji Data
 *
 * DESCRIPTION:
 * Writes data/emoji-list.txt and data/emoji-words.txt from the emoji list of Unicode
 * and the names and keywords of CLDR. Run by hand when either publishes a new
 * version: the build of the keyboard reads the two committed files and needs no
 * network.
 *
 * FEATURES & RATIONALE:
 * 1. The groups and the order are those of Unicode, components left out.
 * 2. A skin tone is no emoji of its own: it stays on the line of its emoji.
 * 3. The names and keywords of seven languages are merged, without accents, so a
 *    search finds an emoji whatever the language typed.
 * ==============================================================================
 */

import { execFileSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

// ====================================
// ====================================
// ======= 1/ Pinned sources =======
// ====================================
// ====================================

const DATA = path.join(path.dirname(fileURLToPath(import.meta.url)), '..', 'data');
const UNICODE = '18.0.0';
const CLDR = '49.1.0';
/** The first language names the emojis for a screen reader. */
const LANGUAGES = ['fr', 'en', 'de', 'es', 'it', 'pt', 'nl'];
const SOURCES = {
	list: {
		url: `https://unicode.org/Public/${UNICODE}/emoji/emoji-test.txt`,
		hash: 'sha512-xNGjjdz+ntYDaGWgSUyppJ+gb/32YCm4r2MAhiE3xHwNlquNz+c7VcZwr13lVyapJpaCtSnKm5gEs7se2OMLQA=='
	},
	annotations: {
		url: `https://registry.npmjs.org/cldr-annotations-full/-/cldr-annotations-full-${CLDR}.tgz`,
		hash: 'sha512-2y5gDFjPB7zcOTe2s7Fj2vQI5kR6KuItO77k8xUE56KXYBqZblcb1LcMWypP86gWYknjQZZKY5lldpK2/iWe/A=='
	},
	annotationsDerived: {
		url: `https://registry.npmjs.org/cldr-annotations-derived-full/-/cldr-annotations-derived-full-${CLDR}.tgz`,
		hash: 'sha512-Axx0vO3XCganAG6WRBQPah0WedIIYTCoGHwuH2Uj+F85N8+k8VOPcC1w/V+s3GhvvZkMmZQgUHmV2hkbvS9arw=='
	}
};

/**
 * Downloads a source with curl, which follows the proxy settings, and checks it.
 * @param {string} name - Key of SOURCES.
 * @param {string} folder - Where the file goes.
 * @returns {string} The path of the file.
 */
function fetched(name, folder) {
	const { url, hash } = SOURCES[name];
	const file = path.join(folder, path.basename(url));
	execFileSync('curl', ['--fail', '--silent', '--show-error', '--location', '--output', file, url]);
	const got = `sha512-${crypto.createHash('sha512').update(fs.readFileSync(file)).digest('base64')}`;
	if (got !== hash) throw new Error(`${url} changed: ${got}`);
	return file;
}

// ============================
// ============================
// ======= 2/ The list =======
// ============================
// ============================

/**
 * Reads the groups, each emoji with its skin tones.
 * @param {string} text - The content of emoji-test.txt.
 * @returns {{name: string, emojis: {emoji: string, tones: string[]}[]}[]} The groups in order.
 */
function groups(text) {
	const all = [];
	let known;
	for (const line of text.split('\n')) {
		const group = /^# group: (.+)$/.exec(line);
		if (group) {
			all.push({ name: group[1], emojis: [] });
			known = new Map();
		}
		const entry = /^([0-9A-F ]+?) *; fully-qualified +# \S+ E[\d.]+ (.+)$/.exec(line);
		if (!entry) continue;
		const emoji = String.fromCodePoint(...entry[1].split(' ').map((c) => parseInt(c, 16)));
		const [kind, details = ''] = entry[2].split(': ');
		const kept = details.split(', ').filter((d) => d && !/^person$|skin tone$/.test(d));
		const name = [kind, ...kept].join(': ');
		if (/[\u{1F3FB}-\u{1F3FF}]/u.test(emoji)) {
			if (!known.has(name)) throw new Error(`${entry[2]}: no emoji without skin tone`);
			known.get(name).tones.push(emoji);
		} else {
			const e = { emoji, tones: [] };
			known.set(name, e);
			all.at(-1).emojis.push(e);
		}
	}
	return all.filter((g) => g.emojis.length);
}

// =============================
// =============================
// ======= 3/ The words =======
// =============================
// =============================

/**
 * The words of a text as the search compares them; Emoji.words in Java does the same.
 * @param {string} text - A name or a keyword.
 * @returns {string[]} Small letters and digits without accents.
 */
function words(text) {
	return text
		.toLowerCase()
		.replaceAll('œ', 'oe')
		.replaceAll('æ', 'ae')
		.replaceAll('ß', 'ss')
		.normalize('NFD')
		.replace(/\p{M}/gu, '')
		.split(/[^\p{L}\p{N}]+/u)
		.filter(Boolean);
}

/**
 * The names and keywords of one language.
 * @param {string} folder - Where the two packages were unpacked.
 * @param {string} language - A CLDR locale.
 * @returns {Record<string, {default: string[], tts: string[]}>} By emoji, without variation selectors.
 */
function annotations(folder, language) {
	return Object.assign(
		{},
		...['annotations', 'annotationsDerived'].map((kind) => {
			const file = path.join(folder, kind, 'package', kind, language, 'annotations.json');
			return JSON.parse(fs.readFileSync(file, 'utf8'))[kind].annotations;
		})
	);
}

// =============================
// =============================
// ======= 4/ The files =======
// =============================
// =============================

const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-emoji-'));
try {
	const list = groups(fs.readFileSync(fetched('list', folder), 'utf8'));
	for (const kind of ['annotations', 'annotationsDerived']) {
		fs.mkdirSync(path.join(folder, kind));
		execFileSync('tar', ['-xzf', fetched(kind, folder), '-C', path.join(folder, kind)]);
	}
	const languages = LANGUAGES.map((l) => annotations(folder, l));
	const lines = [`# Unicode ${UNICODE}, CLDR ${CLDR}`];
	const search = [];
	for (const group of list) {
		lines.push(`# ${group.name}`);
		for (const { emoji, tones } of group.emojis) {
			const found = languages.map((l) => l[emoji.replaceAll('\uFE0F', '')]);
			const missing = LANGUAGES.filter((_, i) => !found[i]?.tts);
			if (missing.length) throw new Error(`${emoji} has no name in ${missing}`);
			const names = new Set(found.map((f) => words(f.tts[0]).join(' ')));
			const named = new Set([...names].flatMap((n) => n.split(' ')));
			const more = new Set(
				found.flatMap((f) => f.default.flatMap(words)).filter((w) => !named.has(w))
			);
			lines.push([emoji, found[0].tts[0], ...(tones.length ? [tones.join(' ')] : [])].join('\t'));
			search.push(`${[...names].join(';')}|${[...more].join(' ')}`);
		}
	}
	fs.writeFileSync(path.join(DATA, 'emoji-list.txt'), `${lines.join('\n')}\n`);
	fs.writeFileSync(path.join(DATA, 'emoji-words.txt'), `${search.join('\n')}\n`);
	console.log(`${search.length} emojis in ${list.length} groups.`);
} finally {
	fs.rmSync(folder, { recursive: true, force: true });
}
