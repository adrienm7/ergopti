// apps/ergoptia/src/android/tools/make-emoji.mjs

/**
 * ==============================================================================
 * MODULE: Android Keyboard Emoji Data
 *
 * DESCRIPTION:
 * Writes the emojis of the touch-keyboard package from the emoji list of Unicode
 * and the names and keywords of CLDR. Run by hand when either publishes a new
 * version: the builds of the keyboards and the emoji picker of the computers read
 * the committed files and need no network.
 *
 * FEATURES & RATIONALE:
 * 1. The groups and the order are those of Unicode, components left out.
 * 2. A skin tone is no emoji of its own: it stays on the line of its emoji.
 * 3. The names and keywords of seven languages are merged, without accents, so a
 *    search finds an emoji whatever the language typed.
 * 4. The emoji picker names each emoji in the language of the application: one
 *    file for each of its languages, with the words of those the search lacks.
 * ==============================================================================
 */

import { execFileSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import repoPaths from '#paths';

// ====================================
// ====================================
// ======= 1/ Pinned sources =======
// ====================================
// ====================================

const DATA = repoPaths.abs('packages', 'features', 'touch-keyboard', 'catalog', 'common', 'emoji');
const UNICODE = '18.0.0';
const CLDR = '49.1.0';
/** The first language names the emojis for a screen reader. */
const LANGUAGES = ['fr', 'en', 'de', 'es', 'it', 'pt', 'nl'];
/** The languages of the application, one file of names each. */
const LOCALES = fs
	.readdirSync(repoPaths.abs('i18n.package', 'locales'))
	.map((file) => path.basename(file, '.json'))
	.sort();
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
	},
	misc: {
		url: `https://registry.npmjs.org/cldr-misc-full/-/cldr-misc-full-${CLDR}.tgz`,
		hash: 'sha512-J62HFsal5m7E5x7Ck02wYwcp5gaIBUesWC9sELeTY4WMSC9Q7UxeLdxYgczs7up4vknDoDLJdgONYtePwJsPbA=='
	},
	localenames: {
		url: `https://registry.npmjs.org/cldr-localenames-full/-/cldr-localenames-full-${CLDR}.tgz`,
		hash: 'sha512-j5G/ryAIP61afGgDe51g75yJibjsX02VyjEJ5zTvt0QHk5nOI41QCBGMReL1O384wDTrXLJJwXcXXv9BTcbdug=='
	},
	subdivisions: {
		url: `https://registry.npmjs.org/cldr-subdivisions-full/-/cldr-subdivisions-full-${CLDR}.tgz`,
		hash: 'sha512-m/0sZ8ny5/vF/3Bpy4xl7ety32Ip2U/baGOmgHRRFEBIQdw5W5CRPTkKA5XwioM70bgzYSQJiReKrZ4tpPMBXg=='
	}
};
/** The packages of CLDR, unpacked each in its folder. */
const PACKAGES = Object.keys(SOURCES).filter((kind) => kind !== 'list');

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

/** The key CLDR gives an emoji: without its variation selectors. @param {string} emoji @returns {string} */
const annotationKey = (emoji) => emoji.replaceAll('\uFE0F', '');

/** Regional indicators spell a country, tag characters a part of one. */
const COUNTRY = /^[\u{1F1E6}-\u{1F1FF}]{2}$/u;
const PART = /^\u{1F3F4}([\u{E0061}-\u{E007A}]+)\u{E007F}$/u;
const KEYCAP = /^([#*0-9])\uFE0F?\u20E3$/u;
const TEN = '🔟';
const FIRST_INDICATOR = '\u{1F1E6}'.codePointAt(0);
const FIRST_TAG = '\u{E0061}'.codePointAt(0);

/**
 * Gives the name CLDR composes for a flag or a keycap its files leave out in a
 * language (« flag: Danmark »): the label of the kind, then what it shows.
 * @param {string} folder - Where the packages were unpacked.
 * @param {string} locale
 * @returns {(emoji: string) => string|undefined}
 */
function composer(folder, locale) {
	const read = (...file) => JSON.parse(fs.readFileSync(path.join(folder, ...file), 'utf8'));
	const main = (kind, file) => read(kind, 'package', 'main', locale, file).main[locale];
	const labels = main('misc', 'characterLabels.json').characterLabels;
	const countries = main('localenames', 'territories.json').localeDisplayNames.territories;
	const parts = read('subdivisions', 'package', 'subdivisions', locale, `${locale}.json`)
		.subdivisions.localeDisplayNames.subdivisions;
	const letters = (text, first, a) =>
		[...text]
			.map((c) => String.fromCodePoint(c.codePointAt(0) - first + a.codePointAt(0)))
			.join('');
	const labeled = (label, shown) => shown && `${label}: ${shown}`;
	return (emoji) => {
		if (COUNTRY.test(emoji))
			return labeled(labels.flag, countries[letters(emoji, FIRST_INDICATOR, 'A')]);
		const part = PART.exec(emoji);
		if (part) return labeled(labels.flag, parts[letters(part[1], FIRST_TAG, 'a')]);
		if (emoji === TEN) return labeled(labels.keycap, '10');
		return labeled(labels.keycap, KEYCAP.exec(emoji)?.[1]);
	};
}

/**
 * The names of every emoji in one language, one line for each emoji of the list. What
 * the search already has is not written again: a language of words.txt starts with
 * « # » and its place among the names there, and leaves the line of an emoji empty when
 * its name reads there as it is written; another one adds « | » and its own keywords.
 * @param {string[]} emojis
 * @param {string[]} search The lines of words.txt.
 * @param {Record<string, any>} found The annotations of the language.
 * @param {(emoji: string) => string|undefined} composed The names CLDR composes.
 * @param {string} locale
 * @returns {string}
 */
function namesFile(emojis, search, found, composed, locale) {
	const place = LANGUAGES.indexOf(locale);
	const lines = emojis.map((emoji, at) => {
		const known = found[annotationKey(emoji)];
		const name = known?.tts?.[0] ?? composed(emoji);
		if (!name) throw new Error(`${emoji} has no name in ${locale}`);
		const [plain, keywords] = search[at].split('|');
		const plainNames = plain.split(';');
		if (place >= 0) {
			// Two languages with one name share it: the places are no longer theirs.
			const told = plainNames.length === LANGUAGES.length && plainNames[place] === name;
			return told ? '' : name;
		}
		const has = new Set([
			...words(name),
			...plainNames.flatMap((n) => n.split(' ')),
			...keywords.split(' ')
		]);
		const more = new Set((known?.default ?? []).flatMap(words).filter((w) => !has.has(w)));
		return `${name}|${[...more].join(' ')}`;
	});
	return `${[...(place < 0 ? [] : [`# ${place}`]), ...lines].join('\n')}\n`;
}

// =============================
// =============================
// ======= 4/ The files =======
// =============================
// =============================

const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-emoji-'));
try {
	const list = groups(fs.readFileSync(fetched('list', folder), 'utf8'));
	for (const kind of PACKAGES) {
		fs.mkdirSync(path.join(folder, kind));
		execFileSync('tar', ['-xzf', fetched(kind, folder), '-C', path.join(folder, kind)]);
	}
	const languages = LANGUAGES.map((l) => annotations(folder, l));
	const lines = [`# Unicode ${UNICODE}, CLDR ${CLDR}`];
	const search = [];
	for (const group of list) {
		lines.push(`# ${group.name}`);
		for (const { emoji, tones } of group.emojis) {
			const found = languages.map((l) => l[annotationKey(emoji)]);
			const missing = LANGUAGES.filter((_, i) => !found[i]?.tts);
			if (missing.length) throw new Error(`${emoji} has no name in ${missing}`);
			const names = new Set(found.map((f) => words(f.tts[0]).join(' ')));
			const named = new Set([...names].flatMap((n) => n.split(' ')));
			const more = new Set(
				found.flatMap((f) => f.default.flatMap(words)).filter((w) => !named.has(w))
			);
			lines.push([emoji, found[0].tts[0], ...(tones.length ? [tones.join(' ')] : [])].join('\t'));
			// In order, the words of two emojis look alike to a compressor: the file is lighter to download.
			search.push(`${[...names].join(';')}|${[...more].sort().join(' ')}`);
		}
	}
	fs.writeFileSync(path.join(DATA, 'list.txt'), `${lines.join('\n')}\n`);
	fs.writeFileSync(path.join(DATA, 'words.txt'), `${search.join('\n')}\n`);
	const names = path.join(DATA, 'names');
	fs.mkdirSync(names, { recursive: true });
	const emojis = list.flatMap((group) => group.emojis.map(({ emoji }) => emoji));
	for (const locale of LOCALES)
		fs.writeFileSync(
			path.join(names, `${locale}.txt`),
			namesFile(emojis, search, annotations(folder, locale), composer(folder, locale), locale)
		);
	console.log(`${search.length} emojis in ${list.length} groups.`);
} finally {
	fs.rmSync(folder, { recursive: true, force: true });
}
