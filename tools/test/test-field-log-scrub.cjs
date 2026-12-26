#!/usr/bin/env node
// tools/test/test-field-log-scrub.cjs

/**
 * ==============================================================================
 * MODULE: Field Log Scrubber Tests
 * DESCRIPTION:
 * A field report is pushed to a public repository, so tools/dev/field-report/field-log-scrub.py
 * must remove the user's typed text from every driver's log. The lines below are
 * built from the log templates of the driver sources, read here: a template that
 * changes fails this gate, because the scrubber matches its spelling. No line comes
 * from a real log: every value is a canary.
 *
 * Also pins the collectors: the Windows and Linux ones copy logs through the
 * scrubber only, and read the digests from the scrubbed copies.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { reportNotExecuted } = require('./lib/host-capabilities.cjs');

const ROOT = path.resolve(__dirname, '../..');
const SCRUB = path.join(ROOT, 'tools/dev/field-report/field-log-scrub.py');
const BUNDLED = path.join(ROOT, 'apps/ergoptia/src/_shared/hotstrings/data/catalogue');
const WINDOWS = path.join(ROOT, 'apps/ergoptia/src/windows');
const LINUX = path.join(ROOT, 'apps/ergoptia/src/linux');
const CANARY = 'TYPEDCANARY';
const STAMP = '2026-10-30 10:00:00:000';

/**
 * One log template, read from its source so that a changed spelling fails here.
 * @param {string} driver The driver folder.
 * @param {string} file The source file, relative to it.
 * @param {string} template The template as the source writes it.
 * @param {string[]} values What each placeholder receives.
 * @param {string} [expected] A fragment the scrubbed line must still hold.
 */
const CASES = [
	[
		WINDOWS,
		'hotstrings/engine/matcher/inputhook.ahk',
		"DBG calling TooltipShow: {1} item(s), first='{2}'.",
		['1', CANARY],
		'1 item(s)'
	],
	[
		WINDOWS,
		'ai/engine/api_ollama/ollama_streaming.ahk',
		'Prediction received ({1} chars): «{2}».',
		['11', CANARY],
		'(11 chars)'
	],
	[
		WINDOWS,
		'ai/engine/api_ollama/ollama_streaming.ahk',
		'Ollama returned an empty prediction (parse miss). Body: «{1}».{2}',
		[CANARY, ` Payload: «${CANARY}».`],
		'parse miss'
	],
	[
		WINDOWS,
		'ai/engine/api/parser.ahk',
		'ProcessPrediction crashed on model output — variant dropped: {1} | block: «{2}».',
		['boom', CANARY],
		'boom'
	],
	[
		WINDOWS,
		'ai/engine/api_ollama/ollama_payload.ahk',
		'JSON parse failed in ChatResponse: {1}. Raw (200c): {2}',
		['boom', CANARY],
		'boom'
	],
	[
		WINDOWS,
		'shortcuts/engine/win.ahk',
		"Opening the selected {1} '{2}'…",
		['url', CANARY],
		'selected url'
	],
	[
		WINDOWS,
		'shortcuts/engine/win.ahk',
		"Handed the selected {1} '{2}' to the shell.",
		['path', CANARY],
		'to the shell.'
	],
	[
		WINDOWS,
		'shortcuts/engine/win.ahk',
		"Registry navigation to '{1}' did not launch Regedit.",
		[CANARY],
		'did not launch'
	],
	[
		WINDOWS,
		'metrics/engine/journal/hotstring_log.ahk',
		"KL_LogHotstring: trigger='{1}' cat='{2}' sec='{3}' init={4}",
		[CANARY, 'c', 's', '1'],
		"cat='c'"
	],
	[
		WINDOWS,
		'hotstrings/engine/matcher/inputhook.ahk',
		"Fire-log drain failed for trigger '{1}': {2}.",
		[CANARY, 'boom'],
		': boom.'
	],
	[
		LINUX,
		'hotstrings/engine/injector.lua',
		"Cannot deliver '%s' — not typable on this layout and no clipboard route.",
		[CANARY],
		'not typable'
	],
	[
		LINUX,
		'hotstrings/engine/injector.lua',
		"Cannot deliver '%s' before erasing its trigger: %s.",
		[CANARY, 'boom'],
		'before erasing'
	],
	[
		LINUX,
		'hotstrings/engine/injector.lua',
		"inject(): bc=%d text='%s'…",
		['3', `${CANARY}'…\n${CANARY} second line`],
		'inject(): bc=3 '
	],
	[
		LINUX,
		'shortcuts/engine/wrap_on_type.lua',
		"PRIMARY unchanged since the selection window opened — typing '%s'.",
		[CANARY],
		'selection window opened'
	]
];

/** Fills a template's {n}, %s or %d placeholders with values. */
function render(template, values) {
	let next = 0;
	return template.replace(/\{(\d+)\}|%[sd]/g, (_, index) =>
		index ? values[Number(index) - 1] : values[next++]
	);
}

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
	reportNotExecuted('field log scrubber', 'no Python interpreter runs on this host');
	process.exit(0);
}

/** Scrubs a log's text through the real script; returns the copy's bytes. */
function runScrub(text) {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-scrub-'));
	try {
		const source = path.join(dir, 'source.log');
		const target = path.join(dir, 'target.log');
		fs.writeFileSync(source, text);
		const run = spawnSync(python, [SCRUB, source, target, BUNDLED], { encoding: 'utf8' });
		assert.equal(run.status, 0, run.stderr);
		return fs.readFileSync(target, 'utf8');
	} finally {
		fs.rmSync(dir, { recursive: true, force: true });
	}
}

let checks = 0;
function check(name, body) {
	body();
	checks++;
	console.log(`PASS ${name}`);
}

// The driver no longer writes the character, but a machine's older logs still hold it.
for (const head of ['OnChar error', 'UIA wrap error'])
	check(`no typed text survives in an older log: ${head}`, () => {
		const copy = runScrub(`${STAMP} [ERROR] [PrefixWatcher] ${head} for char '${CANARY}': boom.\n`);
		assert(!copy.includes(CANARY) && copy.includes(': boom.'), copy);
	});

for (const [driver, file, template, values, kept] of CASES) {
	check(`no typed text survives: ${template}`, () => {
		const source = fs.readFileSync(path.join(driver, file), 'utf8');
		assert(source.includes(template), `${file} no longer spells: ${template}`);
		const line = `${STAMP} [DEBUG] [Tag] ${render(template, values)}`;
		const copy = runScrub(`${line}\n`);
		assert(!copy.includes(CANARY), copy);
		assert(copy.startsWith(`${STAMP} [DEBUG] [Tag] `), 'the record keeps its prefix');
		if (kept) assert(copy.includes(kept), `the scrubbed line keeps "${kept}": ${copy}`);
	});
}

// A crash report keeps its log tail on one line, its line breaks written "\\n": the
// text typed in any record of it must go, whichever record comes first.
check('a serialized log tail keeps no typed text, whatever record comes first', () => {
	const records = CASES.map(([, , template, values]) => render(template, values)).concat(
		`Auto-expand: '${CANARY}' → '${CANARY}'.`,
		`Terminator-expand: '${CANARY}' → '${CANARY}'.`,
		`#1 STREAM_PROMPT (9 chars) -> ${CANARY}`,
		`#1 STREAM chunk (9 bytes): '${CANARY}'`,
		'Config loaded in 12 ms.'
	);
	const lines = [];
	for (const first of records) {
		for (const second of records) {
			lines.push(
				`${STAMP} [ERROR] [crash] "log_tail": "${STAMP} [DEBUG] [A] ${first}\\n${STAMP} [DEBUG] [B] ${second}",`
			);
		}
	}
	const copy = runScrub(`${lines.join('\n')}\n`);
	const leaked = copy.split('\n').filter((line) => line.includes(CANARY));
	assert.equal(leaked.length, 0, `${leaked.length} lines keep typed text, first: ${leaked[0]}`);
});

// The same report as the drivers write it: a pretty JSON document, the log tail
// one of its values
check('a crash report of a driver keeps no typed text', () => {
	const tails = {
		macos: [
			`Terminator-expand: '${CANARY}' → '${CANARY}'.`,
			`#1 STREAM chunk (9 bytes): '${CANARY}'`
		],
		linux: [`inject(): bc=3 text='${CANARY}'`, `Auto-expand: '${CANARY}' → '${CANARY}'.`]
	};
	for (const [driver, records] of Object.entries(tails)) {
		const tail = records.map((record) => `${STAMP} [DEBUG] [x] ${record}`).join('\n');
		const report = JSON.stringify({ driver, error_msg: 'boom', log_tail: tail }, null, 2);
		const copy = runScrub(`${report}\n`);
		assert(!copy.includes(CANARY), copy);
		assert(copy.includes('"error_msg": "boom"'), copy);
	}
});

check('the continuation of a withheld multi-line body goes with it', () => {
	const copy = runScrub(
		`${STAMP} [INFO] [LLM.ollama] Prediction received (40 chars): «${CANARY} first\n` +
			`${CANARY} second\n\n${CANARY} third».\n` +
			`${STAMP} [INFO] [Next] the next record stays\n` +
			'===== 2026-10-30 10:00:00:000 session opened =====\n'
	);
	assert(!copy.includes(CANARY), copy);
	assert(copy.includes('[Next] the next record stays'), copy);
	assert(copy.includes('session opened'), copy);
});

check('a multi-line stack of an ordinary record is kept', () => {
	const copy = runScrub(`${STAMP} [ERROR] [Tag] boom\nstack line 1\n`);
	assert(copy.includes('stack line 1'), copy);
});

check('the macOS spellings stay scrubbed', () => {
	const copy = runScrub(
		`${STAMP} [DEBUG] [expander] Auto-expand: '${CANARY}' → '${CANARY}'.\n` +
			`${STAMP} [DEBUG] [llm] [ollama] #1 STREAM_PROMPT (9 chars) -> ${CANARY}\n` +
			`${STAMP} [DEBUG] [llm] [mlx] #1 STREAM chunk (9 bytes): '${CANARY}'\n`
	);
	assert(!copy.includes(CANARY), copy);
	assert(copy.includes('<personal trigger> → <personal>.'), copy);
});

check('a bundled trigger is public and stays named', () => {
	const toml = fs.readFileSync(path.join(BUNDLED, 'french/autocorrection.toml'), 'utf8');
	const match = /^"?([a-zé]{3,})"? = \{ *output/m.exec(toml);
	assert(match, 'a bundled trigger is needed for this check');
	const copy = runScrub(
		`${STAMP} [DEBUG] [WPMWidget] KL_LogHotstring: trigger='${match[1]}' cat='c' sec='s' init=1\n`
	);
	assert(copy.includes(`trigger='${match[1]}'`), copy);
});

check('a log with CRLF and a BOM is scrubbed and stored as LF', () => {
	const copy = runScrub(
		`﻿${STAMP} [DEBUG] [PrefixWatcher] DBG calling TooltipShow: 1 item(s), first='${CANARY}'.\r\n` +
			`${STAMP} [INFO] [Tag] kept\r\n`
	);
	assert(!copy.includes(CANARY), copy);
	assert(!copy.includes('\r'), 'a report is stored with LF');
	assert(!copy.startsWith('﻿'), 'the BOM does not travel');
});

check('the collectors copy logs through the scrubber only', () => {
	const windows = fs.readFileSync(
		path.join(ROOT, 'tools/dev/field-report/collect-windows-field-report.ps1'),
		'utf8'
	);
	assert.doesNotMatch(windows, /Copy-Item -LiteralPath \$Source/, 'a raw copy of a log');
	assert.match(windows, /Copy-ScrubbedLog \$Source/);
	assert.match(windows, /\$DayLog = Join-Path \$script:Out /, 'the digests read the scrubbed copy');
	assert.match(windows, /hotstring-collisions\.py/);
	assert.match(
		windows,
		/\$Rerun \+= @\('-ConfigDir', \$ConfigDir\)/,
		'the updated collector keeps the folder'
	);
	const linux = fs.readFileSync(
		path.join(ROOT, 'tools/dev/field-report/collect-linux-field-report.sh'),
		'utf8'
	);
	assert.doesNotMatch(linux, /\bcp "\$\{f\}"/, 'a raw copy of a log');
	assert.match(linux, /scrub_log "\$\{f\}"/);
	assert.match(linux, /day_logs\+=\("\$\{out\}\//, 'the digests read the scrubbed copy');
	assert.match(linux, /hotstring-collisions\.py/);
});

console.log(`[OK] field log scrubber (${checks} checks).`);
