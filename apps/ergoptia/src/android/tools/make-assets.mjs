/**
 * ==============================================================================
 * MODULE: Android Keyboard Assets
 * DESCRIPTION:
 * Writes what the app carries, from the repository's own data: one JSON file per
 * layout of the analyzer's library, the shipped hotstrings, and the cases that
 * compare the Java engine with the web engine. Everything goes to out/, which
 * Git ignores.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { parse } from 'smol-toml';
import repoPaths from '#paths';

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

/** One file per layout, and the index the lists read. */
function layouts() {
	const context = {};
	vm.createContext(context);
	vm.runInContext(
		`${read(shared('ui/layout_analysis/_generated/analysis_data.js'))}; this.data = LAYOUT_ANALYSIS_DATA`,
		context
	);
	const { data } = context;
	const value = (v) => (v && typeof v === 'object' ? (v.dead ? DEAD + v.dead : null) : (v ?? null));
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
		fs.writeFileSync(
			path.join(ASSETS, 'layouts', `${layout.id}.json`),
			JSON.stringify({ name: layout.name, language: layout.language, source, rows, dead })
		);
		return [layout.id, layout.name, layout.language ?? '', source];
	});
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

/** The hotstring families the app offers, and whether each is on until the user chooses. */
const FAMILIES = JSON.parse(read(path.join(ANDROID, 'data/families.json')));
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
	for (const [family, on] of Object.entries(FAMILIES)) {
		const list = catalogueHotstrings(
			index,
			families,
			selection.filter((s) => s.startsWith(`${family}.`))
		).filter((h) => {
			const { text, cursor } = expandOutput(h.output);
			return cursor === null && text === h.output;
		});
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

/** The dictionary of a language: its frequent words with their frequency, the most frequent first, then all of them. */
function words(language) {
	const file = feature('dictionary/catalog/common/dictionaries', `${language}.txt`);
	const lines = read(file).split('\n');
	const from = lines.indexOf('@frequent') + 1;
	const to = lines.indexOf('@lexicon');
	const end = lines.indexOf('@completions');
	const alphabet = lines.find((l) => l.startsWith('@alphabet '));
	if (from < 1 || to < from || end < to || !alphabet)
		throw new Error(`${file}: a section is missing`);
	fs.writeFileSync(path.join(ASSETS, 'words', `${language}.txt`), lines.slice(from, to).join('\n'));
	fs.writeFileSync(
		path.join(ASSETS, 'words', `${language}-all.txt`),
		[alphabet, ...lines.slice(to, end)].join('\n')
	);
}

/** The rules of the shared correction: its costs and the letters it knows. */
function correction() {
	const from = (name) => read(feature('dictionary/catalog/common', name));
	fs.writeFileSync(
		path.join(ASSETS, 'words', 'correction.json'),
		JSON.stringify(parse(from('constants.toml')).correction)
	);
	fs.writeFileSync(path.join(ASSETS, 'words', 'charset.txt'), from('charset.txt'));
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
for (const language of ['fr', 'en']) words(language);
correction();
scores();
for (const file of ['emoji.txt', 'families.json'])
	fs.copyFileSync(path.join(ANDROID, 'data', file), path.join(ASSETS, file));
console.log(`${layouts()} layouts, ${hotstrings()} hotstrings on by default.`);
