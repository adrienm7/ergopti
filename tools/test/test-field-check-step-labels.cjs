// tools/test/test-field-check-step-labels.cjs

/**
 * ==============================================================================
 * MODULE: Field Check Step Labels Exist
 * DESCRIPTION:
 * Every step id the field checks of the three drivers spell as a literal has
 * its label (field_check.step.<id>) in every locale, unless a step family
 * (_shared/diagnostics/engine/field_check/report.lua STEP_FAMILIES) labels it.
 *
 * THE GAP THIS CLOSES:
 * A step label is looked up at run time from a key built from the step id, so
 * no gate that reads literal keys in the code saw it. The macOS day-log signals
 * shipped nineteen steps without a label: the report showed their raw keys and
 * the log carried one « No translation for field_check.step.log_… » warning per
 * step (field report 2026-12-19). This scan reads the steps where they are
 * declared: report.step("<id>", …), ComposerCheck_Step(…, "<id>", …) and the
 * { step = "<id>" } tables of the signal lists.
 *
 * USAGE: node tools/test/test-field-check-step-labels.cjs
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');

// The shared driver folder's anchor, found by its role so its product name stays out.
const SHARED_ID = Object.keys(repoPaths.manifest.anchors).find((id) => id.endsWith('.shared'));

const root = path.resolve(__dirname, '../..');
const drivers = path.dirname(repoPaths.abs(SHARED_ID));
const localesDir = path.join(drivers, '_shared/core/i18n/data/locales');
const reportLua = fs.readFileSync(
	path.join(drivers, '_shared/diagnostics/engine/field_check/report.lua'),
	'utf8'
);

/** The step families, as Lua patterns turned into regular expressions. */
const familyBlock = /M\.STEP_FAMILIES = \{([\s\S]*?)\n\}/.exec(reportLua);
assert.ok(familyBlock, 'report.lua must declare M.STEP_FAMILIES');
const families = [...familyBlock[1].matchAll(/pattern = "([^"]+)"/g)].map(
	(match) => new RegExp(match[1].replace(/%d/g, '\\d').replace(/%/g, '\\'))
);
assert.ok(families.length >= 5, 'the step families must be read');

/** Source files that run field checks, tests excluded. */
function sources(dir, extension) {
	const found = [];
	for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
		const full = path.join(dir, entry.name);
		if (entry.isDirectory()) {
			if (entry.name !== 'tests') found.push(...sources(full, extension));
		} else if (entry.name.endsWith(extension)) found.push(full);
	}
	return found;
}

// A literal followed by a concatenation (`"host_" .. key`, `"x_" . Name`) is a family's prefix, not a step.
const DECLARATIONS = [
	/\breport\.step\(\s*"([a-z0-9_]+)"(?!\s*\.)/g,
	/\{\s*step\s*=\s*"([a-z0-9_]+)"(?!\s*\.)/g,
	/ComposerCheck_Step\([^,]+,\s*"([a-z0-9_]+)"(?!\s*\.)/g
];
const steps = new Map();
for (const [dir, extension] of [
	['macos/diagnostics', '.lua'],
	['linux/diagnostics', '.lua'],
	['_shared/diagnostics', '.lua'],
	['_shared/core/network', '.lua'],
	['windows/diagnostics', '.ahk']
]) {
	for (const file of sources(path.join(drivers, dir), extension)) {
		const text = fs.readFileSync(file, 'utf8');
		for (const pattern of DECLARATIONS) {
			for (const match of text.matchAll(pattern)) {
				if (!steps.has(match[1])) steps.set(match[1], path.relative(root, file));
			}
		}
	}
}
assert.ok(steps.size > 200, `the scan must see the field check steps (saw ${steps.size})`);
assert.ok(steps.has('log_start_rollbacks'), 'the scan must read the signal tables');

const failures = [];
for (const file of fs.readdirSync(localesDir).filter((name) => name.endsWith('.json'))) {
	const catalogue = JSON.parse(fs.readFileSync(path.join(localesDir, file), 'utf8'));
	for (const [id, where] of steps) {
		if (families.some((family) => family.test(id))) continue;
		if (typeof catalogue[`field_check.step.${id}`] !== 'string') {
			failures.push(`${file}: field_check.step.${id} (step of ${where})`);
		}
	}
}
assert.deepEqual(failures, [], 'field check steps without a label:\n' + failures.join('\n'));
console.log(`[OK] field check step labels: ${steps.size} literal steps labelled in every locale.`);
