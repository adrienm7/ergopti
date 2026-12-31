/**
 * ==============================================================================
 * MODULE: Android Keyboard Assets
 * DESCRIPTION:
 * Writes what every app carries, from the repository's own data: the usual layouts,
 * a line for each (Packs.java), the hotstrings of no language, and the cases that
 * compare the Java engine with the web engine. What comes in the files of the
 * languages goes to out/files (language-file-contents.cjs reads it): every layout
 * with its scores, the hotstrings of each language, the names of the emojis.
 * Everything goes to out/, which Git ignores.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import zlib from 'node:zlib';
import repoPaths from '#paths';
import { packNames } from './emoji-names.mjs';
import { DEAD, writeLayout } from './layout-pack.mjs';
import makeData from './make-data.cjs';
import systemLayouts from './make-system-layouts.cjs';
import { machineVectors, tapHoldCases } from './tap-hold-cases.mjs';
import workflows from './workflow-texts.cjs';
import { createRequire } from 'node:module';

const { loadPolicy } = createRequire(import.meta.url)(
	repoPaths.abs('tools.lib', 'language-file-catalog.cjs')
);

const ANDROID = repoPaths.abs('ergoptia.android');
const OUT = path.join(ANDROID, 'out');
const ASSETS = path.join(OUT, 'assets');
/** What the files of the languages are made of. */
const FILES = path.join(OUT, 'files');
const feature = (...p) => repoPaths.abs('packages', 'features', ...p);
const read = (file) => fs.readFileSync(file, 'utf8');

const { default: ranking } = await import(repoPaths.abs('tools.build', 'site-library-ranking.cjs'));
const { default: brailleWords } = await import(
	repoPaths.abs('tools.codegen', 'touch-keyboard', 'braille-words.cjs')
);
const { default: brailleMixed } = await import(
	repoPaths.abs('tools.codegen', 'touch-keyboard', 'braille-mixed.cjs')
);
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

/** The layouts every app carries, by their source or their id. */
const { sources: USUAL_SOURCES, ids: USUAL_IDS } = loadPolicy().usual_layouts;

/**
 * Writes the layouts, « id, tab, layout » to a line. Reading ends at the layout sought, so ours and those of the systems,
 * which nearly everyone types with, come first; then neighbors by name, variants of one another, compress best together.
 * The application has the usual ones by first letter: each opening of the keyboard unpacks the file of one.
 */
function pack(texts, usual, ours) {
	const rank = (id) => (ours.has(id) ? 0 : usual.has(id) ? 1 : 2);
	const ids = [...texts.keys()].sort().sort((a, b) => rank(a) - rank(b));
	const lines = (list) => list.map((id) => `${id}\t${texts.get(id)}\n`).join('');
	fs.writeFileSync(path.join(FILES, 'layouts.txt'), lines(ids));
	const own = ids.filter((id) => usual.has(id));
	for (const [letter, some] of Map.groupBy(own, (id) => id[0])) {
		// A phone and a computer do not agree on whether « A » and « a » name one file.
		if (!/[a-z0-9]/.test(letter)) throw new Error(`layout id: ${some[0]}`);
		fs.writeFileSync(path.join(ASSETS, 'layouts', `${letter}.txt`), lines(some));
	}
}

/** The layouts, and the index the lists read. */
function layouts() {
	const data = systemLayouts.library();
	const value = (v) => (v && typeof v === 'object' ? (v.dead ? DEAD + v.dead : null) : (v ?? null));
	const texts = new Map();
	const usual = new Set(USUAL_IDS);
	const ours = new Set();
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
		if (!from) ours.add(layout.id);
		if (USUAL_SOURCES.includes(layout.source)) usual.add(layout.id);
		const ansi = layout.geometry === 'ansi';
		texts.set(
			layout.id,
			writeLayout({ name: layout.name, language: layout.language ?? '', rows, dead, ansi })
		);
		return [layout.id, layout.name, layout.language ?? '', source];
	});
	// Their board is a description of its own, which only JSON holds.
	const big = bigBoards(texts);
	for (const [id] of big) usual.add(id);
	index.unshift(...big);
	const lost = [...usual].filter((id) => !texts.has(id));
	if (lost.length > 0) throw new Error(`no such usual layout: ${lost.join(', ')}`);
	pack(texts, usual, ours);
	fs.writeFileSync(path.join(FILES, 'index.json'), JSON.stringify(index));
	fs.writeFileSync(
		path.join(ASSETS, 'index.json'),
		JSON.stringify(index.filter(([id]) => usual.has(id)))
	);
	fs.writeFileSync(path.join(ASSETS, 'workflows.json'), JSON.stringify(workflows.rules()));
	boards(data.boards);
	scores(usual);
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

/**
 * The shipped hotstrings, one file per family: trigger, output, flags (Hotstrings.java), priority. Those of a language come
 * with it, in its file.
 */
function hotstrings() {
	const folder = feature('hotstrings/_generated/web/catalogue');
	const index = JSON.parse(read(path.join(folder, 'index.json')));
	const families = Object.fromEntries(
		index.families.map((f) => [f.id, JSON.parse(read(path.join(folder, f.file)))])
	);
	const selection = [...defaultSelection(index, 'recommended')];
	const ofLanguage = makeData.hotstringLanguages().family;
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
					(h.caseSensitive ? 8 : 0) |
					(h.finalResult ? 16 : 0),
				h.priority
			].join('\t');
		fs.writeFileSync(
			path.join(ofLanguage.includes(family) ? FILES : ASSETS, 'hotstrings', `${family}.tsv`),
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

/** Where a release keeps its files, for every program of the repository. */
const { release_download: RELEASES } = repoPaths.manifest;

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

/** The pictures of the themes, which are texts: every application carries them, since all of them weigh less than a photo. */
function scenes() {
	fs.cpSync(feature('touch-keyboard/catalog/common/scenes'), path.join(ASSETS, 'scenes'), {
		recursive: true
	});
}

/** The letters a word may hold, and the numbers the engine decides with. */
function rules() {
	fs.copyFileSync(
		feature('dictionary/catalog/common/charset.txt'),
		path.join(ASSETS, 'words', 'charset.txt')
	);
	// The comments explain the rules to who writes them: the phone would only carry them.
	fs.writeFileSync(
		path.join(ASSETS, 'words', 'context.toml'),
		read(feature('dictionary/catalog/languages/context.toml')).replace(/^(?:#.*)?\n/gm, '')
	);
}

/** The corpora the layouts are measured on, by language. */
const MEASURED = { fr: 'fr_wikipedia_1m', en: 'en_wikipedia_1m' };
/** The columns Scores.java reads, in its order: the analyzer's score, then its metrics. */
const METRICS = ['sfb', 'lsb', 'distance', 'alternation', 'roll_in', 'unsupported'];

/** What the analyzer finds for every layout, on the site's default settings: one line per layout and language. */
function scores(usual) {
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
	const known = lines.filter((line) => usual.has(line.split('\t', 1)[0]));
	fs.writeFileSync(path.join(FILES, 'scores.tsv'), lines.join('\n'));
	fs.writeFileSync(path.join(ASSETS, 'scores.tsv'), known.join('\n'));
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

/** What braille-words.cjs reads of known words, with the words of the phone and without: BrailleWords.java must read the same. */
function brailleCases(codes) {
	const lines = Object.entries(brailleWords.CASES).flatMap(([id, { likely, cells }]) => {
		const [base, more] = [codes[id.split('_')[0]], codes[id]];
		const readers = [new Map(Object.entries(likely)), null].map(
			(words) =>
				new brailleWords.BrailleWords(base, more, words && ((word) => words.get(word) ?? 0))
		);
		return [...cells.map(([dots]) => dots), ...brailleMixed.swept(base, more)].map((dots) =>
			[id, dots, ...readers.map((reader) => reader.read(dots.split(' ')) ?? '')].join('\t')
		);
	});
	const words = Object.entries(brailleWords.CASES).flatMap(([id, { likely }]) =>
		Object.entries(likely).map(([word, score]) => [id, word, score].join('\t'))
	);
	fs.writeFileSync(path.join(OUT, 'braille.tsv'), lines.join('\n'));
	fs.writeFileSync(path.join(OUT, 'braille-likely.tsv'), words.join('\n'));
	const mixed = Object.entries(brailleWords.CASES).flatMap(([id, { cells }]) => {
		const [base, more] = [codes[id.split('_')[0]], codes[id]];
		const readers = [brailleMixed.weigh, null].map(
			(weigh) => new brailleWords.BrailleWords(base, more, weigh)
		);
		return brailleMixed
			.mixed(base, more, cells)
			.map((dots) =>
				[id, dots, ...readers.map((reader) => reader.read(dots.split(' ')) ?? '')].join('\t')
			);
	});
	fs.writeFileSync(path.join(OUT, 'braille-mixed.tsv'), mixed.join('\n'));
}

/** The codes of braille, read by BrailleCode.java when a cell is first pressed. */
function braille() {
	const codes = Object.fromEntries(
		Object.entries(brailleWords.FILES).map(([id, file]) => {
			const { _comment, ...code } = JSON.parse(
				read(feature(`touch-keyboard/catalog/common/${file}.json`))
			);
			fs.writeFileSync(path.join(ASSETS, 'braille', `${id}.json`), JSON.stringify(code));
			return [id, code];
		})
	);
	brailleCases(codes);
}

for (const folder of [ASSETS, FILES]) {
	fs.rmSync(folder, { recursive: true, force: true });
	fs.mkdirSync(path.join(folder, 'hotstrings'), { recursive: true });
}
for (const folder of ['braille', 'layouts', 'words']) fs.mkdirSync(path.join(ASSETS, folder));
rules();
pen();
braille();
fs.writeFileSync(
	path.join(ASSETS, 'settings.json'),
	JSON.stringify(makeData.settingsPages().pages)
);
const emojis = (name) => feature('touch-keyboard', 'catalog', 'common', 'emoji', `${name}.txt`);
for (const name of ['list', 'license'])
	fs.copyFileSync(emojis(name), path.join(ASSETS, `emoji-${name}.txt`));
// The names follow the order of the list: both come in one file.
fs.copyFileSync(emojis('list'), path.join(FILES, 'emoji-list.txt'));
fs.writeFileSync(path.join(FILES, 'emoji-names.bin'), packNames(read(emojis('words'))));
styles();
scenes();
machineVectors(OUT);
tapHoldCases(path.join(OUT, 'tap-hold-cases.jsonl'));
console.log(`${layouts()} layouts, ${hotstrings()} hotstrings on by default.`);
