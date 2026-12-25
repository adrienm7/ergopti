// apps/ergoptia/src/android/tools/make-assets.mjs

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
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ANDROID = path.dirname(HERE);
const ROOT = path.resolve(ANDROID, '../../../..');
const OUT = path.join(ANDROID, 'out');
const ASSETS = path.join(OUT, 'assets');
const at = (...p) => path.join(ROOT, ...p);
const read = (file) => fs.readFileSync(file, 'utf8');
// A value that starts with this character names a dead key (Layout.java isDead).
const DEAD = '\u0001';

const { catalogueHotstrings, defaultSelection, matcherOptions } = await import(
	at('packages/features/hotstrings/src/web/catalogue.js')
);
const { HotstringMatcher } = await import(
	at('packages/features/hotstrings-web/src/web/matcher.ts')
);
const { expandOutput } = await import(
	at('packages/features/hotstrings-web/src/web/placeholders.ts')
);

/** One file per layout, and the index the lists read. */
function layouts() {
	const context = {};
	vm.createContext(context);
	vm.runInContext(
		`${read(at('apps/ergoptia/src/_shared/ui/layout_analysis/_generated/analysis_data.js'))}; this.data = LAYOUT_ANALYSIS_DATA`,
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

const SHIPPED_ON = ['french_autocorrection', 'french_magickey', 'autocorrection', 'magic_key'];
const OTHERS = [
	'english_autocorrection',
	'rolls',
	'sfbs_reduction',
	'distances_reduction',
	'french_distancesreduction'
];
const field = (text) => text.replaceAll('\n', '\\n').replaceAll('\t', '\\t');

/** The shipped hotstrings, one file per family: trigger, output, flags (Hotstrings.java), priority. */
function hotstrings() {
	const folder = at('packages/features/hotstrings/_generated/web/catalogue');
	const index = JSON.parse(read(path.join(folder, 'index.json')));
	const families = Object.fromEntries(
		index.families.map((f) => [f.id, JSON.parse(read(path.join(folder, f.file)))])
	);
	const selection = [...defaultSelection(index, 'recommended')];
	const kept = [];
	for (const family of [...SHIPPED_ON, ...OTHERS]) {
		const list = catalogueHotstrings(
			index,
			families,
			selection.filter((s) => s.startsWith(`${family}.`))
		).filter((h) => {
			const { text, cursor } = expandOutput(h.output);
			return cursor === null && text === h.output;
		});
		if (SHIPPED_ON.includes(family)) kept.push(...list);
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

/** The frequent words of a dictionary, the most frequent first. */
function words(language) {
	const file = at('packages/features/dictionary/catalog/common/dictionaries', `${language}.txt`);
	const lines = read(file).split('\n');
	const from = lines.indexOf('@frequent') + 1;
	const to = lines.indexOf('@lexicon');
	if (from < 1 || to < from) throw new Error(`${file}: no @frequent section`);
	fs.writeFileSync(
		path.join(ASSETS, 'words', `${language}.txt`),
		lines
			.slice(from, to)
			.map((l) => l.split('\t')[1])
			.join('\n')
	);
}

fs.rmSync(ASSETS, { recursive: true, force: true });
for (const folder of ['layouts', 'hotstrings', 'words'])
	fs.mkdirSync(path.join(ASSETS, folder), { recursive: true });
for (const language of ['fr', 'en']) words(language);
fs.copyFileSync(path.join(ANDROID, 'data/emoji.txt'), path.join(ASSETS, 'emoji.txt'));
console.log(`${layouts()} layouts, ${hotstrings()} hotstrings on by default.`);
