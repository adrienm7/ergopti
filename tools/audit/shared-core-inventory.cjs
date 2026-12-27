// tools/audit/shared-core-inventory.cjs

/**
 * ==============================================================================
 * MODULE: Shared Core Inventory
 * DESCRIPTION:
 * Measures what the shared-core plan decides on: each behavior that more
 * than one system implements (shared-core/behaviors.json beside this file), where
 * its code lives per system and language with its line count, which shared
 * vectors guard it and which languages actually load them; then the data
 * written in more than one place: phone setting defaults typed again in Java,
 * user texts typed in several sources, and the tracked mount copies.
 *
 * FEATURES & RATIONALE:
 * 1. Measured, never typed: the catalogue names paths only; lines, loaders and
 *    copies come from the tracked tree, so a rerun after a migration shows it.
 * 2. A package and its app mount are one implementation: a catalogue path
 *    that is a mount copy is refused, and mount pairs are counted apart.
 * 3. A vector guards a language only when a test of that language names the
 *    file: the gap list is « implemented in X, no X test reads a vector ».
 *
 * It is a measurement, not a gate: the gate that refuses a second copy of a
 * phone default is test-phone-setting-defaults.cjs. The committed report is
 * dated Markdown; the whole result is printed on request and never committed,
 * since every commit changes its counts.
 *
 * USAGE (from the repository root, with this file's path):
 *   node <this file>           print the summary
 *   node <this file> --write   rewrite inventory.md in the plan's folder
 *   node <this file> --json    print the whole result
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { REPO_ROOT, expand, rel } = require('../lib/repo-paths.cjs');
const phoneDefaults = require('../lib/phone-setting-defaults.cjs');

const CATALOGUE = path.join(__dirname, 'shared-core', 'behaviors.json');
const OUT_DIR = path.posix.join(rel('docs.plans'), 'shared-core');
const APP_TREE = `${path.posix.dirname(rel('ergoptia.android'))}/`;
const PACKAGES = `${rel('packages')}/`;
/** A prototype replays vectors by hand: no CI runs it, so it guards nothing. */
const TOOLS = `${rel('tools')}/`;
const PROTOTYPES = `${TOOLS}prototypes/`;

const LANGUAGES = Object.freeze({
	'.java': 'Java',
	'.swift': 'Swift',
	'.lua': 'Lua',
	'.ahk': 'AutoHotkey',
	'.js': 'JavaScript',
	'.mjs': 'JavaScript',
	'.cjs': 'JavaScript',
	'.ts': 'JavaScript',
	'.svelte': 'JavaScript',
	'.rs': 'Rust',
	'.c': 'C',
	'.py': 'Python'
});
/** The languages a system's own tests are written in. */
const SYSTEM_LANGUAGES = Object.freeze({
	android: ['Java'],
	ios: ['Swift'],
	macos: ['Lua'],
	linux: ['Lua'],
	'macos+linux': ['Lua'],
	windows: ['AutoHotkey'],
	web: ['JavaScript']
});
/** A vector file with one of these names says what it is only with its folder. */
const GENERIC_NAMES = new Set(['vectors.json', 'snapshots.json', 'settings.json', 'cases.json']);
/** Where a source keeps its test code. */
const TEST_PATH = /(^|\/)(tests?|test)\//;
const EXCLUDED_SOURCE = /(^|\/)(tests?|vendor|_generated|node_modules|fixtures)\//;
/** A text a person reads: words with a space, a lowercase letter, and no code shape. */
const USER_TEXT = /^(?=.*[a-zà-ÿ])(?=.* )[^{}<>\\/=_$%|;`]{16,}$/u;
const STRING_LITERAL = /"((?:[^"\\\n]|\\.){16,}?)"/g;
const EXAMPLES_PER_PAIR = 5;

// ──────────────────────────────────────────────────────────────────────────────
// The tracked tree
// ──────────────────────────────────────────────────────────────────────────────

function git(...args) {
	return execFileSync('git', args, { cwd: REPO_ROOT, encoding: 'utf8', maxBuffer: 1 << 30 });
}

/** Every tracked file with its blob id. */
function trackedFiles() {
	return git('ls-files', '-s', '-z')
		.split('\0')
		.filter(Boolean)
		.map((line) => {
			const [meta, file] = line.split('\t');
			return { file, blob: meta.split(' ')[1] };
		});
}

/** The app files that are byte copies of a package file, with that file. */
function mountsOf(files) {
	const packageByBlob = new Map();
	for (const { file, blob } of files) if (file.startsWith(PACKAGES)) packageByBlob.set(blob, file);
	const mounts = new Map();
	for (const { file, blob } of files)
		if (file.startsWith(APP_TREE) && packageByBlob.has(blob))
			mounts.set(file, packageByBlob.get(blob));
	return mounts;
}

const read = (file) => fs.readFileSync(path.join(REPO_ROOT, file), 'utf8');
const languageOf = (file) => LANGUAGES[path.extname(file)] ?? null;
const lineCount = (text) => text.split('\n').filter((line) => line.trim() !== '').length;

// ──────────────────────────────────────────────────────────────────────────────
// Behaviors
// ──────────────────────────────────────────────────────────────────────────────

/** The tracked files a catalogue entry names. */
function filesOf(entry, names, mounts, where) {
	const match = entry.match ? new RegExp(entry.match) : null;
	const found = [];
	for (const prefix of entry.paths.map(expand)) {
		if (mounts.has(prefix))
			throw new Error(`${where}: ${prefix} is the mount of ${mounts.get(prefix)}`);
		const under = names.filter(
			(file) =>
				(file === prefix || file.startsWith(prefix.endsWith('/') ? prefix : `${prefix}/`)) &&
				!TEST_PATH.test(file)
		);
		if (under.length === 0) throw new Error(`${where}: ${prefix} names no tracked file`);
		found.push(...under.filter((file) => languageOf(file) && (!match || match.test(file))));
	}
	return [...new Set(found)];
}

/** The text a test must contain to read this vector file. */
function needlesOf(vector) {
	const base = path.basename(vector);
	return GENERIC_NAMES.has(base) ? [path.basename(path.dirname(vector)), base] : [base];
}

/** For each vector file, the languages of the tests that name it. */
function loadersOf(vectors, testSources) {
	return vectors.map((vector) => {
		const needles = needlesOf(vector);
		const languages = new Set();
		const files = [];
		for (const [file, text] of testSources) {
			if (needles.every((needle) => text.includes(needle))) {
				languages.add(languageOf(file));
				files.push(file);
			}
		}
		return { vector, languages: [...languages].sort(), loaders: files.length };
	});
}

function measureBehaviors(catalogue, names, mounts, testSources) {
	return catalogue.behaviors.map((behavior) => {
		const implementations = behavior.implementations.map((entry) => {
			const files = filesOf(entry, names, mounts, behavior.id);
			const byLanguage = {};
			for (const file of files) {
				const language = languageOf(file);
				byLanguage[language] ??= { files: 0, lines: 0 };
				byLanguage[language].files += 1;
				byLanguage[language].lines += lineCount(read(file));
			}
			return { system: entry.system, languages: byLanguage };
		});
		const folder = behavior.vectors_folder && expand(behavior.vectors_folder);
		const vectorFiles = folder
			? names.filter((file) => file.startsWith(`${folder}/`) && file.endsWith('.json'))
			: behavior.vectors.map(expand);
		for (const file of vectorFiles)
			if (!names.includes(file)) throw new Error(`${behavior.id}: no tracked vector ${file}`);
		const vectors = loadersOf(vectorFiles, testSources);
		const guarded = new Set(vectors.flatMap(({ languages }) => languages));
		const unguarded = implementations
			.filter(({ system }) => !SYSTEM_LANGUAGES[system].some((language) => guarded.has(language)))
			.map(({ system }) => system);
		const lines = implementations.reduce(
			(sum, { languages }) =>
				sum + Object.values(languages).reduce((total, { lines: count }) => total + count, 0),
			0
		);
		const languages = new Set(implementations.flatMap(({ languages: used }) => Object.keys(used)));
		return {
			id: behavior.id,
			title: behavior.title,
			lines,
			languages: [...languages].sort(),
			implementations,
			vectors,
			unguarded_systems: unguarded
		};
	});
}

// ──────────────────────────────────────────────────────────────────────────────
// Data written twice
// ──────────────────────────────────────────────────────────────────────────────

/** Texts (messages, labels, errors) spelled the same in the sources of two languages or more. */
function repeatedTexts(names, mounts) {
	const sources = names.filter(
		(file) =>
			languageOf(file) &&
			!EXCLUDED_SOURCE.test(file) &&
			!mounts.has(file) &&
			(file.startsWith(APP_TREE) || file.startsWith(PACKAGES))
	);
	const seen = new Map();
	for (const file of sources) {
		const text = read(file);
		for (const [, literal] of text.matchAll(STRING_LITERAL)) {
			if (!USER_TEXT.test(literal)) continue;
			if (!seen.has(literal)) seen.set(literal, new Set());
			seen.get(literal).add(file);
		}
	}
	const repeated = [...seen]
		.map(([text, files]) => ({
			text,
			files: [...files].sort(),
			languages: [...new Set([...files].map(languageOf))].sort()
		}))
		.filter(({ files }) => files.length > 1);
	const acrossLanguages = repeated.filter(({ languages }) => languages.length > 1);
	const byPair = {};
	for (const { languages } of acrossLanguages) {
		const pair = languages.join(' + ');
		byPair[pair] = (byPair[pair] ?? 0) + 1;
	}
	const pairs = Object.entries(byPair).sort(([, left], [, right]) => right - left);
	// A few of each pair, so the rare pairs (the two phones) are seen beside the common one.
	const examples = pairs.flatMap(([pair]) =>
		acrossLanguages
			.filter(({ languages }) => languages.join(' + ') === pair)
			.slice(0, EXAMPLES_PER_PAIR)
	);
	return {
		repeated: repeated.length,
		across_languages: acrossLanguages.length,
		by_language_pair: Object.fromEntries(pairs),
		examples
	};
}

function mountSummary(mounts) {
	let bytes = 0;
	for (const file of mounts.keys()) bytes += fs.statSync(path.join(REPO_ROOT, file)).size;
	return { files: mounts.size, bytes };
}

// ──────────────────────────────────────────────────────────────────────────────
// Report
// ──────────────────────────────────────────────────────────────────────────────

function inventory() {
	const files = trackedFiles();
	const names = files.map(({ file }) => file);
	const mounts = mountsOf(files);
	const testSources = new Map(
		names
			.filter(
				(file) =>
					(TEST_PATH.test(file) || file.startsWith(TOOLS)) &&
					!file.startsWith(PROTOTYPES) &&
					languageOf(file) &&
					!mounts.has(file)
			)
			.map((file) => [file, read(file)])
	);
	const catalogue = JSON.parse(fs.readFileSync(CATALOGUE, 'utf8'));
	return {
		schema_version: 1,
		behaviors: measureBehaviors(catalogue, names, mounts, testSources),
		phone_setting_defaults: phoneDefaults.scan(REPO_ROOT),
		repeated_texts: repeatedTexts(names, mounts),
		mounts: mountSummary(mounts)
	};
}

const cell = (value) => String(value).replace(/\|/g, '\\|').replace(/\n/g, ' ');

function markdown(result) {
	const lines = [
		`<!-- ${OUT_DIR}/inventory.md -->`,
		'',
		'# Shared core inventory',
		'',
		`Generated by \`node ${path.posix.relative(REPO_ROOT, __filename)} --write\` from`,
		`\`${path.posix.relative(REPO_ROOT, CATALOGUE)}\` and the tracked tree; do not edit. Lines are non-blank lines,`,
		'package side only (an app mount is the same file). A language is guarded',
		'when one of its tests names a shared vector file of the behavior.',
		'',
		'## Behaviors written more than once',
		'',
		'| Behavior | Lines | Languages | Per system | Vector files | Guarded languages | Systems with no vector |',
		'| -------- | ----: | --------- | ---------- | -----------: | ----------------- | ---------------------- |'
	];
	for (const behavior of result.behaviors) {
		const perSystem = behavior.implementations
			.map(
				({ system, languages }) =>
					`${system}: ${Object.entries(languages)
						.map(([language, { lines: count }]) => `${language} ${count}`)
						.join(', ')}`
			)
			.join('; ');
		const guarded = [...new Set(behavior.vectors.flatMap(({ languages }) => languages))].sort();
		lines.push(
			`| ${cell(behavior.title)} | ${behavior.lines} | ${behavior.languages.join(', ')} | ${cell(perSystem)} | ${behavior.vectors.length} | ${guarded.join(', ') || 'none'} | ${behavior.unguarded_systems.join(', ') || 'none'} |`
		);
	}
	const total = result.behaviors.reduce((sum, { lines: count }) => sum + count, 0);
	const defaults = result.phone_setting_defaults;
	lines.push(
		'',
		`Total: ${total} lines over ${result.behaviors.length} behaviors.`,
		'',
		'## Data written in more than one place',
		'',
		`- Phone setting defaults: ${defaults.shared_defaults} settings have their default in`,
		`  \`pages.json\`; Android reads ${defaults.literal_reads.length} of them with the default typed again`,
		`  in Java (${defaults.mismatches.length} disagree with the source) and ${defaults.constant_reads.length} through a hand Java`,
		'  constant (another copy); iOS reads them from the file. In all,',
		`  ${defaults.conflicting_ids.length} ids are read with two different defaults:`,
		`  ${defaults.conflicting_ids.map(({ id, defaults: values }) => `\`${id}\` (${values.join(' / ')})`).join(', ') || 'none'}.`,
		`- Texts: ${result.repeated_texts.repeated} texts of sixteen characters or more (messages, labels,`,
		`  errors) are typed in two source files or more, ${result.repeated_texts.across_languages} of them in two languages or more:`,
		`  ${Object.entries(result.repeated_texts.by_language_pair)
			.map(([pair, count]) => `${pair} ${count}`)
			.join(', ')}.`,
		`- Mounts: ${result.mounts.files} app files (${result.mounts.bytes} bytes) are tracked copies of a`,
		'  package file, regenerated by `npm run gen` and guarded by `check-mount-edits.cjs`.',
		'',
		'### Texts typed in two languages or more',
		'',
		'| Text | Languages | Files |',
		'| ---- | --------- | ----: |'
	);
	for (const { text, languages, files } of result.repeated_texts.examples)
		lines.push(`| ${cell(text)} | ${languages.join(', ')} | ${files.length} |`);
	lines.push('');
	return lines.join('\n');
}

function main(argv) {
	const result = inventory();
	if (argv.includes('--json')) {
		process.stdout.write(`${JSON.stringify(result, null, '\t')}\n`);
		return;
	}
	if (argv.includes('--write')) {
		const dir = path.join(REPO_ROOT, OUT_DIR);
		fs.mkdirSync(dir, { recursive: true });
		fs.writeFileSync(path.join(dir, 'inventory.md'), markdown(result));
		// The committed file is the formatter's: write it as it would.
		require('../lint/format.cjs').prettierWrite([`${OUT_DIR}/inventory.md`], REPO_ROOT);
	}
	for (const behavior of result.behaviors)
		console.log(
			`${behavior.id}: ${behavior.lines} lines in ${behavior.languages.join(', ')}; no vector on ${behavior.unguarded_systems.join(', ') || 'none'}`
		);
}

if (require.main === module) main(process.argv.slice(2));

module.exports = { inventory };
