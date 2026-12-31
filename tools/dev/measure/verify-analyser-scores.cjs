// tools/dev/measure/verify-analyser-scores.cjs

/**
 * ==============================================================================
 * MODULE: Analyser Scores Fidelity Check
 * DESCRIPTION:
 * A maintainer tool, never run in CI (it needs the network or a local build of
 * an analyser): compares our reproductions of the other layout analysers
 * (common/ui/layout_analysis/analyser_scores.js) with the real tools on many
 * corpora and prints the gap per corpus, per layout and per analyser.
 *
 * FEATURES & RATIONALE:
 * 1. KLAnext (closed source): its own numbers, read on its site, are kept in
 *    {tools}/dev/measure/klanext-reference.json; its preset texts, whose
 *    licence is unknown, are downloaded at run time and never stored in the
 *    repository. Each layout is scored twice: our library's layout (what the
 *    Studio shows) and the same layout with the keys KLAnext's own layout
 *    file places differently (the « definitions » of the reference), which
 *    isolates the formula from the layout data.
 * 2. Oxeylyzer (--oxeylyzer=<exe> --oxeylyzer-data=<dir>): runs the real REPL
 *    on our shippable corpus texts in a temporary copy of its data folder (the
 *    one it downloads on its first run), one language per text, and compares
 *    its « Score » line with ours on its ortho board. Its weights are those of
 *    the config it wrote on its first run (--oxeylyzer-config, by default
 *    beside the data folder).
 * 3. genkey (--genkey=<exe> --genkey-data=<its source folder>): `genkey load`
 *    on each of our texts, then `genkey rank`, in a temporary copy of its
 *    layouts, against our scorer on the same layout files (those whose finger
 *    matrix is genkey's column fingering).
 * 4. keygen (--keygen=<exe> --keygen-data=<its source folder>): `keygen
 *    run-ref` for its built-in layouts (read from its src/layout.rs), and
 *    `keygen refine` on a layout file written from each of a few library
 *    layouts, its first printed score read and the process then stopped. The
 *    texts go in ASCII (keygen reads nothing else), any other character as #.
 * 5. carpalx (--perl=<exe> --carpalx-data=<its source folder>
 *    [--carpalx-perl5lib=<dirs>]): `carpalx -action
 *    loadkeyboard,loadtriads,reporteffort` with its own carpalx.conf, on each
 *    text and each of a few of its keyboard files fingered as our model. It
 *    needs Config::General, Math::VecStat and Set::IntSpan, and loads GD,
 *    which only its drawing uses (an empty GD.pm on the library path does).
 * 6. Keyboard Layout Optimizer (--klo=<its evaluate exe> --klo-data=<its source
 *    folder>): each of a few library layouts written into the base layout of
 *    its config/keyboard/standard_qwerty_iso.yml (base and Shift: the file
 *    has no AltGr), `evaluate --corpus <text> --json` with the layout string
 *    that keeps it, against our scorer on the same two layers.
 * 7. cmini and a200 (--python=<exe> with --cmini-data=<its folder> or
 *    --a200-data=<its python/apps/a200 folder>): our small Python runners call
 *    their analyzers on the corpus each builds from a text (cmini's
 *    scripts/data.py rule; a200's gendata word-list model), on their own
 *    layout files fingered as our model, statistic by statistic.
 * 8. Cyanophage optimiser (--cyanophage=<folder with its optimiser.js,
 *    worker.js and, optionally, words-english.json>): its own corpus builder,
 *    worker and score sum, read from those files and run in a vm context on
 *    the word list of each text (and on its own English list), against our
 *    scorer on the same layouts; a second pass leaves out the bigrams with a
 *    character the layout lacks, which its worker miscounts.
 * 9. keycraft (--keycraft=<exe> --keycraft-data=<its source folder>): `keycraft
 *    rank` (CSV, 2 decimals) on every built-in corpus, in a temporary copy of
 *    its data folder: a text corpus as the text the codegen counts, a word
 *    list or a count table as its corpus file of the same tables. On its own
 *    layouts that our boards hold, and on library layouts written as its files
 *    (named « _ »… so that its scorer leaves them out of the statistics),
 *    against our scorer on the shipped tables and statistics, per corpus kind.
 * 10. Every tool that prints sub-scores is compared metric by metric too.
 * 11. Exit status: 0 when every comparison ran, 1 when a download, a run or a
 *    parse failed. The gaps are reported, not judged: the fidelity of each
 *    analyzer is recorded in {analyzer}/docs/analyser-scores.md.
 *
 * Usage:
 *   node <this file> [--analyser=<id>] [--verbose]
 *        [--oxeylyzer=<exe> --oxeylyzer-data=<dir> [--oxeylyzer-config=<file>]]
 *        [--genkey=<exe> --genkey-data=<dir>] [--keygen=<exe> --keygen-data=<dir>]
 *        [--perl=<exe> --carpalx-data=<dir> [--carpalx-perl5lib=<dirs>]]
 *        [--klo=<exe> --klo-data=<dir>]
 *        [--python=<exe> [--cmini-data=<dir>] [--a200-data=<dir>]]
 *        [--cyanophage=<dir>] [--keycraft=<exe> --keycraft-data=<dir>]
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const vm = require('vm');
const https = require('https');
const { spawn, spawnSync } = require('child_process');
const { REPO_ROOT, shared } = require('../../lib/paths.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');
const { escapeRegExp } = require('../../lib/text/text-escape.cjs');

const UI = shared('ui', 'layout_analysis');
const SCRIPTS = ['_generated/analysis_data.js', 'analysis_engine.js', 'analyser_scores.js'];
const KLANEXT_REFERENCE = path.join(__dirname, 'klanext-reference.json');
const KLANEXT_CORPUS_URL = 'https://klanext.keyboard-design.com/corpus/';
const DOWNLOAD_TIMEOUT_MS = 30000;
// Oxeylyzer's layouts that our library holds with the same 3 × 10 letter block.
const OXEYLYZER_LAYOUTS = [
	'qwerty',
	'dvorak',
	'colemak',
	'colemak_dh',
	'workman',
	'mtgap30',
	'canary',
	'semimak',
	'engram',
	'norman',
	'qgmlwy',
	'sturdy',
	'isrt',
	'hands_down',
	'boo',
	'recurva',
	'whorf',
	'noctum'
];
// Our shippable texts Oxeylyzer reads as languages (the corpus register.json).
const OXEYLYZER_TEXTS = {
	alice: repoPaths.rel(
		'corpus.languages',
		'english',
		'original',
		'carroll_alice_in_wonderland.txt'
	),
	sherlock: repoPaths.rel(
		'corpus.languages',
		'english',
		'original',
		'doyle_adventures_of_sherlock_holmes.txt'
	),
	wikien: repoPaths.rel('corpus.languages', 'english', 'original', 'wikipedia_en_20_articles.txt'),
	pyrich: repoPaths.rel('corpus.common', 'code', 'rich_13.7.1.py.txt')
};
const OXEYLYZER_TIMEOUT_MS = 600000;
// The REPL's `analyze` lines (its label) and the part of our scorer each is.
const OXEYLYZER_PARTS = {
	Sfb: 'sfb_pct',
	'Finger Speed': 'finger_speed',
	Stretches: 'stretches',
	Inrolls: 'inrolls',
	Outrolls: 'outrolls',
	Onehands: 'onehands',
	Alternates: 'alternates',
	'Alternates (sfs)': 'alternates_sfs',
	Redirects: 'redirects',
	'Redirects Sfs': 'redirects_sfs',
	'Bad Redirects': 'bad_redirects',
	'Bad Redirects Sfs': 'bad_redirects_sfs'
};
// genkey: the same texts and a French one (its filter keeps a-z and a few signs).
const GENKEY_TEXTS = Object.assign({}, OXEYLYZER_TEXTS, {
	germinal: repoPaths.rel('corpus.languages', 'french', 'original', 'zola_germinal.txt')
});
// keygen: library layouts fed to it as layout files (refine prints their score first).
const KEYGEN_LIBRARY = [
	'qwerty',
	'azerty',
	'dvorak',
	'colemak',
	'workman',
	'bepo',
	'ergopti',
	'xpert',
	'engram',
	'canary'
];
const KEYGEN_TIMEOUT_MS = 120000;
// carpalx: its keyboard files fingered as our model (etc/keyboards/<id>.conf).
const CARPALX_KEYBOARDS = [
	'qwerty',
	'dvorak',
	'colemak',
	'workman',
	'qgmlwy',
	'norman',
	'klausler',
	'arensito',
	'tnwmlc',
	'qwkrfy'
];
// Keyboard Layout Optimizer: library layouts written into its QWERTY ISO file.
const KLO_LIBRARY = [
	'qwerty',
	'azerty',
	'qwertz',
	'dvorak',
	'colemak',
	'workman',
	'canary',
	'ergopti',
	'ergol',
	'bepo'
];
// cmini's and a200's layout files fingered as our model.
const AKL_CMINI = [
	'qwerty',
	'dvorak',
	'colemak',
	'colemak-dh',
	'workman',
	'sturdy',
	'graphite',
	'semimak',
	'isrt',
	'mtgap',
	'halmak',
	'norman',
	'qgmlwy'
];
const AKL_A200 = [
	'Qwerty',
	'Arensito',
	'Capewell',
	'Mtgap',
	'Engram',
	'Beakl-15',
	'Rolll',
	'Pine',
	'Heart',
	'Ctgap'
];

const args = process.argv.slice(2);
const option = (name) => {
	const found = args.find((a) => a.startsWith(`--${name}=`));
	return found ? found.slice(name.length + 3) : null;
};
const verbose = args.includes('--verbose');
const only = option('analyser');

// =====================================
// ======= 1/ The scorers and data =====
// =====================================

const sandbox = {};
vm.createContext(sandbox);
for (const file of SCRIPTS)
	vm.runInContext(fs.readFileSync(path.join(UI, file), 'utf8'), sandbox, { filename: file });
const E = vm.runInContext('LAYOUT_ANALYSIS', sandbox);
const S = vm.runInContext('LAYOUT_ANALYSER_SCORES', sandbox);
const MODELS = vm.runInContext('LAYOUT_ANALYSIS_DATA', sandbox).analysers;

/**
 * A text's tables as a shipped text corpus carries them: its n-grams and the
 * counts only the text gives some analysers (genkey's and Oxeylyzer's
 * skipgrams of every gap).
 * @param {string} text - The corpus text.
 * @returns {object} ngramsFromText() output with its `analysers` counts.
 */
function textNgrams(text) {
	return Object.assign(E.ngramsFromText(text), { analysers: S.textTables(text) });
}
const library = new Map(E.libraryLayouts().map((layout) => [layout.id, layout]));

/** One library layout, or an error naming it. */
function libraryLayout(id) {
	const layout = library.get(id);
	if (!layout) throw new Error(`no library layout ${id}`);
	return layout;
}

/** A UTF-8 text over HTTPS, following redirects. */
function download(url) {
	return new Promise((resolve, reject) => {
		const request = https.get(url, { timeout: DOWNLOAD_TIMEOUT_MS }, (response) => {
			if (response.statusCode >= 300 && response.statusCode < 400 && response.headers.location) {
				response.resume();
				download(new URL(response.headers.location, url).href).then(resolve, reject);
				return;
			}
			if (response.statusCode !== 200) {
				response.resume();
				reject(new Error(`${url}: HTTP ${response.statusCode}`));
				return;
			}
			const chunks = [];
			response.on('data', (chunk) => chunks.push(chunk));
			response.on('end', () => resolve(Buffer.concat(chunks).toString('utf8')));
		});
		request.on('timeout', () => request.destroy(new Error(`${url}: timed out`)));
		request.on('error', reject);
	});
}

/** Mean and largest of a list of gaps, as « mean |gap| … max … ». */
function summary(values, digits, unit) {
	const abs = values.map(Math.abs);
	const mean = abs.reduce((sum, v) => sum + v, 0) / abs.length;
	return `mean |gap| ${mean.toFixed(digits)}${unit}, max ${Math.max(...abs).toFixed(digits)}${unit}`;
}

/**
 * Records one sub-score's gap, ours minus the tool's, in its own unit.
 * @param {object} gaps - {metric: [gap]}, filled in place.
 */
function addGap(gaps, metric, ours, theirs) {
	if (!Number.isFinite(ours) || !Number.isFinite(theirs))
		throw new Error(`${metric}: not a number (ours ${ours}, theirs ${theirs})`);
	(gaps[metric] = gaps[metric] || []).push(ours - theirs);
}

/** Prints the mean and largest gap of every sub-score, one line each. */
function printMetricGaps(name, gaps, digits) {
	console.log(`${name}, per metric (ours − theirs, in the tool's unit):`);
	for (const [metric, values] of Object.entries(gaps))
		console.log(`  ${metric.padEnd(24)} ${values.length} points, ${summary(values, digits, '')}`);
}

// =========================
// ======= 2/ KLAnext ======
// =========================

/** Our library layout with the keys KLAnext's own layout file places elsewhere. */
function asKlanextDefines(layout, moves) {
	const copy = JSON.parse(JSON.stringify(layout));
	for (const [, , char] of moves)
		if (char !== null)
			for (const row of Object.values(copy.rows))
				for (let k = 0; k < row.length; k++) if (row[k] === char) row[k] = null;
	for (const [code, layer, char] of moves) copy.rows[code][layer] = char;
	return copy;
}

async function verifyKlanext() {
	const reference = JSON.parse(fs.readFileSync(KLANEXT_REFERENCE, 'utf8'));
	const columns = reference.columns;
	const gaps = { library: [], defined: [] };
	const perColumn = { library: {}, defined: {} };
	const relative = [];
	for (const [preset, rows] of Object.entries(reference.presets)) {
		const text = await download(`${KLANEXT_CORPUS_URL}${encodeURIComponent(preset)}.txt`);
		const tables = E.prepareNgrams(E.ngramsFromText(text));
		for (const [id, published] of Object.entries(rows)) {
			const layout = libraryLayout(id);
			const variants = {
				library: layout,
				defined: asKlanextDefines(layout, reference.definitions[id] || [])
			};
			const line = [];
			for (const [kind, scored] of Object.entries(variants)) {
				const result = S.score('klanext', scored, tables, { keyboard: 'ansi' });
				const ours = [result.value, ...columns.slice(1).map((c) => result.parts[c])];
				ours.forEach((v, k) => gaps[kind].push(v - published[k]));
				ours.forEach((v, k) => addGap(perColumn[kind], columns[k], v, published[k]));
				if (kind === 'library') relative.push((100 * (ours[0] - published[0])) / published[0]);
				line.push(`${kind} ${ours.map((v) => v.toFixed(2)).join(' ')}`);
			}
			if (verbose)
				console.log(
					`  ${preset.padEnd(22)} ${id.padEnd(16)} KLAnext ${published.join(' ')} | ${line.join(' | ')}`
				);
		}
	}
	const points = relative.length;
	console.log(`KLAnext: ${points} points (${Object.keys(reference.presets).length} presets)`);
	console.log(`  library layouts, overall: ${summary(relative, 3, ' %')}`);
	console.log(`  library layouts, every column: ${summary(gaps.library, 3, '')}`);
	console.log(`  KLAnext's layout definitions, every column: ${summary(gaps.defined, 4, '')}`);
	printMetricGaps('KLAnext, its layout definitions', perColumn.defined, 4);
	printMetricGaps('KLAnext, our library layouts', perColumn.library, 3);
}

// ===========================
// ======= 3/ Oxeylyzer ======
// ===========================

/** The folder Oxeylyzer keeps its layouts and texts in, below its own root. */
const OXEYLYZER_DATA = 'static';

function verifyOxeylyzer(exe, data, configFile) {
	if (!fs.existsSync(configFile)) throw new Error(`no Oxeylyzer config at ${configFile}`);
	if (!fs.existsSync(exe)) throw new Error(`no Oxeylyzer executable at ${exe}`);
	if (!fs.existsSync(path.join(data, OXEYLYZER_DATA, 'layouts')))
		throw new Error(
			`${data} is not Oxeylyzer's data folder (no ${path.posix.join(OXEYLYZER_DATA, 'layouts')})`
		);
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'oxeylyzer-'));
	try {
		fs.cpSync(data, root, { recursive: true });
		const configs = path.join(root, OXEYLYZER_DATA, 'corpus_configs', 'provided');
		for (const [id, file] of Object.entries(OXEYLYZER_TEXTS)) {
			const dir = path.join(root, OXEYLYZER_DATA, 'text', id);
			fs.mkdirSync(dir, { recursive: true });
			fs.copyFileSync(path.join(REPO_ROOT, file), path.join(dir, `${id}.txt`));
			fs.writeFileSync(
				path.join(configs, `${id}.toml`),
				`sources = [ "../../text/${id}" ]\n\ninherits = [ "./default.toml" ]\n`
			);
		}
		// The config it wrote on its first run (its default weights), its paths
		// pointed at the copy: its English layouts, our texts' language data.
		const toml = (p) => JSON.stringify(p.split(path.sep).join('/'));
		const paths = {
			corpus: path.join(root, OXEYLYZER_DATA, 'language_data', 'english.json'),
			layouts: path.join(root, OXEYLYZER_DATA, 'layouts', 'english', '*.dof'),
			corpus_configs: path.join(root, OXEYLYZER_DATA, 'corpus_configs', '**', '*.toml')
		};
		let config = fs.readFileSync(configFile, 'utf8');
		for (const [key, value] of Object.entries(paths)) {
			const line = new RegExp(`^${key} = .*$`, 'm');
			if (!line.test(config)) throw new Error(`${configFile} has no ${key} line`);
			config = config.replace(line, `${key} = ${toml(value)}`);
		}
		fs.writeFileSync(path.join(root, 'config.toml'), config);
		const gaps = [];
		const metricGaps = {};
		for (const [id, file] of Object.entries(OXEYLYZER_TEXTS)) {
			const input = [
				`load ${id}`,
				`language ${id}`,
				...OXEYLYZER_LAYOUTS.map((l) => `analyze ${l}`),
				'quit',
				''
			].join('\n');
			const run = spawnSync(exe, [], {
				input,
				env: Object.assign({}, process.env, { OXEYLYZER_DATA_DIR: root }),
				encoding: 'utf8',
				timeout: OXEYLYZER_TIMEOUT_MS,
				maxBuffer: 1 << 26
			});
			// eslint-disable-next-line no-control-regex
			const out = `${run.stdout}${run.stderr}`.replace(/\x1b\[[0-9;]*m/g, '');
			const scores = Array.from(out.matchAll(/^Score: (-?[0-9.]+)/gm), (m) => Number(m[1]));
			if (run.status !== 0 || scores.length !== OXEYLYZER_LAYOUTS.length)
				throw new Error(
					`Oxeylyzer on ${id}: ${scores.length} scores, exit ${run.status}
${out.slice(-600)}`
				);
			// Each layout's block of statistics ends with its Score line.
			const blocks = out.split(/^Score: .*$/m).slice(0, OXEYLYZER_LAYOUTS.length);
			const tables = E.prepareNgrams(
				textNgrams(fs.readFileSync(path.join(REPO_ROOT, file), 'utf8'))
			);
			const line = OXEYLYZER_LAYOUTS.map((layout, k) => {
				const ours = S.score('oxeylyzer', libraryLayout(layout), tables, { keyboard: 'ortho' });
				gaps.push(ours.value - scores[k]);
				addGap(metricGaps, 'score', ours.value, scores[k]);
				for (const [label, part] of Object.entries(OXEYLYZER_PARTS)) {
					const m = new RegExp(`^${escapeRegExp(label)}:\\s+(-?[0-9.]+)%?\\s*$`, 'm').exec(
						blocks[k]
					);
					if (!m) throw new Error(`Oxeylyzer on ${id}, ${layout}: no « ${label} » line`);
					addGap(metricGaps, part, ours.parts[part], Number(m[1]));
					if (verbose)
						console.log(`    ${id} ${layout} ${part} ${m[1]}/${ours.parts[part].toFixed(4)}`);
				}
				return `${layout} ${scores[k]}/${ours.value.toFixed(3)}`;
			});
			if (verbose) console.log(`  ${id.padEnd(9)} ${line.join('  ')}`);
		}
		console.log(`Oxeylyzer: ${gaps.length} points, Score ${summary(gaps, 4, '')}`);
		printMetricGaps('Oxeylyzer', metricGaps, 4);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

// ========================
// ======= 4/ genkey ======
// ========================

/**
 * One of genkey's layout files as a library layout: its three rows on the
 * keys of our genkey model (ANSI rows), base layer only. Its finger matrix
 * must be genkey's column fingering, the one our scorer applies.
 */
function genkeyLayout(file) {
	const rowsOf = MODELS.genkey.model.rows_ansi;
	const columns = MODELS.genkey.model.column_fingers;
	const lines = fs.readFileSync(file, 'utf8').split('\n');
	const rows = {};
	lines.slice(1, 4).forEach((line, r) => {
		line
			.trim()
			.split(/\s+/)
			.filter(Boolean)
			.forEach((char, col) => {
				if (rowsOf[r][col]) rows[rowsOf[r][col]] = [char.toLowerCase(), null, null, null];
			});
	});
	const standard = lines.slice(4, 7).every((line, r) =>
		line
			.trim()
			.split(/\s+/)
			.filter(Boolean)
			.every((finger, col) => Number(finger) === columns[Math.min(col, columns.length - 1)])
	);
	const keys = lines.slice(1, 4).map((l) => l.trim().split(/\s+/).filter(Boolean).length);
	const fingers = lines.slice(4, 7).map((l) => l.trim().split(/\s+/).filter(Boolean).length);
	const name = lines[0].trim();
	return {
		layout: { id: name, name, rows, fingering: 'standard' },
		usable: standard && keys.every((n, r) => n === fingers[r])
	};
}

/**
 * genkey's `analyze` statistics of one layout against our parts: its weighted
 * finger speed per finger (2 decimals), index use, SFB and LSB shares.
 */
function genkeyParts(out, parts, gaps) {
	// eslint-disable-next-line no-control-regex
	const text = out.replace(/\x1b\[[0-9;]*m/g, '');
	const speeds = /^Finger Speed \(weighted\): \[([^\]]*)\]/m.exec(text);
	const index = /^Index Usage: ([0-9.]+)% ([0-9.]+)%/m.exec(text);
	const sfb = /^SFBs: ([0-9.]+)%/m.exec(text);
	const lsb = /^LSBs: ([0-9.]+)%/m.exec(text);
	if (!speeds || !index || !sfb || !lsb)
		throw new Error(`genkey analyze: unexpected output\n${text.slice(0, 400)}`);
	const values = speeds[1].trim().split(/\s+/).map(Number);
	MODELS.genkey.model.finger_ids.forEach((id, f) =>
		addGap(gaps, `finger_speed_${id}`, parts[`finger_speed_${id}`], values[f])
	);
	addGap(gaps, 'index_left_pct', parts.index_left_pct, Number(index[1]));
	addGap(gaps, 'index_right_pct', parts.index_right_pct, Number(index[2]));
	addGap(gaps, 'sfb_pct', parts.sfb_pct, Number(sfb[1]));
	addGap(gaps, 'lsb_pct', parts.lsb_pct, Number(lsb[1]));
}

function verifyGenkey(exe, data) {
	if (!fs.existsSync(exe)) throw new Error(`no genkey executable at ${exe}`);
	for (const needed of ['config.toml', 'layouts', path.join('corpora', 'shai-iweb.json')])
		if (!fs.existsSync(path.join(data, needed)))
			throw new Error(`${data} is not genkey's folder (no ${needed})`);
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'genkey-'));
	try {
		fs.cpSync(path.join(data, 'layouts'), path.join(root, 'layouts'), { recursive: true });
		fs.mkdirSync(path.join(root, 'corpora'));
		fs.copyFileSync(
			path.join(data, 'corpora', 'shai-iweb.json'),
			path.join(root, 'corpora', 'shai-iweb.json')
		);
		const config = fs.readFileSync(path.join(data, 'config.toml'), 'utf8');
		if (!/^Corpus = .*$/m.test(config)) throw new Error('genkey config.toml has no Corpus line');
		const withCorpus = (name) => config.replace(/^Corpus = .*$/m, `Corpus = "${name}"`);
		const run = (argv) => {
			const result = spawnSync(exe, argv, { cwd: root, encoding: 'utf8', maxBuffer: 1 << 26 });
			if (result.status !== 0)
				throw new Error(`genkey ${argv.join(' ')}: exit ${result.status}\n${result.stderr}`);
			return result.stdout;
		};
		const files = fs
			.readdirSync(path.join(data, 'layouts'))
			.filter((f) => !f.startsWith('_'))
			.map((f) => Object.assign({ file: f }, genkeyLayout(path.join(data, 'layouts', f))))
			.filter((l) => l.usable);
		const gaps = [];
		const metricGaps = {};
		for (const [id, file] of Object.entries(GENKEY_TEXTS)) {
			// `load` needs a valid config (an existing corpus) before it writes the new one.
			fs.writeFileSync(path.join(root, 'config.toml'), withCorpus('shai-iweb'));
			fs.copyFileSync(path.join(REPO_ROOT, file), path.join(root, `${id}.txt`));
			run(['load', `${id}.txt`]);
			fs.writeFileSync(path.join(root, 'config.toml'), withCorpus(id));
			const theirs = new Map();
			for (const m of run(['rank']).matchAll(/^(.*?)\s+(-?[0-9.]+)\s*$/gm))
				theirs.set(m[1].trim(), Number(m[2]));
			const tables = E.prepareNgrams(
				textNgrams(fs.readFileSync(path.join(REPO_ROOT, file), 'utf8'))
			);
			const line = [];
			for (const { layout } of files) {
				const published = theirs.get(layout.name);
				if (published === undefined)
					throw new Error(`genkey on ${id}: no score for ${layout.name}`);
				const result = S.score('genkey', layout, tables, { keyboard: 'ansi' });
				const ours = result.value;
				gaps.push((100 * (ours - published)) / published);
				addGap(metricGaps, 'score', ours, published);
				// It finds a layout by its name, the file's first line.
				genkeyParts(run(['analyze', layout.name]), result.parts, metricGaps);
				line.push(`${layout.name} ${published}/${ours.toFixed(3)}`);
			}
			if (verbose) console.log(`  ${id.padEnd(9)} ${line.join('  ')}`);
		}
		console.log(
			`genkey: ${gaps.length} points (${files.length} of its layouts), Score ${summary(gaps, 3, ' %')}`
		);
		printMetricGaps('genkey', metricGaps, 4);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

// ========================
// ======= 5/ keygen ======
// ========================

/**
 * keygen's built-in layouts (its `layout.rs`, read at run time) as library
 * layouts on the keys of our keygen model: {NAME: layout}, without those that
 * put a character on the left thumb, a key our model does not have.
 */
function keygenBuiltins(source) {
	const codes = MODELS.keygen.model.pos_to_code;
	const text = fs.readFileSync(source, 'utf8');
	const layouts = {};
	const pattern =
		/pub static (\w+)_LAYOUT: Layout = Layout\(\s*Layer\(KeyMap\(\[([^\]]*)\]\)\),\s*Layer\(KeyMap\(\[([^\]]*)\]\)\)\);/g;
	const escapes = { "\\'": "'", '\\0': '\0', '\\\\': '\\' };
	const chars = (list) =>
		Array.from(list.matchAll(/'(\\.|[^'\\])'/g), (m) => escapes[m[1]] || m[1]);
	for (const m of text.matchAll(pattern)) {
		const [base, shift] = [chars(m[2]), chars(m[3])];
		if (base.length !== codes.length || shift.length !== codes.length)
			throw new Error(`keygen ${m[1]}: ${base.length} keys, expected ${codes.length}`);
		if (base[32] !== '\0') continue;
		const rows = {};
		codes.forEach((code, p) => {
			if (code) rows[code] = [base[p], shift[p], null, null].map((c) => (c === '\0' ? null : c));
		});
		layouts[m[1]] = { id: m[1], name: m[1], rows, fingering: 'standard' };
	}
	if (Object.keys(layouts).length === 0) throw new Error(`no keygen layout in ${source}`);
	return layouts;
}

/**
 * A library layout as a keygen layout file (Layout::from_string: per layer,
 * three rows of 5 + 6, 5 + 6 and 5 + 5 keys and the two thumb keys, the
 * Shift layer 40 characters after the base one); NUL stands for no key.
 */
function keygenLayoutFile(layout) {
	const codes = MODELS.keygen.model.pos_to_code;
	const layer = (l) => {
		const c = codes.map((code) => {
			const cell = code && layout.rows[code] ? layout.rows[code][l] : null;
			return typeof cell === 'string' && Array.from(cell).length === 1 ? cell : '\0';
		});
		const row = (from, left, right) =>
			`${c.slice(from, from + left).join('')} ${c.slice(from + left, from + left + right).join('')}`;
		return `${row(0, 5, 6)}\n${row(11, 5, 6)}\n${row(22, 5, 5)}${c[32]}${c[33]}\n`;
	};
	return layer(0) + layer(1);
}

/** keygen's first « total: …; scaled: … » line, the process killed once read. */
function keygenFirstScore(exe, argv) {
	return new Promise((resolve, reject) => {
		const child = spawn(exe, argv);
		let out = '';
		const timer = setTimeout(() => {
			child.kill();
			reject(new Error(`keygen ${argv.join(' ')}: no score in ${KEYGEN_TIMEOUT_MS} ms`));
		}, KEYGEN_TIMEOUT_MS);
		child.stdout.on('data', (chunk) => {
			out += chunk;
			const m = /total: [0-9.e+-]+; scaled: (-?[0-9.e+-]+)/.exec(out);
			if (!m) return;
			clearTimeout(timer);
			child.kill();
			resolve(Number(m[1]));
		});
		child.on('error', reject);
		child.on('exit', (code) => {
			if (!/scaled:/.test(out)) {
				clearTimeout(timer);
				reject(new Error(`keygen ${argv.join(' ')}: exit ${code} without a score`));
			}
		});
	});
}

async function verifyKeygen(exe, data) {
	if (!fs.existsSync(exe)) throw new Error(`no keygen executable at ${exe}`);
	const builtins = keygenBuiltins(path.join(data, 'src', 'layout.rs'));
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'keygen-'));
	try {
		const gaps = { builtin: [], library: [] };
		for (const [id, file] of Object.entries(GENKEY_TEXTS)) {
			// keygen slices its text by character index as if it were bytes: it
			// reads ASCII only. A non-ASCII character becomes « # », outside its
			// character set, so its run is cut there as keygen means to.
			const text = fs.readFileSync(path.join(REPO_ROOT, file), 'utf8').replace(/\P{ASCII}/gu, '#');
			const corpus = path.join(root, `${id}.txt`);
			fs.writeFileSync(corpus, text);
			const tables = E.prepareNgrams(E.ngramsFromText(text));
			const line = [];
			const run = spawnSync(exe, ['run-ref', corpus], { encoding: 'utf8', maxBuffer: 1 << 26 });
			if (run.status !== 0) throw new Error(`keygen run-ref on ${id}: exit ${run.status}`);
			for (const m of run.stdout.matchAll(/Reference: (\w+)[\s\S]*?scaled: (-?[0-9.e+-]+)/g)) {
				if (!builtins[m[1]]) continue;
				const ours = S.score('keygen', builtins[m[1]], tables, { keyboard: 'ansi' }).value;
				gaps.builtin.push((100 * (ours - Number(m[2]))) / Number(m[2]));
				line.push(`${m[1]} ${Number(m[2]).toFixed(4)}/${ours.toFixed(4)}`);
			}
			for (const layoutId of KEYGEN_LIBRARY) {
				const layout = libraryLayout(layoutId);
				const file = path.join(root, `${layoutId}.layout`);
				fs.writeFileSync(file, keygenLayoutFile(layout));
				const theirs = await keygenFirstScore(exe, ['refine', corpus, file]);
				const ours = S.score('keygen', layout, tables, { keyboard: 'ansi' }).value;
				gaps.library.push((100 * (ours - theirs)) / theirs);
				line.push(`${layoutId} ${theirs.toFixed(4)}/${ours.toFixed(4)}`);
			}
			if (verbose) console.log(`  ${id.padEnd(9)} ${line.join('  ')}`);
		}
		console.log(
			`keygen: its ${Object.keys(builtins).length} layouts, ${gaps.builtin.length} points, ${summary(gaps.builtin, 3, ' %')}`
		);
		console.log(
			`keygen: ${KEYGEN_LIBRARY.length} library layouts, ${gaps.library.length} points, ${summary(gaps.library, 3, ' %')}`
		);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

// =========================
// ======= 6/ carpalx ======
// =========================

/**
 * carpalx's keyboard files (etc/keyboards/*.conf) as library layouts on the
 * rows of our carpalx model, keeping those whose fingers are the model's.
 */
function carpalxKeyboards(dir) {
	const model = MODELS.carpalx.model;
	const keyboards = {};
	for (const file of fs.readdirSync(dir).filter((f) => f.endsWith('.conf'))) {
		const text = fs.readFileSync(path.join(dir, file), 'utf8').split('\r').join('');
		const rows = {};
		let same = true;
		const blocks = Array.from(
			text.matchAll(/<row (\d)>\s*keys\s*=\s*(.*)\n\s*fingers\s*=\s*(.*)\n/g)
		);
		for (const [, index, keyList, fingerList] of blocks) {
			const r = Number(index) - 1;
			const keys = keyList.trim().split(/\s+/);
			const fingers = fingerList.trim().split(/\s+/).map(Number);
			if (!model.rows_to_code[r] || keys.length !== model.rows_to_code[r].length) same = false;
			if (!same) break;
			keys.forEach((key, col) => {
				if (fingers[col] !== model.finger[r][col]) same = false;
				const chars = Array.from(key.replace(/\\(.)/g, '$1'));
				const letter = /^[a-z]$/i.test(chars[0]);
				rows[model.rows_to_code[r][col]] = letter
					? [chars[0].toLowerCase(), chars[0].toUpperCase(), null, null]
					: [chars[0], chars[1] || null, null, null];
			});
		}
		if (same && blocks.length === model.rows_to_code.length)
			keyboards[file.replace(/\.conf$/, '')] = {
				id: file,
				name: file,
				rows,
				fingering: 'standard'
			};
	}
	return keyboards;
}

function verifyCarpalx(perl, data) {
	if (!fs.existsSync(perl)) throw new Error(`no Perl at ${perl}`);
	if (!fs.existsSync(path.join(data, 'bin', 'carpalx')))
		throw new Error(`${data} is not carpalx's folder (no bin/carpalx)`);
	const keyboards = carpalxKeyboards(path.join(data, 'etc', 'keyboards'));
	const chosen = CARPALX_KEYBOARDS.filter((id) => keyboards[id]);
	if (chosen.length === 0) throw new Error('none of the carpalx keyboards has our fingering');
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'carpalx-'));
	try {
		const env = Object.assign({}, process.env);
		const lib = option('carpalx-perl5lib');
		if (lib) env.PERL5LIB = env.PERL5LIB ? `${lib}${path.delimiter}${env.PERL5LIB}` : lib;
		const gaps = [];
		const metricGaps = {};
		for (const [id, file] of Object.entries(GENKEY_TEXTS)) {
			// carpalx caches a corpus's triads beside it: a fresh file per text.
			const corpus = path.join(root, `${id}.txt`);
			fs.copyFileSync(path.join(REPO_ROOT, file), corpus);
			const tables = E.prepareNgrams(E.ngramsFromText(fs.readFileSync(corpus, 'utf8')));
			const line = [];
			for (const keyboard of chosen) {
				const run = spawnSync(
					perl,
					[
						path.join(data, 'bin', 'carpalx'),
						'-configfile',
						path.join(data, 'etc', 'carpalx.conf'),
						'-action',
						'loadkeyboard,loadtriads,reporteffort,quit',
						'-corpus',
						corpus,
						'-keyboard_input',
						path.join(data, 'etc', 'keyboards', `${keyboard}.conf`)
					],
					{ env, encoding: 'utf8', maxBuffer: 1 << 26 }
				);
				const m = /#data effort_all=>\[([0-9.]+)/.exec(run.stdout);
				if (run.status !== 0 || !m)
					throw new Error(
						`carpalx on ${id} with ${keyboard}: exit ${run.status}\n${run.stderr.slice(-400)}`
					);
				const theirs = Number(m[1]);
				const result = S.score('carpalx', keyboards[keyboard], tables, { keyboard: 'ansi' });
				const ours = result.value;
				gaps.push((100 * (ours - theirs)) / theirs);
				addGap(metricGaps, 'score', ours, theirs);
				for (const part of ['base', 'penalty', 'path']) {
					const p = new RegExp(`#data effort_${part}=>\\[([0-9.]+)`).exec(run.stdout);
					if (!p) throw new Error(`carpalx on ${id} with ${keyboard}: no effort_${part}`);
					addGap(metricGaps, part, result.parts[part], Number(p[1]));
				}
				line.push(`${keyboard} ${theirs}/${ours.toFixed(3)}`);
			}
			if (verbose) console.log(`  ${id.padEnd(9)} ${line.join('  ')}`);
		}
		console.log(
			`carpalx: ${gaps.length} points (${chosen.length} of its keyboards), ${summary(gaps, 3, ' %')}`
		);
		printMetricGaps('carpalx', metricGaps, 4);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

// ===========================================
// ======= 7/ Keyboard Layout Optimizer ======
// ===========================================

// Our keys on the rows of its standard_qwerty_iso.yml base_layout, in its
// order (null: a key of its own, kept: Backspace, Tab, Caps Lock, Enter, the
// Shifts and the bottom row's modifiers), and the columns its layout string
// permutes (fixed_keys false) per row.
const KLO_ROWS = [
	[
		'Backquote',
		'Digit1',
		'Digit2',
		'Digit3',
		'Digit4',
		'Digit5',
		'Digit6',
		'Digit7',
		'Digit8',
		'Digit9',
		'Digit0',
		'Minus',
		'Equal',
		null
	],
	[
		null,
		'KeyQ',
		'KeyW',
		'KeyE',
		'KeyR',
		'KeyT',
		'KeyY',
		'KeyU',
		'KeyI',
		'KeyO',
		'KeyP',
		'BracketLeft',
		'BracketRight'
	],
	[
		null,
		'KeyA',
		'KeyS',
		'KeyD',
		'KeyF',
		'KeyG',
		'KeyH',
		'KeyJ',
		'KeyK',
		'KeyL',
		'Semicolon',
		'Quote',
		'Backslash',
		null
	],
	[
		null,
		'IntlBackslash',
		'KeyZ',
		'KeyX',
		'KeyC',
		'KeyV',
		'KeyB',
		'KeyN',
		'KeyM',
		'Comma',
		'Period',
		'Slash',
		null
	],
	[null, null, null, 'Space', null, null, null, null]
];
const KLO_FREE = [null, [1, 10], [1, 9], [2, 10], null];

/** A key's base and Shift characters, as its keyboard file can hold them. */
function kloCells(layout, code) {
	const row = layout.rows[code] || [];
	const cell = (c) => (typeof c === 'string' && Array.from(c).length === 1 ? c : null);
	// A Shift character on a key without a base one is left out: the tool
	// names a key by its base symbol.
	return cell(row[0]) === null ? [] : [cell(row[0]), cell(row[1])].filter((c) => c !== null);
}

/**
 * A library layout written into the tool's QWERTY ISO keyboard file (base and
 * Shift layers), and the layout string that keeps it as it is: the base
 * symbols of the keys it permutes. Null when a permuted key has no base
 * symbol (a dead key there).
 */
function kloKeyboard(template, layout) {
	const lines = template.split('\n');
	const start = lines.findIndex((l) => /^base_layout:/.test(l));
	if (start < 0) throw new Error('the keyboard file has no base_layout');
	const free = [];
	let row = -1;
	let col = 0;
	for (let i = start + 1; i < lines.length && !/^\S/.test(lines[i]); i++) {
		const m = /^(\s*)- (- )?(\[.*\])\s*$/.exec(lines[i]);
		if (!m) continue;
		if (m[2]) {
			row++;
			col = 0;
		} else col++;
		const code = KLO_ROWS[row] ? KLO_ROWS[row][col] : undefined;
		if (code === undefined && row !== 4) throw new Error(`base_layout row ${row} has a key ${col}`);
		if (!code) continue;
		const cells = kloCells(layout, code);
		lines[i] =
			`${m[1]}- ${m[2] || ''}[${(cells.length ? cells : ['']).map((c) => JSON.stringify(c)).join(', ')}]`;
		if (KLO_FREE[row] && col >= KLO_FREE[row][0] && col <= KLO_FREE[row][1]) {
			if (cells.length === 0 || cells[0] === ' ') return null;
			free.push(cells[0]);
		}
	}
	return { file: lines.join('\n'), layoutString: free.join('') };
}

/** The library layout as the keyboard file holds it: base and Shift only. */
function kloAsWritten(layout) {
	const rows = {};
	for (const code of Object.keys(layout.rows)) {
		const cells = kloCells(layout, code);
		rows[code] = [cells[0] || null, cells[1] || null, null, null];
	}
	return Object.assign({}, layout, { rows, dead: {}, command: {} });
}

function verifyKlo(exe, data) {
	if (!fs.existsSync(exe)) throw new Error(`no evaluate executable at ${exe}`);
	const templatePath = path.join(data, 'config', 'keyboard', 'standard_qwerty_iso.yml');
	if (!fs.existsSync(templatePath)) throw new Error(`${data} has no ${templatePath}`);
	const template = fs.readFileSync(templatePath, 'utf8').split('\r').join('');
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'klo-'));
	try {
		const gaps = [];
		const metricGaps = {};
		const unmatched = new Set();
		const skipped = new Set();
		for (const [id, file] of Object.entries(GENKEY_TEXTS)) {
			const text = fs.readFileSync(path.join(REPO_ROOT, file), 'utf8');
			const tables = E.prepareNgrams(E.ngramsFromText(text));
			const line = [];
			for (const layoutId of KLO_LIBRARY) {
				const layout = libraryLayout(layoutId);
				const keyboard = kloKeyboard(template, layout);
				if (!keyboard) {
					skipped.add(layoutId);
					continue;
				}
				const conf = path.join(root, `${layoutId}.yml`);
				fs.writeFileSync(conf, keyboard.file);
				const run = spawnSync(
					exe,
					['-l', conf, '--corpus', path.join(REPO_ROOT, file), '--json', keyboard.layoutString],
					{ cwd: data, encoding: 'utf8', maxBuffer: 1 << 28 }
				);
				if (run.status !== 0)
					throw new Error(
						`evaluate ${layoutId} on ${id}: exit ${run.status}\n${run.stderr.slice(-400)}`
					);
				const evaluation = JSON.parse(run.stdout)[0];
				const theirs = evaluation.total_cost;
				const result = S.score('dariogoetz', kloAsWritten(layout), tables, { keyboard: 'iso' });
				const ours = result.value;
				gaps.push((100 * (ours - theirs)) / theirs);
				addGap(metricGaps, 'score', ours, theirs);
				// Its metrics by name (« Finger Balance » is our finger_balance), weighted.
				const weighted = {};
				for (const group of evaluation.details.individual_results)
					for (const m of group.metric_costs) {
						const id = m.core.name.toLowerCase().replace(/[^a-z0-9]+/g, '_');
						weighted[id] = (weighted[id] || 0) + m.weighted_cost;
					}
				for (const [part, value] of Object.entries(result.parts)) {
					if (part === 'not_found_pct') continue;
					const name = Object.keys(weighted).find((k) => k === part || `oxey_${k}` === part);
					if (name === undefined) {
						unmatched.add(part);
						continue;
					}
					addGap(metricGaps, part, value, weighted[name]);
				}
				line.push(`${layoutId} ${theirs.toFixed(3)}/${ours.toFixed(3)}`);
			}
			if (verbose) console.log(`  ${id.padEnd(9)} ${line.join('  ')}`);
		}
		const note = skipped.size
			? ` (skipped, a dead key on a permuted key: ${[...skipped].join(', ')})`
			: '';
		console.log(
			`Keyboard Layout Optimizer: ${gaps.length} points, ${summary(gaps, 6, ' %')}${note}`
		);
		printMetricGaps('Keyboard Layout Optimizer', metricGaps, 9);
		if (unmatched.size)
			console.log(`  parts with no metric of its name: ${[...unmatched].join(', ')}`);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

// ================================
// ======= 8/ cmini and a200 ======
// ================================

// Our runner of cmini's analyzer (argv: cmini folder, text, layouts): the
// corpus as its scripts/data.py builds one, the statistics of `view`.
const CMINI_RUNNER = `
import json, os, sys
from collections import Counter
root, text, names = sys.argv[1], sys.argv[2], sys.argv[3].split(',')
os.chdir(root)
sys.path.insert(0, root)
from core.keyboard import Layout, Position
from util import analyzer
with open(text, encoding='utf-8') as f:
    flat = ' '.join(f.read().split())
def grams(n):
    windows = zip(*(flat[i:] for i in range(n)))
    return dict(Counter(''.join(w) for w in windows if ' ' not in w))
mono, bi, tri = grams(1), grams(2), grams(3)
out = {}
for name in names:
    with open(f'layouts/{name}.json', encoding='utf-8') as f:
        data = json.load(f)
    ll = Layout(data['name'], data['user'], data['board'], {k: Position(**v) for k, v in data['keys'].items()})
    stats = analyzer.trigrams(ll, tri)
    stats['sfb'] = analyzer.sfb_bigram(ll, bi)
    out[name] = {'stats': stats, 'use': analyzer.use(ll, mono), 'keys': data['keys']}
print(json.dumps(out))
`;
// Our runner of a200 (argv: its app folder, text, layouts): its data built by
// src/gendata.py from the text's words, its results in the AVG thumb mode.
const A200_RUNNER = `
import json, os, sys, tempfile
root, text, names = sys.argv[1], sys.argv[2], sys.argv[3].split(',')
os.chdir(root)
sys.path.insert(0, os.path.abspath('src'))
import analyzer, gendata, layout
with open(text, encoding='utf-8') as f:
    words = f.read().split()
with tempfile.NamedTemporaryFile('w', suffix='.json', delete=False, encoding='utf-8') as f:
    json.dump({'texts': words}, f)
try:
    data = {'1-grams': gendata.get_monograms(f.name), '3-grams': gendata.get_trigrams(f.name)}
finally:
    os.remove(f.name)
out = {'data': data, 'results': {}, 'layouts': {}}
for name in names:
    keys = layout.load_file(f'layouts/{name}')
    results = analyzer.get_results(keys, data, {'thumb-space': 'AVG'})
    # Its ratios are infinite without an outward roll: not JSON.
    out['results'][name] = {k: (None if v == float('inf') else v) for k, v in results.items()}
    out['layouts'][name] = {k: v for k, v in keys['keys'].items() if not v.get('template')}
print(json.dumps(out))
`;
// Their rows on our keys (row, column).
const AKL_ROWS = [
	MODELS.genkey.model.rows_ansi[0],
	MODELS.genkey.model.rows_ansi[1],
	MODELS.genkey.model.rows_ansi[2]
];
const AKL_FINGERS = { LP: 0, LR: 1, LM: 2, LI: 3, LT: 4, RT: 5, RI: 6, RM: 7, RR: 8, RP: 9 };

/** One of our Python runners' JSON output. */
function runPython(python, code, argv) {
	const run = spawnSync(python, ['-c', code, ...argv], { encoding: 'utf8', maxBuffer: 1 << 30 });
	if (run.status !== 0) throw new Error(`python: exit ${run.status}\n${run.stderr.slice(-600)}`);
	return JSON.parse(run.stdout);
}

/** The largest |gap| per statistic, as « name gap, … ». */
function largest(gaps) {
	return Object.entries(gaps)
		.map(([k, v]) => `${k} ${Math.max(...v.map(Math.abs)).toExponential(1)}`)
		.join(', ');
}

function verifyCmini(python, data) {
	const board = E.keyboard('ansi');
	const fingerOf = new Map(board.codes.map((c, k) => [c, board.finger[k]]));
	const names = {
		alternate: 'alternate',
		roll_in: 'roll-in',
		roll_out: 'roll-out',
		onehand_in: 'oneh-in',
		onehand_out: 'oneh-out',
		redirect: 'redirect',
		redirect_bad: 'bad-redirect',
		sfs_red: 'dsfb-red',
		sfs_alt: 'dsfb-alt',
		sft: 'sfT',
		sfr: 'sfR',
		unknown: 'unknown',
		sfb: 'sfb'
	};
	const gaps = {};
	let points = 0;
	const skipped = new Set();
	for (const file of Object.values(GENKEY_TEXTS)) {
		const text = path.join(REPO_ROOT, file);
		const results = runPython(python, CMINI_RUNNER, [data, text, AKL_CMINI.join(',')]);
		const tables = E.prepareNgrams(E.ngramsFromText(fs.readFileSync(text, 'utf8')));
		for (const [name, r] of Object.entries(results)) {
			// Its layout's keys on ours, kept when its fingers are our model's.
			const rows = {};
			const same = Object.entries(r.keys).every(([char, k]) => {
				const code = AKL_ROWS[k.row] && AKL_ROWS[k.row][k.col];
				if (!code || fingerOf.get(code) !== AKL_FINGERS[k.finger]) return false;
				rows[code] = [char, char.toUpperCase() !== char ? char.toUpperCase() : null, null, null];
				return true;
			});
			if (!same) {
				skipped.add(name);
				continue;
			}
			const layout = { id: name, name, rows, fingering: 'standard' };
			const parts = S.score('cmini', layout, tables, { keyboard: 'ansi' }).parts;
			for (const [ours, theirs] of Object.entries(names))
				(gaps[ours] = gaps[ours] || []).push(parts[ours] - 100 * r.stats[theirs]);
			(gaps.left_hand = gaps.left_hand || []).push(parts.left_hand - 100 * r.use.LH);
			points++;
		}
	}
	const note = skipped.size ? ` (not our fingering: ${[...skipped].join(', ')})` : '';
	console.log(`cmini: ${points} points, largest gap in points: ${largest(gaps)}${note}`);
}

/**
 * a200's layout keys on ours. a200 completes each layout with its template,
 * QWERTY's characters on QWERTY's fingers: those the file does not place go
 * on their QWERTY key when it is free, else on a free key of the same
 * finger. Returns the layout and the characters a library layout cannot
 * give a200's statistics for (the template's characters on the three rows,
 * which a200 leaves out of its row use, and those with no free key).
 */
function a200Layout(keys) {
	const board = E.keyboard('ansi');
	const fingerOf = new Map(board.codes.map((c, k) => [c, board.finger[k]]));
	const qwerty = libraryLayout('qwerty');
	const rowCodes = new Set(AKL_ROWS.flat());
	const rows = {};
	const fromFile = new Set();
	for (const [char, k] of Object.entries(keys)) {
		const code = AKL_ROWS[k.row] && AKL_ROWS[k.row][k.col];
		if (!code || fingerOf.get(code) !== AKL_FINGERS[k.finger]) return null;
		rows[code] = rows[code] || [null, null, null, null];
		rows[code][k.shift ? 1 : 0] = char;
		fromFile.add(code);
	}
	const left = new Set();
	const placed = new Set(Object.keys(keys));
	const pending = [];
	for (const code of board.codes)
		for (const layer of [0, 1]) {
			const char = qwerty.rows[code] && qwerty.rows[code][layer];
			if (typeof char !== 'string' || char === ' ' || placed.has(char)) continue;
			placed.add(char);
			if (fromFile.has(code)) pending.push([char, fingerOf.get(code)]);
			else {
				rows[code] = rows[code] || [null, null, null, null];
				rows[code][layer] = char;
				if (rowCodes.has(code)) left.add(char);
			}
		}
	const modifiers = new Set(['Space', 'ShiftLeft', 'ShiftRight', 'AltRight']);
	for (const [char, f] of pending) {
		const code = board.codes.find(
			(c) =>
				!modifiers.has(c) &&
				fingerOf.get(c) === f &&
				!fromFile.has(c) &&
				(!rows[c] || rows[c].slice(0, 2).includes(null))
		);
		left.add(char);
		if (!code) continue;
		rows[code] = rows[code] || [null, null, null, null];
		rows[code][rows[code][0] === null ? 0 : 1] = char;
	}
	rows.Space = [' ', null, null, null];
	return { rows, left };
}

function verifyA200(python, data) {
	const names = {
		alternate: 'alternate',
		roll_in: 'roll-in',
		roll_out: 'roll-out',
		oneh_in: 'oneh-in',
		oneh_out: 'oneh-out',
		redirect: 'redirect',
		sfb: 'sfb',
		dsfb_red: 'dsfb-red',
		dsfb_alt: 'dsfb-alt',
		sft: 'sfT',
		sfr: 'sfR',
		unknown: 'unknown',
		finger_lp: 'LP',
		finger_ri: 'RI',
		row_top: 'top',
		row_home: 'home'
	};
	// The characters no library layout can give a200's statistics for, from
	// its layout files alone, leave the texts first.
	const probe = runPython(python, A200_RUNNER, [data, __filename, AKL_A200.join(',')]);
	const left = new Set();
	const layouts = {};
	for (const name of AKL_A200) {
		const converted = a200Layout(probe.layouts[name]);
		if (!converted) throw new Error(`a200 ${name}: not our fingering`);
		converted.left.forEach((c) => left.add(c));
		layouts[name] = converted.rows;
	}
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'a200-'));
	try {
		const gaps = {};
		let points = 0;
		for (const [id, file] of Object.entries(GENKEY_TEXTS)) {
			const text = path.join(root, `${id}.txt`);
			const chars = Array.from(fs.readFileSync(path.join(REPO_ROOT, file), 'utf8'));
			fs.writeFileSync(text, chars.filter((c) => !left.has(c)).join(''));
			const out = runPython(python, A200_RUNNER, [data, text, AKL_A200.join(',')]);
			const tables = E.prepareNgrams({
				chars: out.data['1-grams'],
				bigrams: {},
				trigrams: out.data['3-grams']
			});
			for (const name of AKL_A200) {
				const layout = { id: name, name, rows: layouts[name], fingering: 'standard' };
				const parts = S.score('a200', layout, tables, { keyboard: 'ansi' }).parts;
				for (const [ours, theirs] of Object.entries(names))
					(gaps[ours] = gaps[ours] || []).push(parts[ours] - 100 * out.results[name][theirs]);
				points++;
			}
		}
		console.log(
			`a200: ${points} points on its own data (without ${[...left].join(' ')}), largest gap in points: ${largest(gaps)}`
		);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

// ======================================
// ======= 9/ Cyanophage optimiser ======
// ======================================

/**
 * One top-level function of a script, by brace matching from its header (the
 * optimiser's functions hold no brace inside a string).
 */
function functionSource(source, name) {
	const start = source.indexOf(`function ${name}(`);
	if (start < 0) throw new Error(`cyanophage: no function ${name}`);
	let depth = 0;
	for (let i = source.indexOf('{', start); i < source.length; i++) {
		if (source[i] === '{') depth++;
		else if (source[i] === '}' && --depth === 0) return source.slice(start, i + 1);
	}
	throw new Error(`cyanophage: function ${name} is not closed`);
}

/**
 * The optimiser's own code, run in a vm context on the word list it is given:
 * its corpus builder (getCharacters), its worker (calculateMetrics), its
 * term constants and its score sum, read from the downloaded files.
 * @returns {Function} (words, layout) → {score, result, input_length}.
 */
function cyanophageTool(dir) {
	const optimiser = fs.readFileSync(path.join(dir, 'optimiser.js'), 'utf8');
	const worker = fs.readFileSync(path.join(dir, 'worker.js'), 'utf8');
	const constants = Array.from(optimiser.matchAll(/^var \w+_data = \{.*\}$/gm), (m) => m[0]);
	if (constants.length !== 11)
		throw new Error(`cyanophage: ${constants.length} terms, expected 11`);
	const grid = /^var rcdata = (\[[\s\S]*?\n\])/m.exec(optimiser);
	if (!grid) throw new Error('cyanophage: no rcdata grid');
	const from = optimiser.indexOf('sfb_data.score = calculateScore');
	const to = optimiser.indexOf('results.push', from);
	if (from < 0 || to < 0) throw new Error('cyanophage: no score sum');
	const sum = optimiser.slice(from, to);
	const sandbox = { console: { log() {} }, Reflect, Math, isNaN, Object, JSON };
	vm.createContext(sandbox);
	// Inside one function, the tool's globals are locals of its scope: a read
	// of a vm context's global is far slower.
	const api = vm.runInContext(
		[
			'(function () {',
			'var self = {};',
			'var letter_freq = {}, bigram_freq = {}, trigram_freq = {}, input_length = 0;',
			'var letter_position = [], words = {}, char, bigram, trigram;',
			'function sortLetterFreq() {}',
			`var rcdata = ${grid[1]};`,
			...constants,
			functionSource(optimiser, 'getCharacters'),
			functionSource(optimiser, 'calculateScore'),
			worker,
			'return {',
			'  load: function (w) { words = w; getCharacters(); },',
			'  grid: function () { return JSON.parse(JSON.stringify(rcdata)); },',
			'  score: function (config, known) {',
			'    lookup = {};',
			'    var bigrams = bigram_freq;',
			'    if (known) {',
			'      var chars = {}; config.forEach(function (k) { if (k.char !== "") chars[k.char] = 1; });',
			'      bigrams = {};',
			'      for (var b in bigram_freq) if (chars[b.charAt(0)] && chars[b.charAt(1)]) bigrams[b] = bigram_freq[b];',
			'    }',
			'    var result = calculateMetrics(letter_freq, bigrams, trigram_freq, config);',
			`    var score = 0; ${sum}`,
			'    return { score: score, result: result, length: input_length };',
			'  }',
			'};',
			'})()'
		].join('\n'),
		sandbox,
		{ filename: 'cyanophage' }
	);
	const model = MODELS.cyanophage.model;
	return {
		load: (words) => api.load(words),
		// known: its bigrams with a character the layout lacks left out first.
		score: (layout, known) => {
			// Its grid with the layout's base characters on the cells our model maps.
			const config = api.grid();
			for (const key of config) {
				const cell = model.grid.find((c) => c.row === key.row && c.col === key.col);
				const row = cell && layout.rows[cell.code];
				if (row && typeof row[0] === 'string' && Array.from(row[0]).length === 1 && row[0] !== ' ')
					key.char = row[0];
			}
			return JSON.parse(JSON.stringify(api.score(config, known)));
		}
	};
}

/** A text as the optimiser's word list: lower case, split at whitespace, by count. */
function wordList(text) {
	const counts = new Map();
	for (const word of text.toLowerCase().split(/\s+/u))
		if (word !== '') counts.set(word, (counts.get(word) || 0) + 1);
	return Object.fromEntries([...counts].sort((a, b) => b[1] - a[1]));
}

/** A word list's own n-grams, inside its words, as count tables. */
function wordListTables(words) {
	const chars = {};
	const bigrams = {};
	const trigrams = {};
	const add = (table, key, n) => (table[key] = (table[key] || 0) + n);
	for (const [word, n] of Object.entries(words)) {
		const c = Array.from(word);
		c.forEach((x, i) => {
			add(chars, x, n);
			if (i + 1 < c.length) add(bigrams, x + c[i + 1], n);
			if (i + 2 < c.length) add(trigrams, x + c[i + 1] + c[i + 2], n);
		});
	}
	return { chars, bigrams, trigrams };
}

// The worker's names for our parts.
const CYANOPHAGE_PARTS = {
	sfb: 'sfb',
	psfb: 'psfb',
	rsfb: 'rsfb',
	scissors: 'scissors',
	prscissors: 'prscissors',
	wide_scissors: 'wide_scissors',
	lsb: 'lat_str',
	sfs: 'sfs'
};
const CYANOPHAGE_LIBRARY = [
	'qwerty',
	'azerty',
	'dvorak',
	'colemak',
	'colemak_dh',
	'workman',
	'canary',
	'graphite',
	'ergopti',
	'bepo'
];

function verifyCyanophage(dir) {
	const tool = cyanophageTool(dir);
	const texts = Object.entries(GENKEY_TEXTS).map(([id, file]) => {
		const text = fs.readFileSync(path.join(REPO_ROOT, file), 'utf8');
		return { id, words: wordList(text), tables: E.prepareNgrams(E.ngramsFromText(text)) };
	});
	const own = path.join(dir, 'words-english.json');
	if (fs.existsSync(own)) {
		const words = JSON.parse(fs.readFileSync(own, 'utf8'));
		texts.push({ id: 'its-english', words, tables: E.prepareNgrams(wordListTables(words)) });
	}
	const relative = [];
	const metricGaps = {};
	const slipless = {};
	for (const { id, words, tables } of texts) {
		const line = [];
		tool.load(words);
		for (const layoutId of CYANOPHAGE_LIBRARY) {
			const layout = libraryLayout(layoutId);
			const theirs = tool.score(layout);
			const ours = S.score('cyanophage', layout, tables, { keyboard: 'iso' });
			relative.push((100 * (ours.value - theirs.score)) / theirs.score);
			addGap(metricGaps, 'score', ours.value, theirs.score);
			for (const [part, name] of Object.entries(CYANOPHAGE_PARTS))
				addGap(metricGaps, part, ours.parts[part], (100 * theirs.result[name]) / theirs.length);
			addGap(metricGaps, 'effort', ours.parts.effort, theirs.result.effort / theirs.length);
			addGap(metricGaps, 'vowels', ours.parts.vowels, theirs.result.vowels);
			addGap(metricGaps, 'hand_balance', ours.parts.hand_balance, theirs.result.hand_balance);
			addGap(slipless, 'score', ours.value, tool.score(layout, true).score);
			line.push(`${layoutId} ${theirs.score.toFixed(4)}/${ours.value.toFixed(4)}`);
		}
		if (verbose) console.log(`  ${id.padEnd(11)} ${line.join('  ')}`);
	}
	console.log(
		`Cyanophage optimizer: ${relative.length} points, Score ${summary(relative, 6, ' %')}`
	);
	printMetricGaps('Cyanophage optimizer', metricGaps, 9);
	printMetricGaps('Cyanophage optimizer without its bigrams of a missing character', slipless, 9);
}

// =========================
// ======= 10/ keycraft ====
// =========================

// Library layouts written as keycraft layout files: its reader takes one
// byte per key, so only layouts whose letter rows hold ASCII alone.
const KEYCRAFT_LIBRARY = [
	'qwerty',
	'dvorak',
	'colemak',
	'colemak_dh_angle',
	'workman',
	'canary',
	'engram',
	'halmak',
	'norman',
	'qgmlwy'
];
// Its layout file notation (layout.go keyMap): an empty key, a space, the escapes.
const KEYCRAFT_WRITE = { '': '~', ' ': '_', '~': '~~', _: '__', '#': '##' };
const KEYCRAFT_TIMEOUT_MS = 600000;

/**
 * keycraft's corpus file (corpus.go: its JSON fields) of n-gram tables, as its
 * reader would count the text behind them: lower case, any n-gram with white
 * space dropped, the skipgrams the ends of the trigrams, every total counted.
 * Our own transcription, beside the scorer's, to check it.
 * @param {object} table - Generated corpus tables ({chars, bigrams, trigrams}).
 * @returns {object} The corpus file's object.
 */
function keycraftCorpusFile(table) {
	const space = new Set(MODELS.keycraft.model.whitespace.map((cp) => String.fromCodePoint(cp)));
	const lower = (gram) => {
		const chars = Array.from(gram);
		if (chars.some((c) => space.has(c))) return null;
		return chars.map((c) => Array.from(c.toLowerCase())[0]).join('');
	};
	const out = {};
	const totals = {};
	for (const [field, source] of [
		['Unigrams', table.chars],
		['Bigrams', table.bigrams],
		['Trigrams', table.trigrams]
	]) {
		const counts = {};
		let total = 0;
		for (const [gram, n] of Object.entries(source || {})) {
			if (!Number.isSafeInteger(n)) throw new Error(`keycraft: the count ${n} is not whole`);
			const key = lower(gram);
			if (key === null) continue;
			counts[key] = (counts[key] || 0) + n;
			total += n;
		}
		out[field] = counts;
		totals[field] = total;
	}
	const skipgrams = {};
	for (const [gram, n] of Object.entries(out.Trigrams)) {
		const [a, , c] = Array.from(gram);
		skipgrams[a + c] = (skipgrams[a + c] || 0) + n;
	}
	return {
		Name: 'tables',
		Unigrams: out.Unigrams,
		TotalUnigramsCount: totals.Unigrams,
		Bigrams: out.Bigrams,
		TotalBigramsCount: totals.Bigrams,
		Trigrams: out.Trigrams,
		TotalTrigramsCount: totals.Trigrams,
		Skipgrams: skipgrams,
		TotalSkipgramsCount: totals.Trigrams,
		Words: {},
		TotalWordsCount: 0
	};
}

/**
 * One keycraft layout as a library layout on the keys of our iso board, or
 * null when it holds a key our boards lack (a column-staggered grid, a
 * letter on a thumb key or right of the bottom row).
 * @param {{name: string, type: string, keys: string}} klf - readKlf() output.
 * @returns {{layout: object, keyboard: string}|null} The layout and its board.
 */
function keycraftAsLibrary(klf) {
	if (klf.type === 'colstag') return null;
	const positions = MODELS.keycraft.model.positions.iso;
	const rows = {};
	const keys = Array.from(klf.keys);
	for (let k = 0; k < keys.length; k++) {
		if (keys[k] === ' ') continue;
		if (!positions[k]) return null;
		rows[positions[k]] = [keys[k], null, null, null];
	}
	const fingering = klf.type === 'anglemod' ? 'angle' : 'standard';
	return {
		layout: { id: klf.name, name: klf.name, rows, fingering },
		keyboard: klf.type === 'ortho' ? 'ortho' : 'iso'
	};
}

/**
 * A library layout as a keycraft layout file: the base character of each key
 * of its grid on our iso board, or null when one is not ASCII.
 * @returns {string|null} The file's text.
 */
function keycraftLayoutFile(layout) {
	const model = MODELS.keycraft.model;
	const seen = new Set();
	const keys = model.positions.iso.map((code) => {
		const row = code && layout.rows[code];
		const cell = row ? row[0] : null;
		if (typeof cell !== 'string' || Array.from(cell).length !== 1) return '';
		const char = cell.toLowerCase();
		if (seen.has(char)) return '';
		seen.add(char);
		return char;
	});
	if (keys.some((c) => c.length !== 0 && !/^[\x21-\x7e ]$/.test(c))) return null;
	const token = (c) => KEYCRAFT_WRITE[c] || c;
	const type = layout.fingering === 'angle' ? 'anglemod' : 'rowstag';
	const lines = [type];
	for (let r = 0; r < 3; r++)
		lines.push(
			keys
				.slice(r * 12, r * 12 + 12)
				.map(token)
				.join(' ')
		);
	lines.push(keys.slice(36).map(token).join(' '));
	return `${lines.join('\n')}\n`;
}

/**
 * `keycraft rank` as CSV: per layout its Score and metrics (2 decimals).
 * @returns {Map<string, object>} Layout name → {Score, metric: value}.
 */
function keycraftRank(exe, root, corpusName, names) {
	const run = spawnSync(exe, ['rank', '-c', corpusName, '-o', 'csv', '-m', 'all', ...names], {
		cwd: root,
		encoding: 'utf8',
		maxBuffer: 1 << 28,
		timeout: KEYCRAFT_TIMEOUT_MS
	});
	if (run.status !== 0)
		throw new Error(
			`keycraft rank on ${corpusName}: exit ${run.status}\n${run.stderr}${run.stdout}`
		);
	const lines = run.stdout.split('\n').filter((line) => /^[^,]*,/.test(line));
	const header = lines.findIndex((line) => line.startsWith('Rank,Name,'));
	if (header < 0)
		throw new Error(`keycraft rank on ${corpusName}: no CSV\n${run.stdout.slice(0, 400)}`);
	const columns = lines[header].split(',');
	const out = new Map();
	for (const line of lines.slice(header + 1)) {
		// Its Th column quotes the thumb keys: no comma of ours sits in it.
		const cells = line.replace(/"[^"]*"/g, '').split(',');
		if (cells[1] === 'Weight' || cells[1] === '') continue;
		const row = {};
		columns.forEach((name, i) => {
			if (i >= 3) row[name] = Number(cells[i]);
		});
		out.set(cells[1], row);
	}
	return out;
}

/**
 * Every built-in corpus, through keycraft itself: its `rank` on its own
 * layouts that our boards hold and on library layouts written as its files,
 * against our scorer on the shipped tables and statistics. A text corpus is
 * given to keycraft as the text the codegen counts; a word list or a count
 * table as its corpus file of the same tables.
 */
function verifyKeycraft(exe, data) {
	if (!fs.existsSync(exe)) throw new Error(`no keycraft executable at ${exe}`);
	for (const needed of [path.join('data', 'layouts'), path.join('data', 'config', 'weights.txt')])
		if (!fs.existsSync(path.join(data, needed)))
			throw new Error(`${data} is not keycraft's folder (no ${needed})`);
	const { readKlf, isReference } = require('../../build/imports/import-keycraft-layouts.cjs');
	const { corpusText } = require('../../codegen/layouts/codegen-layout-analysis-data-js.cjs');
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'keycraft-'));
	try {
		fs.cpSync(path.join(data, 'data', 'config'), path.join(root, 'data', 'config'), {
			recursive: true
		});
		fs.cpSync(path.join(data, 'data', 'layouts'), path.join(root, 'data', 'layouts'), {
			recursive: true
		});
		fs.mkdirSync(path.join(root, 'data', 'corpus'));
		const subjects = [];
		let leftOut = 0;
		for (const file of fs.readdirSync(path.join(data, 'data', 'layouts')).sort()) {
			const name = file.replace(/\.klf$/i, '');
			if (name === file || !isReference(name)) continue;
			const ours = keycraftAsLibrary(
				Object.assign({ name }, readKlf(path.join(data, 'data', 'layouts', file)))
			);
			if (ours) subjects.push(Object.assign({ name }, ours));
			else leftOut++;
		}
		// Ours, named so that its scorer leaves them out of the statistics.
		for (const id of KEYCRAFT_LIBRARY) {
			const layout = libraryLayout(id);
			const text = keycraftLayoutFile(layout);
			if (text === null) throw new Error(`keycraft: ${id} is not ASCII on its letter rows`);
			const name = `_ergopti_${id}`;
			fs.writeFileSync(path.join(root, 'data', 'layouts', `${name}.klf`), text);
			subjects.push({ name, layout, keyboard: 'iso' });
		}
		const manifest = JSON.parse(
			fs.readFileSync(repoPaths.abs('analyzer', 'catalog', 'common', 'corpora.json'), 'utf8')
		);
		const gaps = { text: [], tables: [] };
		const metricGaps = { text: {}, tables: {} };
		for (const corpus of manifest.corpora) {
			const format = corpus.format || 'text';
			const kind = format === 'text' || format === 'tsv' ? 'text' : 'tables';
			vm.runInContext(
				fs.readFileSync(path.join(UI, '_generated', `corpus_${corpus.id}.js`), 'utf8'),
				sandbox
			);
			const raw = vm.runInContext(`LAYOUT_ANALYSIS_CORPORA[${JSON.stringify(corpus.id)}]`, sandbox);
			vm.runInContext(`delete LAYOUT_ANALYSIS_CORPORA[${JSON.stringify(corpus.id)}]`, sandbox);
			const corpusName = `${corpus.id}.txt`;
			const corpusPath = path.join(root, 'data', 'corpus', corpusName);
			if (kind === 'text') fs.writeFileSync(corpusPath, corpusText(corpus));
			else fs.writeFileSync(`${corpusPath}.json`, JSON.stringify(keycraftCorpusFile(raw)));
			const theirs = keycraftRank(
				exe,
				root,
				corpusName,
				subjects.map((s) => s.name)
			);
			const tables = E.prepareNgrams(raw);
			const line = [];
			for (const subject of subjects) {
				const published = theirs.get(subject.name);
				if (!published) throw new Error(`keycraft on ${corpus.id}: no row for ${subject.name}`);
				const result = S.score('keycraft', subject.layout, tables, { keyboard: subject.keyboard });
				gaps[kind].push(result.value - published.Score);
				addGap(metricGaps[kind], 'Score', result.value, published.Score);
				for (const [metric, value] of Object.entries(result.parts))
					addGap(metricGaps[kind], metric, value, published[metric]);
				line.push(`${subject.name} ${published.Score}/${result.value.toFixed(3)}`);
			}
			if (verbose) console.log(`  ${corpus.id.padEnd(26)} ${line.slice(0, 6).join('  ')}`);
		}
		for (const kind of ['text', 'tables']) {
			console.log(
				`keycraft (${kind}): ${gaps[kind].length} points (${subjects.length} layouts, ` +
					`${leftOut} of its own outside our boards), Score ${summary(gaps[kind], 4, '')}`
			);
			printMetricGaps(`keycraft (${kind})`, metricGaps[kind], 4);
		}
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

// =======================
// ======= 11/ Main ======
// =======================

async function main() {
	if (!only || only === 'klanext') await verifyKlanext();
	if (!only || only === 'oxeylyzer') {
		const exe = option('oxeylyzer');
		const data = option('oxeylyzer-data');
		// Oxeylyzer writes its config beside its data folder (config/ and data/).
		const config =
			option('oxeylyzer-config') || (data && path.join(data, '..', 'config', 'config.toml'));
		if (exe && data) verifyOxeylyzer(exe, data, config);
		else console.log('Oxeylyzer: skipped (needs --oxeylyzer=<exe> --oxeylyzer-data=<dir>)');
	}
	if (!only || only === 'genkey') {
		const exe = option('genkey');
		const data = option('genkey-data');
		if (exe && data) verifyGenkey(exe, data);
		else console.log('genkey: skipped (needs --genkey=<exe> --genkey-data=<its source folder>)');
	}
	if (!only || only === 'keygen') {
		const exe = option('keygen');
		const data = option('keygen-data');
		if (exe && data) await verifyKeygen(exe, data);
		else console.log('keygen: skipped (needs --keygen=<exe> --keygen-data=<its source folder>)');
	}
	if (!only || only === 'carpalx') {
		const perl = option('perl');
		const data = option('carpalx-data');
		if (perl && data) verifyCarpalx(perl, data);
		else console.log('carpalx: skipped (needs --perl=<exe> --carpalx-data=<its source folder>)');
	}
	if (!only || only === 'dariogoetz') {
		const exe = option('klo');
		const data = option('klo-data');
		if (exe && data) verifyKlo(exe, data);
		else
			console.log(
				'Keyboard Layout Optimizer: skipped (needs --klo=<evaluate exe> --klo-data=<its source folder>)'
			);
	}
	if (!only || only === 'cyanophage') {
		const dir = option('cyanophage');
		if (dir) verifyCyanophage(dir);
		else
			console.log(
				'Cyanophage optimiser: skipped (needs --cyanophage=<folder with its optimiser.js and worker.js>)'
			);
	}
	if (!only || only === 'keycraft') {
		const exe = option('keycraft');
		const data = option('keycraft-data');
		if (exe && data) verifyKeycraft(exe, data);
		else
			console.log('keycraft: skipped (needs --keycraft=<exe> --keycraft-data=<its source folder>)');
	}
	const python = option('python');
	if (!only || only === 'cmini') {
		const data = option('cmini-data');
		if (python && data) verifyCmini(python, data);
		else console.log('cmini: skipped (needs --python=<exe> --cmini-data=<its source folder>)');
	}
	if (!only || only === 'a200') {
		const data = option('a200-data');
		if (python && data) verifyA200(python, data);
		else console.log('a200: skipped (needs --python=<exe> --a200-data=<its app folder>)');
	}
}

main().catch((error) => {
	console.error(`verify-analyser-scores: ${error.message}`);
	process.exit(1);
});
