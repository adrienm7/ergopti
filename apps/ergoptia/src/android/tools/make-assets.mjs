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
const { default: penNet } = await import(
	repoPaths.abs('tools.codegen', 'touch-keyboard', 'pen-net.cjs')
);
const { default: penShapes } = await import(
	repoPaths.abs('tools.codegen', 'touch-keyboard', 'pen-shapes.cjs')
);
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
	// Their board is a description of its own, which only JSON holds.
	index.unshift(...bigBoards(texts));
	pack(texts, usual);
	fs.writeFileSync(path.join(ASSETS, 'index.json'), JSON.stringify(index));
	boards(data.boards);
	return index.length;
}

/** What comes before the letters of a key that may mean any of them (Guess.java). */
const GROUP = '\u0002';
/** What comes before a signal that is only a part of a letter (Way.java). */
const SIGNAL = '\u0003';

/**
 * The boards of big keys, each as a layout whose codes name a key and a side (Big.java): « k3 » is the touch of the
 * fourth key, « k3ne » its slide up and right. The digits and signs are the level of AltGr.
 */
function bigBoards(texts) {
	const folder = feature('touch-keyboard/catalog/common/boards');
	const files = fs.readdirSync(folder).filter((name) => name.startsWith('board-'));
	return files.map((name) => {
		const {
			id,
			name: title,
			hint,
			languages,
			...board
		} = JSON.parse(read(path.join(folder, name)));
		const rows = {};
		board.keys.forEach((key, i) => {
			if (key.does) return;
			if (key.signal) {
				rows[`k${i}`] = [SIGNAL + key.signal, null, key.other ? SIGNAL + key.other : null, null];
				return;
			}
			const letter = key.tap?.length > 1 && board.guess ? GROUP + key.tap : key.tap;
			const sides = new Set([...Object.keys(key.slides), ...Object.keys(key.numbers)]);
			sides.delete('tap');
			rows[`k${i}`] = [letter ?? null, null, key.numbers.tap ?? null, null];
			for (const side of sides)
				rows[`k${i}${side}`] = [key.slides[side] ?? null, null, key.numbers[side] ?? null, null];
		});
		const keys = board.keys.map(({ tap, slides, numbers, signal, other, ...place }) => place);
		const { columns, rows: high, row, most, split, guess, way } = board;
		texts.set(
			id,
			JSON.stringify({
				name: title,
				language: languages[0],
				source: hint,
				rows,
				dead: {},
				board: { columns, rows: high, row, most, split, guess, way, keys }
			})
		);
		return [id, title, languages[0], hint];
	});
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
		// A section offered on its own leaves its family, or it would be on twice.
		const recommended = selection.filter(
			(s) => s === family || (s.startsWith(`${family}.`) && !FAMILIES.some(({ id }) => id === s))
		);
		// A family the computers recommend no section of comes whole: the user turns it on knowingly.
		const whole = index.families
			.find(({ id }) => id === family)
			?.sections.map(({ id }) => `${family}.${id}`);
		const list = catalogueHotstrings(
			index,
			families,
			recommended.length ? recommended : (whole ?? [])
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

/**
 * The styles of emojis: where the fonts are, then the name, the size, the SHA-256, the title, the author and the share of
 * each. They stay in one release of their own, which every version of the app asks: they change once a year.
 */
function styles() {
	const folder = feature('touch-keyboard/catalog/common/emoji');
	const { release, sets } = JSON.parse(read(path.join(folder, 'styles.json')));
	const place = RELEASES.replace('{tag}', release).replace('{asset}', '');
	const lines = sets.map((set) =>
		[set.id, set.file, set.bytes, set.sha256, set.name, set.credit, set.share].join('\t')
	);
	fs.writeFileSync(path.join(ASSETS, 'emoji-styles.tsv'), `${[place, ...lines].join('\n')}\n`);
	for (const file of ['styles.webp', 'styles-license.txt'])
		fs.copyFileSync(path.join(folder, file), path.join(ASSETS, `emoji-${file}`));
}

/** The letters a word may hold, the numbers the engine decides with, and the coarse words some want hidden. */
function rules() {
	for (const file of ['common/charset.txt', 'languages/context.toml'])
		fs.copyFileSync(
			feature('dictionary/catalog', file),
			path.join(ASSETS, 'words', path.basename(file))
		);
	for (const [language, name] of Object.entries(LANGUAGES))
		fs.copyFileSync(
			feature('dictionary/catalog/languages', name, 'never_suggested.txt'),
			path.join(ASSETS, 'words', `never_${language}.txt`)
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

/** What pen-net.cjs reads of a shape of each letter, from the nearest to the farthest: the phone must read the same. */
function penCases(data) {
	const net = penNet.Net.of(data);
	const all = data.letters + data.digits;
	const lines = Object.entries(penShapes).map(([character, strokes]) => {
		const scores = net.scores(
			net.middle(penNet.featuresOf(strokes.map((stroke) => stroke.split(' ').map(Number))))
		);
		const order = [...all.slice(...net.setOf(all.indexOf(character)))].sort(
			(a, b) => scores[all.indexOf(b)] - scores[all.indexOf(a)]
		);
		return [character, strokes.join(';'), order.join('')].join('\t');
	});
	fs.writeFileSync(path.join(OUT, 'pen.tsv'), lines.join('\n'));
}

/** The weights that read a letter drawn with a finger, as Pen.java reads them. */
function pen() {
	const data = JSON.parse(read(feature('touch-keyboard/catalog/common/pen.json')));
	const text = (value) => {
		const bytes = Buffer.from(value, 'utf8');
		return Buffer.concat([Buffer.from([bytes.length >> 8, bytes.length & 255]), bytes]);
	};
	const floats = (values) => {
		const bytes = Buffer.alloc(4 * values.length);
		values.forEach((value, i) => bytes.writeFloatBE(value, 4 * i));
		return bytes;
	};
	const hidden = Buffer.alloc(4);
	hidden.writeInt32BE(data.first.bias.length);
	const layers = [data.first, data.second].flatMap(({ bias, scales, weights }) => [
		floats(bias),
		floats(scales),
		Buffer.from(weights, 'base64')
	]);
	fs.writeFileSync(
		path.join(ASSETS, 'pen.bin'),
		Buffer.concat([text(data.letters), text(data.digits), hidden, ...layers])
	);
	penCases(data);
}

fs.rmSync(ASSETS, { recursive: true, force: true });
for (const folder of ['layouts', 'hotstrings', 'words'])
	fs.mkdirSync(path.join(ASSETS, folder), { recursive: true });
downloads();
rules();
scores();
pen();
fs.writeFileSync(path.join(ASSETS, 'settings.json'), JSON.stringify(makeData.settingsPages()));
for (const name of ['list', 'words', 'license'])
	fs.copyFileSync(
		feature('touch-keyboard', 'catalog', 'common', 'emoji', `${name}.txt`),
		path.join(ASSETS, `emoji-${name}.txt`)
	);
styles();
console.log(`${layouts()} layouts, ${hotstrings()} hotstrings on by default.`);
