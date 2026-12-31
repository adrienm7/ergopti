// tools/test/test-log-file-names-single-source.cjs

/**
 * ==============================================================================
 * MODULE: Log File Names Single-Source Guard
 * DESCRIPTION:
 * Fails when driver code spells a log file-name prefix itself instead of
 * reading it from the generated application-folders data
 * (common/core/fs/data/paths/app_dirs.toml, emitted by codegen-app-dirs.cjs).
 *
 * ROOT CAUSE ENCODED:
 * The dated names were rebuilt from literals in about twenty files across the
 * three drivers and the native launcher, and so was the folder they live in.
 * The copies agreed until one moved: the macOS menu, gesture actions and
 * health check kept the path the logger chose at boot while the native worker
 * rolled its files at midnight, so every "open today's log" after midnight
 * opened yesterday's file. A resolver owns the name now; this gate keeps a
 * second spelling from reappearing next to it.
 *
 * WHAT COUNTS AS A SPELLING:
 * A string literal in executable code (comments are stripped) that contains
 * the errors prefix, or the unified prefix followed by nothing, by a pattern
 * or interpolation marker, or by a ".log" name. Other names that merely begin
 * with the same word (an ".exe" or an ".ini") are not log names. Tests are not
 * scanned: their expected paths must stay independent of the code under test.
 * ==============================================================================
 */

'use strict';

const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const fs = require('fs');
const path = require('path');
const toml = require('smol-toml');
const { appPath } = require('../lib/paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const SP = repoPaths.abs('ergoptia', 'src');

const registry = toml.parse(
	fs.readFileSync(appPath('common/core/fs/data/paths/app_dirs.toml'), 'utf8')
);
const FILES = registry.logs.files;
const UNIFIED = FILES.unified_prefix;
const ERRORS = FILES.errors_prefix;

// The generated owners, which are the only files allowed to spell the names.
const GENERATED_OWNERS = [
	'common/core/fs/_generated/app_dirs.lua',
	'windows/_generated/app_dirs.ahk',
	'macos/launcher/Sources/ErgoptiPlus/_generated/AppDirs.generated.swift'
];

const SCANNED_ROOTS = [
	{ dir: appPath('macos'), rel: repoPaths.expand('{ergoptia.macos}') },
	{ dir: appPath('windows'), rel: repoPaths.expand('{ergoptia.windows}') },
	{ dir: appPath('linux'), rel: repoPaths.expand('{ergoptia.linux}') },
	{ dir: appPath('common'), rel: repoPaths.expand('{ergoptia.shared}') },
	{ dir: repoPaths.abs('tools.codegen'), rel: repoPaths.expand('{tools.codegen}') }
];

const EXTENSIONS = new Set(['.lua', '.ahk', '.swift', '.js', '.cjs', '.mjs']);
const SKIPPED_DIRS = new Set([
	'tests',
	'Tests',
	'vendor',
	'node_modules',
	'_generated',
	'.build',
	'corpus'
]);

/** Lists every scanned source file below `dir`. */
function walk(dir, out) {
	for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
		if (entry.isDirectory()) {
			if (!SKIPPED_DIRS.has(entry.name)) walk(path.join(dir, entry.name), out);
		} else if (EXTENSIONS.has(path.extname(entry.name))) {
			out.push(path.join(dir, entry.name));
		}
	}
	return out;
}

/**
 * Returns the string literals of executable code, with their line numbers.
 * One scanner for the four syntaxes: it tracks quotes so a comment marker
 * inside a string is data, and drops line and block comments.
 * @param {string} src File content.
 * @param {string} ext File extension.
 * @returns {{line: number, text: string}[]}
 */
function literals(src, ext) {
	const isLua = ext === '.lua';
	const isAhk = ext === '.ahk';
	const escape = isAhk ? '`' : '\\';
	const quotes = isAhk
		? ['"', "'"]
		: ext === '.swift'
			? ['"']
			: isLua
				? ['"', "'"]
				: ['"', "'", '`'];
	const found = [];
	let line = 1;
	let i = 0;
	while (i < src.length) {
		const c = src[i];
		if (c === '\n') {
			line++;
			i++;
			continue;
		}
		// Block comments.
		const blockOpen = isLua ? src.startsWith('--[[', i) : !isLua && src.startsWith('/*', i);
		if (blockOpen) {
			const close = src.indexOf(isLua ? ']]' : '*/', i + 2);
			const end = close < 0 ? src.length : close + 2;
			line += (src.slice(i, end).match(/\n/g) || []).length;
			i = end;
			continue;
		}
		// Line comments.
		const lineComment = isLua
			? src.startsWith('--', i)
			: isAhk
				? c === ';' && (i === 0 || /\s/.test(src[i - 1]))
				: src.startsWith('//', i);
		if (lineComment) {
			const end = src.indexOf('\n', i);
			i = end < 0 ? src.length : end;
			continue;
		}
		if (quotes.includes(c)) {
			let j = i + 1;
			let text = '';
			while (j < src.length && src[j] !== c && !(src[j] === '\n' && c !== '`')) {
				if (src[j] === escape && j + 1 < src.length) {
					text += src[j] + src[j + 1];
					j += 2;
					continue;
				}
				text += src[j];
				j++;
			}
			found.push({ line, text });
			line += (text.match(/\n/g) || []).length;
			i = j + 1;
			continue;
		}
		i++;
	}
	return found;
}

/** True when a literal spells a log file name. */
function spellsLogName(text) {
	if (text.includes(ERRORS)) return true;
	const at = text.indexOf(UNIFIED);
	if (at < 0) return false;
	const rest = text.slice(at + UNIFIED.length);
	if (rest === '') return true;
	if (/^[$*%{(\\[]/.test(rest)) return true;
	return rest.includes(FILES.extension);
}

const violations = [];
let scannedFiles = 0;
let scannedLiterals = 0;

for (const root of SCANNED_ROOTS) {
	for (const abs of walk(root.dir, [])) {
		const rel = path.relative(SP, abs).split(path.sep).join('/');
		if (GENERATED_OWNERS.includes(rel)) continue;
		scannedFiles++;
		const src = fs.readFileSync(abs, 'utf8');
		for (const literal of literals(src, path.extname(abs))) {
			scannedLiterals++;
			if (spellsLogName(literal.text)) {
				const shown = path.relative(ROOT, abs).split(path.sep).join('/');
				violations.push(`${shown}:${literal.line}: "${literal.text}"`);
			}
		}
	}
}

// A scan that finds nothing to scan is a false green.
const floors = [];
if (scannedFiles < 500) floors.push(`only ${scannedFiles} source files were scanned`);
if (scannedLiterals < 20000) floors.push(`only ${scannedLiterals} string literals were scanned`);
for (const owner of GENERATED_OWNERS) {
	const content = fs.readFileSync(appPath(owner), 'utf8');
	if (!content.includes(ERRORS) || !content.includes(UNIFIED)) {
		floors.push(`${owner} no longer carries the log prefixes it owns`);
	}
}
// The detector itself must recognise the spellings it exists to forbid.
for (const sample of [
	ERRORS,
	UNIFIED,
	`${UNIFIED}\\(date)`,
	`^${UNIFIED}(%d)`,
	`${UNIFIED}*${FILES.extension}`,
	`${UNIFIED}boot${FILES.extension}`
]) {
	if (!spellsLogName(sample)) floors.push(`the detector misses ${JSON.stringify(sample)}`);
}
for (const sample of [`${UNIFIED}new.exe`, `${UNIFIED}Configuration.ini`]) {
	if (spellsLogName(sample))
		floors.push(`the detector flags the non-log name ${JSON.stringify(sample)}`);
}

if (floors.length || violations.length) {
	for (const f of floors) console.error(`\x1b[31m[ERROR] ${f}\x1b[0m`);
	if (violations.length) {
		console.error(
			`\x1b[31m[ERROR] ${violations.length} literal(s) spell a log file name outside ` +
				'the generated application-folders data:\x1b[0m'
		);
		for (const v of violations) console.error(`  ${v}`);
		console.error('Read the name from the driver resolver (app_dirs data) instead.');
	}
	process.exit(1);
}

console.log(
	`[OK] log file names are spelled only by the generated app_dirs data ` +
		`(${scannedFiles} files, ${scannedLiterals} literals scanned).`
);

/** Exercises the actual generator with a closed in-memory output owner. */
function assertManagedWindowsRuntimeContract() {
	const assert = require('node:assert/strict');
	const vm = require('node:vm');
	const source = fs.readFileSync(appPath('common/core/fs/data/paths/app_dirs.toml'), 'utf8');
	const generator = fs.readFileSync(
		repoPaths.abs('tools.codegen', 'app/codegen-app-dirs.cjs'),
		'utf8'
	);
	const declared = toml.parse(source);
	const nativeFunction = 'AppDirsWindowsManagedOllamaFolderName';
	const targets = GENERATED_OWNERS.map((p) => appPath(p));
	function generate(input) {
		const writes = new Map();
		const messages = [];
		let refusal = false;
		const sourcePath = appPath('common/core/fs/data/paths/app_dirs.toml');
		const filesystem = {
			readFileSync(filename, encoding) {
				assert.equal(filename, sourcePath);
				assert.equal(encoding, 'utf8');
				return input;
			},
			mkdirSync(filename) {
				assert(targets.some((target) => path.dirname(target) === filename));
			},
			writeFileSync(filename, content, encoding) {
				assert(targets.includes(filename), 'Unknown generated output is not owned.');
				assert.equal(encoding, 'utf8');
				assert(!writes.has(filename), 'Each generated output is written once.');
				writes.set(filename, content);
			}
		};
		const exit = {};
		try {
			vm.runInNewContext(
				generator,
				{
					__dirname: repoPaths.abs('tools.codegen', 'app'),
					require(name) {
						if (name === 'fs') return filesystem;
						if (name === 'path') return path;
						if (name === 'smol-toml') return toml;
						// The generator names the runtime folders from the product manifest,
						// read only, never written.
						if (name.endsWith('/product/products.cjs'))
							return require('../lib/product/products.cjs');
						// The path helper reads the paths manifest, never the planted tree.
						if (name.endsWith('/lib/paths.cjs')) return require('../lib/paths.cjs');
						if (name === '#paths' || name.endsWith('/repo-paths.cjs')) return repoPaths;
						throw new Error(`Unowned generator dependency ${name}.`);
					},
					console: {
						log() {},
						error(message) {
							messages.push(message);
						}
					},
					process: {
						exit(code) {
							assert.equal(code, 1);
							throw exit;
						}
					}
				},
				{ timeout: HANG_BOUND_MS, filename: 'actual-app-dirs-generator.cjs' }
			);
		} catch (error) {
			if (error !== exit) throw error;
			refusal = true;
		}
		return { writes, messages, refusal };
	}
	const healthy = generate(source);
	assert(!healthy.refusal);
	assert.equal(healthy.writes.size, 3);
	const ahk = healthy.writes.get(appPath('windows/_generated/app_dirs.ahk'));
	assert(ahk.startsWith('\uFEFF'));
	assert(!ahk.includes('\r'));
	const managedFolder = declared.runtime.windows.managed_ollama_folder_name;
	assert(
		ahk.includes(`${nativeFunction}() {\n\treturn "${managedFolder}"\n}`),
		'The actual generator must emit AppDirsWindowsManagedOllamaFolderName from the shared declaration.'
	);
	// One root: the managed runtime is a folder inside it, and its old names are
	// only ever the migration's sources.
	assert(ahk.includes('AppFoldersRoot') === false, 'the generated data names no resolver');
	// The old names are derived from the former folders, so read the list the
	// generator emitted rather than a declared one.
	const legacyList =
		/AppDirsMigrationWindowsLegacyOllamaFolders\(\) \{\n\treturn \[([^\]\n]*)\]\n\}/.exec(ahk);
	assert(legacyList, 'the generator emits the legacy managed Ollama folders');
	const legacyFolders = JSON.parse(`[${legacyList[1]}]`);
	assert(
		legacyFolders.length > 0,
		'the former folders name at least one legacy managed Ollama folder'
	);
	for (const legacy of legacyFolders)
		assert.notEqual(managedFolder.toLowerCase(), legacy.toLowerCase());
	assert.equal(ahk, fs.readFileSync(appPath('windows/_generated/app_dirs.ahk'), 'utf8'));
	for (const file of GENERATED_OWNERS.filter((p) => !p.endsWith('.ahk'))) {
		assert.equal(
			healthy.writes.get(appPath(file)),
			fs.readFileSync(appPath(file), 'utf8'),
			'Existing macOS/Linux paths remain unchanged.'
		);
	}
	const invalid = [
		undefined,
		null,
		false,
		7,
		[],
		'',
		'.',
		'..',
		'a/b',
		'a\\b',
		'a:b',
		'a<b',
		'a>b',
		'a"b',
		'a|b',
		'a?b',
		'a*b',
		'a\0b',
		'a\nb',
		'a\u0085b',
		'tail.',
		'tail ',
		'CON',
		'con.txt',
		'PrN.any',
		'AUX',
		'nul',
		'COM1',
		'com9.ext',
		'LPT1',
		'lpt9.ext',
		'COM¹',
		'LPT².txt',
		'CONIN$',
		'conout$.txt',
		require('../lib/product/products.cjs').name('app', declared.app.folder_name_field),
		require('../lib/product/products.cjs').name('app', declared.app.folder_name_field).toUpperCase()
	];
	for (const value of invalid) {
		const candidate = toml.parse(source);
		if (value === undefined) delete candidate.runtime.windows.managed_ollama_folder_name;
		else if (value === null) delete candidate.runtime.windows;
		else candidate.runtime.windows.managed_ollama_folder_name = value;
		const result = generate(toml.stringify(candidate));
		assert(result.refusal, `Invalid managed root was accepted: ${JSON.stringify(value)}.`);
		assert.equal(result.writes.size, 0, 'Refusal precedes every generated output.');
		assert(
			result.messages.some((message) =>
				message.includes('runtime.windows.managed_ollama_folder_name')
			)
		);
	}
	for (const value of ['runtime-safe', 'résident_ollama', 'CONSOLE', 'com10', 'LPT10.data']) {
		const candidate = toml.parse(source);
		candidate.runtime.windows.managed_ollama_folder_name = value;
		const result = generate(toml.stringify(candidate));
		assert(!result.refusal, `Valid managed root was refused: ${value}.`);
		assert(
			result.writes.get(appPath('windows/_generated/app_dirs.ahk')).includes(`return "${value}"`)
		);
	}
	console.log(
		`[OK] managed Windows runtime root: exact generated owner, ${invalid.length} refusals and five valid controls.`
	);

	// The retention sweeps delete the retired topical names unconditionally, so
	// the list may only ever hold exact undated application log names: a dated,
	// errors or bootstrap name here would delete a live log on every boot.
	const retired = declared.logs.files.retired_topical_logs;
	const generatedLists = {
		'common/core/fs/_generated/app_dirs.lua': `retired_topical_logs = { ${retired.map((n) => `"${n}"`).join(', ')} }`,
		'windows/_generated/app_dirs.ahk': `AppDirsRetiredTopicalLogs() {\n\treturn [${retired.map((n) => `"${n}"`).join(', ')}]\n}`,
		'macos/launcher/Sources/ErgoptiPlus/_generated/AppDirs.generated.swift': `let kRetiredTopicalLogNames: Set<String> = [\n${retired.map((n) => `\t"${n}",\n`).join('')}]`
	};
	for (const [file, expected] of Object.entries(generatedLists)) {
		assert(
			healthy.writes.get(appPath(file)).includes(expected),
			`${file} must carry the declared retired topical log names.`
		);
	}
	const today = `${UNIFIED}2026-11-25${FILES.extension}`;
	const refusedLists = [
		undefined,
		[],
		[today],
		[`${ERRORS}2026-11-25${FILES.extension}`],
		[FILES.bootstrap_log],
		['notes.txt'],
		[`${UNIFIED}${FILES.extension}`],
		[`${UNIFIED}Boot${FILES.extension}`],
		[`${UNIFIED}../boot${FILES.extension}`],
		[retired[0], retired[0]]
	];
	for (const value of refusedLists) {
		const candidate = toml.parse(source);
		if (value === undefined) delete candidate.logs.files.retired_topical_logs;
		else candidate.logs.files.retired_topical_logs = value;
		const result = generate(toml.stringify(candidate));
		assert(result.refusal, `Unsafe retired topical list was accepted: ${JSON.stringify(value)}.`);
		assert.equal(result.writes.size, 0, 'Refusal precedes every generated output.');
		assert(result.messages.some((message) => message.includes('retired_topical_logs')));
	}
	console.log(
		`[OK] retired topical logs: ${retired.length} exact names in the three generated owners, ` +
			`${refusedLists.length} unsafe lists refused.`
	);
}

assertManagedWindowsRuntimeContract();
