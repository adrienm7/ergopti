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

/** The dictionary of a language, and the words it expects after others. */
function words(language, folder) {
	const from = (...file) => feature('dictionary/catalog', ...file);
	const to = (name) => path.join(ASSETS, 'words', name);
	fs.writeFileSync(
		to(`${language}.txt`),
		withoutCompletions(read(from('common/dictionaries', `${language}.txt`)))
	);
	fs.copyFileSync(from('languages', folder, 'context.txt'), to(`${language}-context.txt`));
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

/** The pages of settings, each choice with its list in place of the name of the list. */
function settings() {
	const from = (...file) => JSON.parse(read(feature('touch-keyboard/catalog/common', ...file)));
	const clipboard = JSON.parse(
		read(repoPaths.abs('clipboard.package', 'catalog', 'common', 'clipboard.json'))
	);
	const lists = { choices: from('settings', 'choices.json'), look: from('look.json'), clipboard };
	const { pages } = from('settings', 'pages.json');
	for (const row of Object.values(pages).flatMap((sections) => sections.flatMap((s) => s.rows))) {
		if (!row.choices) continue;
		const [file, name] = row.choices.split('.');
		if (!lists[file]?.[name]) throw new Error(`settings: no list ${row.choices}`);
		// The days of the history are counts, stored as they are.
		row.choices = lists[file][name].map((item) => ({ id: item.id ?? item.count, name: item.name }));
	}
	fs.writeFileSync(path.join(ASSETS, 'settings.json'), JSON.stringify(pages));
}

fs.rmSync(ASSETS, { recursive: true, force: true });
for (const folder of ['layouts', 'hotstrings', 'words'])
	fs.mkdirSync(path.join(ASSETS, folder), { recursive: true });
words('fr', 'french');
words('en', 'english');
rules();
scores();
settings();
for (const name of ['list', 'words', 'license'])
	fs.copyFileSync(
		feature('touch-keyboard', 'catalog', 'common', 'emoji', `${name}.txt`),
		path.join(ASSETS, `emoji-${name}.txt`)
	);
console.log(`${layouts()} layouts, ${hotstrings()} hotstrings on by default.`);
