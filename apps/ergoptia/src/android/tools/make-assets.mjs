/**
 * ==============================================================================
 * MODULE: Android Keyboard Assets
 * DESCRIPTION:
 * Writes what the app carries, from the repository's own data: the layouts of the
 * analyzer's library, several to a file (Packs.java), the shipped hotstrings, and the cases that
 * compare the Java engine with the web engine. Everything goes to out/, which
 * Git ignores.
 * ==============================================================================
 */

import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import zlib from 'node:zlib';
import repoPaths from '#paths';
import makeData from './make-data.cjs';
import wordFiles from './word-files.cjs';
import products from '#products';

const ANDROID = repoPaths.abs('ergoptia.android');
const OUT = path.join(ANDROID, 'out');
const ASSETS = path.join(OUT, 'assets');
const shared = (...p) => repoPaths.abs('ergoptia.shared', ...p);
const feature = (...p) => repoPaths.abs('packages', 'features', ...p);
const read = (file) => fs.readFileSync(file, 'utf8');
// A value that starts with this character names a dead key (Layout.java isDead).
const DEAD = '\u0001';

const { default: ranking } = await import(repoPaths.abs('tools.build', 'site-library-ranking.cjs'));
const { catalogueHotstrings, defaultSelection, matcherOptions } = await import(
	feature('hotstrings/src/web/catalogue.js')
);
const { HotstringMatcher } = await import(feature('hotstrings/web/src/web/matcher.ts'));
const { expandOutput } = await import(feature('hotstrings/web/src/web/placeholders.ts'));

/**
 * The packs of layouts, one for each first letter of their names, « id, tab, JSON » to a line. Alone they weigh 543 KB
 * once compressed, so 193 KB: neighbors by name are variants of one another. The name tells its file, without a list.
 * Reading ends at the layout sought: those of the systems and ours, which nearly everyone types with, come first.
 */
function pack(texts, usual) {
	const ids = [...texts.keys()].sort();
	const ordered = [...ids.filter((id) => usual.has(id)), ...ids.filter((id) => !usual.has(id))];
	const packs = Map.groupBy(ordered, (id) => id[0]);
	for (const [letter, ids] of packs) {
		// A phone and a computer do not agree on whether « A » and « a » name one file.
		if (!/[a-z0-9]/.test(letter)) throw new Error(`layout id: ${ids[0]}`);
		fs.writeFileSync(
			path.join(ASSETS, 'layouts', `${letter}.txt`),
			ids.map((id) => `${id}\t${texts.get(id)}\n`).join('')
		);
	}
}

/** One layout as Layout.carried() reads it: signs no text holds stand between its values, its lists and its parts. */
function flat({ name, language, rows, dead }) {
	const [NOTHING, PART, LIST, VALUE] = ['\u001c', '\u001d', '\u001e', '\u001f'];
	const LEVELS = 4;
	const checked = (text) => {
		// The mark of a dead key is the one sign of this kind a value may hold.
		if ([...text].some((c) => c < ' ' && c !== DEAD))
			throw new Error(`${name}: a sign that parts values`);
		return text;
	};
	const list = (values) => values.map((v) => (v === null ? NOTHING : checked(v))).join(VALUE);
	const keys = Object.entries(rows).map(([code, levels]) =>
		list([code, ...Array.from({ length: LEVELS }, (_, i) => levels[i] ?? null)])
	);
	const tables = Object.entries(dead).map(([key, table]) =>
		list([key, ...Object.entries(table).flat()])
	);
	return [checked(name), checked(language), keys.join(LIST), tables.join(LIST)].join(PART);
}

/** The packs, and the index the lists read. */
function layouts() {
	const context = {};
	vm.createContext(context);
	vm.runInContext(
		`${read(shared('ui/layout_analysis/_generated/analysis_data.js'))}; this.data = LAYOUT_ANALYSIS_DATA`,
		context
	);
	const { data } = context;
	const value = (v) => (v && typeof v === 'object' ? (v.dead ? DEAD + v.dead : null) : (v ?? null));
	const texts = new Map();
	const usual = new Set();
	const index = data.layouts.map((layout) => {
		if (!/^[\w.-]+$/.test(layout.id)) throw new Error(`layout id: ${layout.id}`);
		const rows = {};
		for (const [code, levels] of Object.entries(layout.rows))
			if (code !== 'Enter' && code !== 'Tab') rows[code] = levels.slice(0, 4).map(value);
		const dead = {};
		for (const [name, table] of Object.entries(layout.dead ?? {}))
			dead[name] = Object.fromEntries(
				Object.entries(table)
					.filter(([, v]) => value(v) !== null)
					.map(([k, v]) => [k.replace(/^dead:/, DEAD), value(v)])
			);
		const from = data.library_sources[layout.source];
		const source = from
			? [from.name, from.licence_id].filter(Boolean).join(' · ')
			: layout.origin === 'reference'
				? 'Référence système'
				: 'Ergopti';
		if (!from) usual.add(layout.id);
		texts.set(layout.id, flat({ name: layout.name, language: layout.language ?? '', rows, dead }));
		return [layout.id, layout.name, layout.language ?? '', source];
	});
	pack(texts, usual);
	fs.writeFileSync(path.join(ASSETS, 'index.json'), JSON.stringify(index));
	boards(data.boards);
	return index.length;
}

/** The column keyboards the app draws: « code x y row » per key, without the thumb keys. */
function boards(all) {
	const thumbs = 5;
	const out = {};
	for (const [id, board] of Object.entries(all))
		out[id] = Object.entries(board.keys)
			.filter(([code, key]) => key.row < thumbs && code !== 'Space')
			.map(([code, key]) => [code, key.x, key.y, key.row].join(' '));
	fs.writeFileSync(path.join(ASSETS, 'boards.json'), JSON.stringify(out));
}

/** The hotstring families the app offers, or one section of a family, and whether each is on until the user chooses. */
const { families: FAMILIES } = JSON.parse(
	read(feature('touch-keyboard/catalog/common/hotstrings.json'))
);
const field = (text) => text.replaceAll('\n', '\\n').replaceAll('\t', '\\t');

/** The shipped hotstrings, one file per family: trigger, output, flags (Hotstrings.java), priority. */
function hotstrings() {
	const folder = feature('hotstrings/_generated/web/catalogue');
	const index = JSON.parse(read(path.join(folder, 'index.json')));
	const families = Object.fromEntries(
		index.families.map((f) => [f.id, JSON.parse(read(path.join(folder, f.file)))])
	);
	const selection = [...defaultSelection(index, 'recommended')];
	const kept = [];
	for (const { id: family, on } of FAMILIES) {
		const list = catalogueHotstrings(
			index,
			families,
			// A section offered on its own leaves its family, or it would be on twice.
			selection.filter(
				(s) => s === family || (s.startsWith(`${family}.`) && !FAMILIES.some(({ id }) => id === s))
			)
		).filter((h) => {
			const { text, cursor } = expandOutput(h.output);
			return cursor === null && text === h.output;
		});
		if (!list.length) throw new Error(`No hotstring in ${family}.`);
		if (on) kept.push(...list);
		const line = (h) =>
			[
				field(h.trigger),
				field(h.output),
				(h.wordStart ? 1 : 0) |
					(h.expand === 'immediate' ? 2 : 0) |
					(h.conformCase === false ? 4 : 0) |
					(h.caseSensitive ? 8 : 0),
				h.priority
			].join('\t');
		fs.writeFileSync(
			path.join(ASSETS, 'hotstrings', `${family}.tsv`),
			`${list.map(line).join('\n')}\n`
		);
	}
	cases(kept, matcherOptions(index));
	return kept.length;
}

/** What the web engine answers for every shipped trigger, in four casings and five contexts. */
function cases(list, options) {
	const matcher = new HotstringMatcher(list, options);
	const lines = [];
	for (const { trigger, expand } of list)
		for (const typed of [
			trigger,
			trigger.toUpperCase(),
			trigger[0].toUpperCase() + trigger.slice(1),
			trigger.slice(0, -1) + trigger.slice(-1).toUpperCase()
		])
			for (const lead of ['', 'le ', 'x', '(', '«\u00a0'])
				for (const end of expand === 'immediate' ? [''] : [' ', '.', '★', '\n']) {
					const text = lead + typed + end;
					const key = [...text].pop();
					const before = text.slice(0, -key.length);
					matcher.applied('\u0000'); // Each case stands alone: no earlier expansion to take back.
					const edit = matcher.match(before, key);
					lines.push(
						[
							field(before),
							field(key),
							edit?.deleteCount ?? -1,
							field(edit?.insert ?? ''),
							field(edit?.restore ?? '')
						].join('\t')
					);
				}
	fs.writeFileSync(path.join(OUT, 'cases.tsv'), lines.join('\n'));
}

/**
 * A dictionary without the lines of its completions, which the desktop engines read and the phone's does not: it ranks
 * its own. The two marks stay, since they end the section before.
 */
function withoutCompletions(dictionary) {
	const mark = '\n@completions\n';
	const from = dictionary.indexOf(mark);
	const to = dictionary.indexOf('\n@end\n', from);
	if (from < 0 || to < 0) throw new Error('dictionary: its completions were not found');
	return dictionary.slice(0, from + mark.length - 1) + dictionary.slice(to);
}

/** Where a release keeps its files, for every program of the repository. */
const { release_download: RELEASES } = repoPaths.manifest;

/** The languages, whose words the app downloads: with them it would weigh twelve times as much. */
const LANGUAGES = {
	fr: 'french',
	en: 'english',
	de: 'german',
	es: 'spanish',
	it: 'italian',
	pt: 'portuguese',
	nl: 'dutch'
};

/**
 * The files of the languages, published beside the APK, and the list the app holds of them:
 * where they are, then the name, size and SHA-256 of each. A release has a place for them (ANDROID_RELEASE_TAG), and an
 * app built by hand may carry them (word-files.cjs).
 */
function downloads() {
	const folder = path.join(OUT, 'languages');
	fs.rmSync(folder, { recursive: true, force: true });
	fs.mkdirSync(folder, { recursive: true });
	const place = wordFiles.placeOf(RELEASES);
	const carried = wordFiles.carries();
	const lines = Object.entries(LANGUAGES).map(([language, name]) => {
		const from = (file) => feature('dictionary/catalog/languages', name, file);
		// The words the desktops ship too are with their files; the others stay beside their context.
		const shipped = feature('dictionary/catalog/common/dictionaries', `${language}.txt`);
		const words = fs.existsSync(shipped) ? shipped : from('words.txt');
		const list = Buffer.from(withoutCompletions(read(words)));
		const context = fs.readFileSync(from('context.txt'));
		const packed = zlib.gzipSync(Buffer.concat([Buffer.from(`${list.length}\n`), list, context]), {
			level: zlib.constants.Z_BEST_COMPRESSION
		});
		const file = `${products.name('app', 'asset_stem')}-android-words-${language}.gz`;
		fs.writeFileSync(path.join(folder, file), packed);
		const digest = crypto.createHash('sha256').update(packed).digest('hex');
		const listed = carried ? wordFiles.carriedName(file) : file;
		if (carried) fs.writeFileSync(path.join(ASSETS, 'words', listed), packed);
		return [language, listed, packed.length, digest].join('\t');
	});
	fs.writeFileSync(
		path.join(ASSETS, 'words', 'downloads.tsv'),
		`${[place, ...lines].join('\n')}\n`
	);
}

/** The letters a word may hold, and the numbers the engine decides with. */
function rules() {
	for (const file of ['common/charset.txt', 'languages/context.toml'])
		fs.copyFileSync(
			feature('dictionary/catalog', file),
			path.join(ASSETS, 'words', path.basename(file))
		);
}

/** The corpora the layouts are measured on, by language. */
const MEASURED = { fr: 'fr_wikipedia_1m', en: 'en_wikipedia_1m' };
/** The columns Scores.java reads, in its order: the analyzer's score, then its metrics. */
const METRICS = ['sfb', 'lsb', 'distance', 'alternation', 'roll_in', 'unsupported'];

/** What the analyzer finds for every layout, on the site's default settings: one line per layout and language. */
function scores() {
	const lines = Object.entries(MEASURED).flatMap(([language, corpus]) => {
		const { columns, ids } = ranking.defaultRanking(corpus);
		return ids.map((id, i) =>
			[
				id,
				language,
				...[columns.total[i], ...METRICS.map((m) => columns.metrics[m][i])].map((v) => v.toFixed(2))
			].join('\t')
		);
	});
	fs.writeFileSync(path.join(ASSETS, 'scores.tsv'), lines.join('\n'));
}

fs.rmSync(ASSETS, { recursive: true, force: true });
for (const folder of ['layouts', 'hotstrings', 'words'])
	fs.mkdirSync(path.join(ASSETS, folder), { recursive: true });
downloads();
rules();
scores();
fs.writeFileSync(path.join(ASSETS, 'settings.json'), JSON.stringify(makeData.settingsPages()));
for (const name of ['list', 'words', 'license'])
	fs.copyFileSync(
		feature('touch-keyboard', 'catalog', 'common', 'emoji', `${name}.txt`),
		path.join(ASSETS, `emoji-${name}.txt`)
	);
console.log(`${layouts()} layouts, ${hotstrings()} hotstrings on by default.`);
