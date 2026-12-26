// tools/test/tools-codegen/m-s/prompt-builder-ahk.test.cjs

/**
 * ==============================================================================
 * MODULE: PromptBuilder AHK Generator Behaviour
 * DESCRIPTION:
 * Runs codegen-prompt-builder-ahk.cjs in a sandbox and checks the AutoHotkey it
 * writes: encoding, literals the parser accepts, the shared constants, the
 * configuration keys and defaults, and the formulas of the request parameters.
 * No AutoHotkey interpreter is used: these are properties of the text.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { REPO, sandbox } = require('../helpers/script-tree-icons.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/ai/codegen-prompt-builder-ahk.cjs`;
const OUT = `${repoPath('{ergoptia.windows}')}/_generated/prompt_builder.ahk`;
const CORE = `${repoPath('{ai}')}/engine/prediction/prompt_builder_core.lua`;

// ==================================
// ==================================
// ======= 1/ One generation ========
// ==================================
// ==================================

const box = sandbox((cleanup) => test.after(cleanup), [SCRIPT]);
const run = box.run(SCRIPT);
const bytes = fs.readFileSync(box.abs(OUT));
const text = bytes.toString('utf8').replace(/^\uFEFF/, '');
const lines = text.split('\n');
// Code without comment lines, so a rule quoted in a comment satisfies nothing.
const code = lines.filter((line) => !/^\s*;/.test(line)).join('\n');

/** The body of one class method, from its signature to its closing brace. */
function method(name) {
	const match = new RegExp(`\\n\\t${name}\\([^\\n]*\\) \\{\\n([\\s\\S]*?)\\n\\t\\}`).exec(code);
	assert.ok(match, `${name} is emitted as a class method`);
	return match[1];
}

// ======================================
// ======================================
// ======= 2/ File and syntax ===========
// ======================================
// ======================================

test('a run creates the missing folder and reports the written file', () => {
	assert.equal(run.status, 0, run.stderr);
	assert.ok(run.stdout.includes(`Written: ${path.normalize(OUT)}`));
});

test('the file is UTF-8 with one BOM and LF line endings', () => {
	assert.deepEqual([...bytes.subarray(0, 3)], [0xef, 0xbb, 0xbf]);
	assert.notEqual(bytes[3], 0xef);
	assert.equal(bytes.includes(0x0d), false);
});

test('the header names the file, its source and the refresh command', () => {
	assert.equal(lines[0], `; ${OUT}`);
	assert.match(text, /; AUTO-GENERATED — do not edit manually\n/);
	assert.ok(text.includes(`; Source: ${CORE}\n`));
	assert.ok(fs.existsSync(path.join(REPO, CORE)), 'the named source exists');
	assert.match(text, /; Run: npm run codegen:prompt-builder:ahk\n/);
	assert.match(code, /^#Requires AutoHotkey v2\.0$/m);
});

test('banner rules are exactly as wide as their titles', () => {
	const titles = lines
		.map((line, i) => [/^\t?; (=+ [^=].*? =+)$/.exec(line), i])
		.filter(([match]) => match);
	assert.deepEqual(
		titles.map(([match]) => match[1]),
		[
			'======= 1/ Module Constants =======',
			'======= 2/ PromptBuilder Class =======',
			'===== 2.1) Internal Helpers =====',
			'===== 2.2) Build ====='
		]
	);
	for (const [match, i] of titles) {
		const rule = lines[i].replace(match[1], '='.repeat(match[1].length));
		const rules = match[1].startsWith('=======') ? [-2, -1, 1, 2] : [-1, 1];
		for (const offset of rules) assert.equal(lines[i + offset], rule, match[1]);
	}
});

test('string literals use plain quotes and blocks are balanced', () => {
	// A backtick before a quote outside a string is invalid AutoHotkey.
	assert.doesNotMatch(code, /`"/);
	for (const [open, close] of ['{}', '()', '[]']) {
		const count = (c) => code.split(c).length - 1;
		assert.equal(count(open), count(close), `${open}${close}`);
	}
	assert.match(code, /\n\}$/);
});

// ======================================
// ======================================
// ======= 3/ Request parameters ========
// ======================================
// ======================================

test('every constant holds the value of the shared Lua core', () => {
	const lua = fs.readFileSync(path.join(REPO, CORE), 'utf8');
	const shared = [...lua.matchAll(/^M\.([A-Z_]+)\s*=\s*([\d.]+)/gm)].map((m) => [m[1], +m[2]]);
	const emitted = [...code.matchAll(/^global PB_([A-Z_]+)\s*:= ([\d.]+)$/gm)].map((m) => [
		m[1],
		+m[2]
	]);
	assert.equal(emitted.length, 10);
	assert.deepEqual(Object.fromEntries(emitted), Object.fromEntries(shared));
	for (const [name, value] of emitted)
		assert.match(text, new RegExp(`;   ${name}\\s+= ${value}(\\.0)?\\n`), `docstring ${name}`);
	for (const used of code.matchAll(/\bPB_[A-Z_]+\b/g))
		assert.ok(
			emitted.some(([name]) => `PB_${name}` === used[0]),
			`${used[0]} is declared`
		);
});

test('Build reads each configuration key with its documented default', () => {
	const reads = [...code.matchAll(/config\.Has\("(\w+)"\)\s*\? config\["(\w+)"\]\s*: (\S+)/g)];
	for (const [, has, get] of reads) assert.equal(has, get);
	assert.deepEqual(Object.fromEntries(reads.map((m) => [m[1], m[3]])), {
		max_words: '0',
		min_words: '1',
		num_predictions: '1',
		temperature: '0.1',
		auto_raise_temp: 'false',
		language: '"fr"',
		context_window_chars: '0'
	});
});

test('Build returns every parameter from its own computation', () => {
	const pairs = [...method('Build').matchAll(/^\t\t\t"(\w+)",\s+(.*?),?$/gm)];
	assert.deepEqual(Object.fromEntries(pairs.map((m) => [m[1], m[2]])), {
		context: 'context',
		context_tail: 'tail',
		max_tokens: 'this._ComputeMaxTokens(maxWords)',
		temperature: 'this._ComputeTemperature(temperature, numPredictions, autoRaise)',
		min_words: 'minWords',
		max_words: 'maxWords',
		language: 'language',
		num_predictions: 'numPredictions'
	});
	assert.match(method('Build'), /tail\s+:= this\._ExtractTail\(buffer\)/);
	assert.match(method('Build'), /context := this\._CapContext\(buffer, maxWords, ctxChars\)/);
});

test('the token budget, temperature and context formulas are emitted', () => {
	const budget = method('_ComputeMaxTokens');
	assert.match(budget, /!maxWords \|\| maxWords <= 0\) \{\n\t\t\treturn PB_DEFAULT_MAX_TOKENS\n/);
	assert.match(
		budget,
		/return Max\(PB_MIN_MAX_TOKENS, maxWords \* PB_WORDS_TO_TOKENS_RATIO \+ PB_TOKEN_BUDGET_OVERHEAD\)/
	);
	const heat = method('_ComputeTemperature');
	assert.match(heat, /autoRaise && numPredictions > 1/);
	assert.match(
		heat,
		/Min\(PB_TEMP_DIVERSITY_CAP, t \+ PB_TEMP_INCREMENT_PER_PRED \* \(numPredictions - 1\)\)/
	);
	assert.match(heat, /numPredictions = 1 && t <= PB_GREEDY_TEMP_THRESHOLD\) \{\n\t\t\tt := 0\n/);
	const cap = method('_CapContext');
	// The explicit character cap is decided first: it wins over max_words.
	assert.ok(cap.indexOf('ctxChars > 0') < cap.indexOf('!maxWords'));
	assert.match(cap, /return SubStr\(buffer, bufLenOverride - ctxChars \+ 1\)/);
	assert.match(cap, /Max\(PB_CONTEXT_MIN_CHARS, maxWords \* PB_CONTEXT_CHARS_PER_WORD\)/);
	assert.match(cap, /return SubStr\(buffer, bufLen - charLimit \+ 1\)$/);
	const tail = method('_ExtractTail');
	assert.match(tail, /\[" ", "`t", "`n", "`r"\]/);
	assert.match(tail, /Max\(1, total - PB_CONTEXT_TAIL_WORDS \+ 1\)/);
	assert.match(tail, /tail . " " . w/);
});

test('the committed adapter is what the generator writes, byte for byte', () => {
	assert.ok(bytes.equals(fs.readFileSync(path.join(REPO, OUT))));
});
