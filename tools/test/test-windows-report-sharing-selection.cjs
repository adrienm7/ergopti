// tools/test/test-windows-report-sharing-selection.cjs

/**
 * Keep the Windows replay selection of the report-sharing tests true to the
 * AutoHotkey sources. The readable report port, the configuration default
 * filter, the pasted-report bound and the issue-link budget were reviewed from
 * source only; .github/ci/ahk-replay/windows-report-sharing-20261124.json
 * names their tests so a dispatch of the Windows test replay runs them on a
 * runner. The replay refuses a filter whose count differs on the runner, so
 * this check finds the same mismatch here, before a dispatch is spent: every
 * filter must match exactly the declared number of Test("...") names in
 * static/ergopti_plus/windows/tests, and the total must add up.
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '..', '..');
const TESTS = path.join(ROOT, 'static/ergopti_plus/windows/tests');
const SELECTION = path.join(ROOT, '.github/ci/ahk-replay/windows-report-sharing-20261124.json');

/** @returns {string[]} Every .ahk file below a directory. */
function ahkFiles(directory) {
	return fs.readdirSync(directory, { withFileTypes: true }).flatMap((entry) => {
		const full = path.join(directory, entry.name);
		if (entry.isDirectory()) return ahkFiles(full);
		return entry.name.endsWith('.ahk') ? [full] : [];
	});
}

const names = [];
for (const file of ahkFiles(TESTS)) {
	const text = fs.readFileSync(file, 'utf8');
	for (const match of text.matchAll(/^Test\("((?:[^"\\]|\\.|"")*)"/gm)) {
		names.push(match[1].toLowerCase());
	}
}
assert.ok(names.length > 1000, `the scan found the suite's tests (${names.length})`);

const selection = JSON.parse(fs.readFileSync(SELECTION, 'utf8'));
let total = 0;
const seen = new Set();
for (const filter of selection.filters) {
	const needle = filter.contains.toLowerCase();
	assert.ok(!seen.has(needle), `duplicate filter ${needle}`);
	seen.add(needle);
	const matched = names.filter((name) => name.includes(needle));
	assert.equal(
		matched.length,
		filter.expected_count,
		`filter ${needle} matches ${matched.length} test(s)`
	);
	total += filter.expected_count;
}
assert.equal(total, selection.expected_count, 'the filter counts add up to the selection total');

console.log(`[OK] the report-sharing replay selection matches ${total} AutoHotkey tests by name.`);
