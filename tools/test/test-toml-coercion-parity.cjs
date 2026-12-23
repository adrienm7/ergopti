// tools/test/test-toml-coercion-parity.cjs
//
// Drift gate: TOML scalar coercion cross-driver parity.
// Asserts that:
//   1. The shared corpus coercion_vectors.json exists and has >= 12 vectors.
//   2. macOS test_corpus_toml_coercion.lua exists and opens the shared corpus.
//   3. AHK test_corpus_toml_coercion.ahk exists and opens the shared corpus.
//   4. macOS config_overrides.lua still exports M.coerce (not deleted/renamed).
//   5. AHK toml_config_loader.ahk still defines TomlCoerceValueExt (not deleted).
//   6. All 4 coercion sites still exist (no site removed without updating corpus).
//
// This gate does NOT run the coercion functions — it only prevents drift by
// asserting that the shared corpus and the test consumers still reference each
// other, and that the coercion functions still exist at their known locations.
// It also validates the consumed Windows bootstrap literal fixture through an
// independent strict TOML parser: the legacy AHK decoder is not a syntax oracle.

'use strict';

const fs = require('fs');
const path = require('path');
const { parse, TomlError } = require('smol-toml');

const ROOT = path.resolve(__dirname, '..', '..');
const SHARED = path.join(ROOT, 'apps', 'ergoptia', 'src', '_shared');
const MACOS = path.join(ROOT, 'apps', 'ergoptia', 'src', 'macos');
const LINUX = path.join(ROOT, 'apps', 'ergoptia', 'src', 'linux');
const WINDOWS = path.join(ROOT, 'apps', 'ergoptia', 'src', 'windows');

let passed = 0;
let failed = 0;

function assert(condition, label) {
	if (condition) {
		passed++;
	} else {
		failed++;
		console.error(`  FAIL: ${label}`);
	}
}

// ─── 1. Corpus exists and is well-formed ──────────────────────────────
const corpusPath = path.join(SHARED, 'tests', 'corpus', 'toml', 'coercion_vectors.json');
const corpusExists = fs.existsSync(corpusPath);
assert(corpusExists, 'coercion_vectors.json exists');

let corpus;
if (corpusExists) {
	try {
		corpus = JSON.parse(fs.readFileSync(corpusPath, 'utf8'));
	} catch (e) {
		console.error(`  FAIL: corpus parse error: ${e.message}`);
		failed++;
	}
}

assert(corpus && Array.isArray(corpus.vectors), 'corpus has .vectors array');
assert(
	corpus && corpus.vectors && corpus.vectors.length >= 12,
	`corpus has >= 12 vectors (got ${corpus?.vectors?.length ?? 0})`
);

// ─── 2. macOS corpus consumer test exists ────────────────────────────
const macosTestPath = path.join(MACOS, 'tests', 'meta', 'corpus', 'test_corpus_toml_coercion.lua');
assert(fs.existsSync(macosTestPath), 'macOS corpus test exists');
if (fs.existsSync(macosTestPath)) {
	const src = fs.readFileSync(macosTestPath, 'utf8');
	assert(src.includes('coercion_vectors.json'), 'macOS test opens coercion_vectors.json');
	assert(src.includes('config_overrides'), 'macOS test references config_overrides module');
}

// ─── 3. AHK corpus consumer test exists ──────────────────────────────
const ahkTestPath = path.join(WINDOWS, 'tests', 'meta', 'corpus', 'test_corpus_toml_coercion.ahk');
assert(fs.existsSync(ahkTestPath), 'AHK corpus test exists');
if (fs.existsSync(ahkTestPath)) {
	const src = fs.readFileSync(ahkTestPath, 'utf8');
	assert(src.includes('coercion_vectors.json'), 'AHK test opens coercion_vectors.json');
	assert(src.includes('TomlCoerceValue'), 'AHK test references TomlCoerceValue function');
}

// ─── 4. All 4 coercion sites still exist ─────────────────────────────

// macOS: settings/engine/overrides.lua exports M.coerce
const macosOverridePath = path.join(MACOS, 'settings', 'engine', 'overrides.lua');
assert(fs.existsSync(macosOverridePath), 'macOS config_overrides.lua exists');
if (fs.existsSync(macosOverridePath)) {
	const src = fs.readFileSync(macosOverridePath, 'utf8');
	assert(src.includes('function M.coerce'), 'macOS config_overrides.lua exports M.coerce');
	assert(
		src.includes('TomlCodec.decode'),
		'macOS config_overrides.lua delegates full-file parsing to the shared TOML codec'
	);
}

// AHK: config_shortcuts.ahk defines CS_CoerceValue
const csPath = path.join(WINDOWS, 'settings', 'engine', 'shortcuts.ahk');
assert(fs.existsSync(csPath), 'AHK config_shortcuts.ahk exists');
if (fs.existsSync(csPath)) {
	const src = fs.readFileSync(csPath, 'utf8');
	assert(src.includes('CS_CoerceValue('), 'AHK config_shortcuts.ahk defines CS_CoerceValue');
}

// AHK: toml_loader.ahk defines TomlCoerceValue
const tlPath = path.join(WINDOWS, 'core', 'text', 'engine', 'toml', 'loader.ahk');
assert(fs.existsSync(tlPath), 'AHK toml_loader.ahk exists');
if (fs.existsSync(tlPath)) {
	const src = fs.readFileSync(tlPath, 'utf8');
	assert(src.includes('TomlCoerceValue('), 'AHK toml_loader.ahk defines TomlCoerceValue');
}

// AHK: toml_config_loader.ahk defines TomlCoerceValueExt
const tclPath = path.join(WINDOWS, 'core', 'text', 'engine', 'toml', 'config_loader.ahk');
assert(fs.existsSync(tclPath), 'AHK toml_config_loader.ahk exists');
if (fs.existsSync(tclPath)) {
	const src = fs.readFileSync(tclPath, 'utf8');
	assert(
		src.includes('TomlCoerceValueExt('),
		'AHK toml_config_loader.ahk defines TomlCoerceValueExt'
	);
	assert(src.includes('same algorithm as CS_CoerceValue'), 'AHK comment admits same algorithm');
}

// ─── 5. Linux driver has no equivalent coercion bypass ───────────────
// The Linux driver uses toml_codec for all TOML parsing — there should
// be no hand-rolled coercion site in the Linux driver.
const linuxOverridePath = path.join(LINUX, 'updater', 'engine', 'config_overrides.lua');
assert(!fs.existsSync(linuxOverridePath), 'Linux has no config_overrides.lua (uses toml_codec)');

// The actual AHK consumer interpolates these two tokens in this same fixture.
// Backslashes must stay literal, while apostrophes rule out single delimiters.
const literalFixture = fs.readFileSync(
	path.join(WINDOWS, 'tests', 'fixtures', 'settings', 'paths_literal_string.toml.template'),
	'utf8'
);
const literalPaths = [
	'C:/plain/Ergopti/',
	"C:/fixture/O'Brien/café/Ergopti/",
	"C:\\notes\\O'Brien\\Ergopti\\"
];

/** Decodes the authored fixture after the consumer's exact token substitution. */
function decodeLiteralFixture(template, key, value) {
	return parse(template.replaceAll('__key__', key).replaceAll('__path__', value));
}

for (const key of ['ConfigDirPath', 'LogsDirPath']) {
	for (const value of literalPaths) {
		const label = `bootstrap literal fixture preserves ${key}: ${JSON.stringify(value)}`;
		try {
			const decoded = decodeLiteralFixture(literalFixture, key, value);
			assert(Object.keys(decoded).length === 1 && decoded[key] === value, label);
		} catch (error) {
			assert(false, `${label}: ${error.message}`);
		}
	}
	for (const [template, value] of [
		["__key__ = '__path__'\n", literalPaths[1]],
		['__key__ = "__path__"\n', literalPaths[2]]
	]) {
		let rejected = false;
		try {
			decodeLiteralFixture(template, key, value);
		} catch (error) {
			rejected = error instanceof TomlError;
		}
		assert(rejected, `strict bootstrap fixture rejects invalid raw delimiters for ${key}`);
	}
}

// ─── Summary ─────────────────────────────────────────────────────────
console.log(`\n${passed} passed, ${failed} failed`);
process.exit(failed > 0 ? 1 : 0);
