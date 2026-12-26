// tools/test/test-log-export-contract.cjs

/**
 * ==============================================================================
 * MODULE: Log Export Contract
 * DESCRIPTION:
 * Holds the shared data behind « Export the logs (zip) » together: the
 * generated driver copies of _shared/core/logger/data/log_export.toml match it,
 * every scrub rule is exercised by a vector of
 * _shared/tests/corpus/logger/log_export_vectors.json, and the field report's
 * own scrubber (tools/dev/field-report/field-log-scrub.py) withholds every secret those
 * vectors list. The Lua and AutoHotkey suites replay the same vectors through
 * the runtime ports.
 *
 * ROOT CAUSE ENCODED:
 * The exported archive leaves the machine like a field report, but the drivers
 * cannot run the Python scrubber. A runtime rule set that drifted from it, or a
 * rule no vector exercises, would ship typed text without any test noticing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const toml = require('smol-toml');
const { reportNotExecuted } = require('./lib/host-capabilities.cjs');
const { appPath } = require('../lib/paths.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const SOURCE = appPath('_shared/core/logger/data/log_export.toml');
const VECTORS = appPath('_shared/tests/corpus/logger/log_export_vectors.json');
const SCRUB = path.join(ROOT, 'tools/dev/field-report/field-log-scrub.py');
const BUNDLED = appPath('_shared/hotstrings/data/catalogue');

const data = toml.parse(fs.readFileSync(SOURCE, 'utf8'));
const vectors = JSON.parse(fs.readFileSync(VECTORS, 'utf8'));

let checks = 0;
function check(name, body) {
	body();
	checks++;
	console.log(`  ok   ${name}`);
}

check('the generated Lua and AutoHotkey data carry every declared rule', () => {
	const lua = fs.readFileSync(appPath('_shared/core/logger/engine/log_export_data.lua'), 'utf8');
	const ahk = fs.readFileSync(appPath('windows/_generated/log_export_data.ahk'), 'utf8');
	assert(lua.includes(`days = ${data.archive.days},`), 'Lua days');
	assert(ahk.includes(`"days", ${data.archive.days},`), 'AHK days');
	for (const rule of data.scrub.rules) {
		const luaRow = `{ marker = ${JSON.stringify(rule.marker)}, cut = ${JSON.stringify(rule.cut)} }`;
		const ahkRow = `Map("marker", ${JSON.stringify(rule.marker)}, "cut", ${JSON.stringify(rule.cut)})`;
		assert(lua.includes(luaRow), `Lua is missing ${luaRow}; run npm run codegen:log-export`);
		assert(ahk.includes(ahkRow), `AHK is missing ${ahkRow}; run npm run codegen:log-export`);
	}
	assert.equal(lua.split('{ marker = ').length - 1, data.scrub.rules.length, 'Lua rule count');
	assert.equal(ahk.split('Map("marker", ').length - 1, data.scrub.rules.length, 'AHK rule count');
});

check('every scrub rule is exercised by a vector, and every vector lists what it hides', () => {
	assert(vectors.scrub.length >= 10, 'the corpus must hold its scrub vectors');
	const inputs = vectors.scrub.map((v) => v.input.join('\n')).join('\n');
	const unexercised = data.scrub.rules
		.map((r) => r.marker)
		.filter((marker) => !inputs.includes(marker));
	// A rule nobody exercises can stop matching without a red test anywhere.
	assert.deepEqual(unexercised, [], 'every scrub rule needs a vector');
	for (const vector of vectors.scrub) {
		for (const secret of vector.secrets) {
			assert(
				vector.input.join('\n').includes(secret),
				`${vector.name}: ${secret} is not in its input`
			);
			assert(!vector.expected.join('\n').includes(secret), `${vector.name}: ${secret} is expected`);
		}
	}
	assert(
		vectors.scrub.some((v) => v.secrets.length === 0),
		'a vector must prove that an ordinary record is kept'
	);
});

// Markers no source line spells as one literal: why each one still belongs.
const UNSPELLED = {
	"Repeat feature: repeated '": 'logs of earlier versions',
	"# roll: last sent '": 'logs of earlier versions',
	"Script shortcut key after '": 'logs of earlier versions',
	'wrap key=': 'logs of earlier versions',
	'KEEP: keystroke ': 'logs of earlier versions',
	'DISMISS: keystroke ': 'logs of earlier versions',
	'Invalid active wrap pair for key ': 'logs of earlier versions',
	'OnChar error for char ': 'logs of earlier versions',
	'UIA wrap error for char ': 'logs of earlier versions',
	'[LLM] Synthetic ': 'the reason is composed by the caller',
	'HSE.Dispatch detail: ': 'the segment name is an argument'
};

/** Every Lua and AutoHotkey source a driver runs, without tests or generated data. */
function driverSources() {
	const texts = [];
	const walk = (folder) => {
		for (const entry of fs.readdirSync(folder, { withFileTypes: true })) {
			const child = path.join(folder, entry.name);
			if (entry.isDirectory()) {
				if (!['tests', '_generated', 'node_modules'].includes(entry.name)) walk(child);
			} else if (/\.(lua|ahk)$/.test(entry.name) && entry.name !== 'log_export_data.lua') {
				texts.push(fs.readFileSync(child, 'utf8'));
			}
		}
	};
	for (const driver of ['_shared', 'windows', 'macos', 'linux']) walk(appPath(driver));
	return texts;
}

check('every scrub marker is still spelled by a log message', () => {
	const sources = driverSources();
	const spelled = (marker) => sources.some((text) => text.includes(marker));
	const rules = data.scrub.rules.map((rule) => rule.marker);
	const stale = rules.filter((marker) => !(marker in UNSPELLED) && !spelled(marker));
	// A reworded message leaves its rule matching nothing, and its text exported.
	assert.deepEqual(stale, [], 'these markers no longer match any message');
	const unused = Object.keys(UNSPELLED).filter(
		(marker) => !rules.includes(marker) || spelled(marker)
	);
	assert.deepEqual(unused, [], 'these exemptions are no longer needed');
});

check('the selection vectors never select a retired topical file', () => {
	const appDirs = toml.parse(
		fs.readFileSync(appPath('_shared/core/fs/data/paths/app_dirs.toml'), 'utf8')
	);
	const retired = new Set(appDirs.logs.files.retired_topical_logs);
	const offered = vectors.selection.flatMap((v) => v.logs).filter((n) => retired.has(n));
	assert(offered.length >= 2, 'the vectors must offer retired topical files to the selection');
	for (const vector of vectors.selection) {
		for (const entry of vector.expected) assert(!retired.has(entry.name), vector.name);
	}
});

/** The first interpreter that really runs: Windows has a python3 Store stub. */
function findPython() {
	for (const name of ['python3', 'python']) {
		const probe = spawnSync(name, ['--version'], { encoding: 'utf8' });
		if (probe.status === 0) return name;
	}
	return null;
}

const python = findPython();
if (!python) {
	reportNotExecuted('log export scrub cross-check', 'no Python interpreter runs on this host');
} else {
	check('the field report scrubber knows every marker the drivers cut at', () => {
		// The script's own expression answers, whatever way its literals are quoted.
		const program = [
			'import importlib.util, json, sys',
			"spec = importlib.util.spec_from_file_location('scrub', sys.argv[1])",
			'module = importlib.util.module_from_spec(spec)',
			'spec.loader.exec_module(module)',
			'markers = json.loads(sys.stdin.read())',
			'print(json.dumps([m for m in markers if not module.MARKER.fullmatch(m)]))'
		].join('\n');
		const run = spawnSync(python, ['-I', '-B', '-X', 'utf8', '-c', program, SCRUB], {
			encoding: 'utf8',
			input: JSON.stringify(data.scrub.rules.map((r) => r.marker))
		});
		assert.equal(run.status, 0, run.stderr);
		const unknown = JSON.parse(run.stdout);
		assert.deepEqual(unknown, [], 'add these markers to MARKERS in field-log-scrub.py');
	});

	check('the field report scrubber withholds every secret the vectors list', () => {
		const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-log-export-'));
		try {
			for (const vector of vectors.scrub) {
				const source = path.join(dir, 'source.log');
				const target = path.join(dir, 'target.log');
				fs.writeFileSync(source, vector.input.join('\n') + '\n');
				const run = spawnSync(python, ['-I', SCRUB, source, target, BUNDLED], {
					encoding: 'utf8'
				});
				assert.equal(run.status, 0, run.stderr);
				const copy = fs.readFileSync(target, 'utf8');
				for (const secret of vector.secrets) {
					assert(!copy.includes(secret), `${vector.name}: field-log-scrub.py keeps ${secret}`);
				}
			}
		} finally {
			fs.rmSync(dir, { recursive: true, force: true });
		}
	});
}

console.log(`[OK] log export contract: ${checks} check(s).`);
