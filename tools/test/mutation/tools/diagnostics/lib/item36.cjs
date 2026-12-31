// tools/test/mutation/tools/diagnostics/lib/item36.cjs

/**
 * ==============================================================================
 * MODULE: Item 36 Transcript Fixtures
 * DESCRIPTION: The passing item 36 transcript, its frame builders and line editors.
 * ==============================================================================
 */
'use strict';

const assert = require('node:assert/strict');
const h = require('./harness.cjs');
const { BUNDLE } = h;
const { ITEM36 } = require('./repo-scoped.cjs');
const evidence = h.fresh('macos/xctest/item36_xctest_evidence.cjs');

const NAMES = Object.entries(ITEM36).flatMap(([s, m]) => m.map((x) => h.caseName(s, x)));
const PASSING = () => h.run(ITEM36);
const errorsOf = (lines, script = 0, tee = 0) =>
	evidence.evaluate(h.text(lines), script, tee).errors;

/** Line lookup helpers over a passing transcript. */
const index = (lines, needle) => {
	const at = lines.findIndex((line) => line.includes(needle));
	assert(at >= 0, needle);
	return at;
};
const edit = (needle, change) => {
	const lines = PASSING();
	const at = index(lines, needle);
	lines.splice(at, 1, ...[change(lines[at])].flat());
	return errorsOf(lines);
};
const insert = (before, ...added) => {
	const lines = PASSING();
	lines.splice(index(lines, before), 0, ...added);
	return errorsOf(lines);
};

const [A, B] = NAMES;
const STAGING = 'ReleaseArchiveStagingTests';
const HOMEBREW = 'HomebrewArchiveAcceptanceTests';
const ROOT = 'Selected tests';
const opening = (name) => h.SUITE_LINE(name, 'started');
const closing = (name, verdict = 'passed') => h.SUITE_LINE(name, verdict);
const started = (name) => `Test Case '${name}' started.`;
const passed = (name) => `Test Case '${name}' passed (0.001 seconds).`;

module.exports = {
	evidence,
	ITEM36,
	NAMES,
	PASSING,
	errorsOf,
	index,
	edit,
	insert,
	A,
	B,
	STAGING,
	HOMEBREW,
	ROOT,
	BUNDLE,
	opening,
	closing,
	started,
	passed
};
