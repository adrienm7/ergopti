// tools/test/mutation/tools/bench-ahk/place-baseline-scripts.test.js

/**
 * ==============================================================================
 * MODULE: Baseline Bench Scripts Test
 * DESCRIPTION:
 * A checkout from before the split of the dev tools gets its own bench scripts at
 * their present place, their relative paths re-pointed; a later one is left alone.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import baseline from '../../../../dev/ahk/place-baseline-scripts.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const TOOLS = repoPaths.rel('tools');

/** A checkout holding some files, removed when the test ends. */
function checkout(t, files) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-baseline-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	for (const [name, text] of Object.entries(files)) {
		const file = path.join(root, TOOLS, name);
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, text);
	}
	return root;
}

test('an older checkout gets its scripts one folder down, and they still load', (t) => {
	// The layout before the split
	// move-folder: history-begin
	const root = checkout(t, {
		'lib/names.cjs': "module.exports = 'names';",
		'dev/lib/profile.cjs': "module.exports = 'profile';",
		'dev/ahk-reload-report.cjs': "module.exports = 'report';",
		'dev/bench-ahk-reload.cjs':
			"module.exports = [require('../lib/names.cjs'), require('./lib/profile.cjs'), require('./ahk-reload-report.cjs')];",
		'dev/doctor.cjs': 'other'
	});
	// move-folder: history-end
	assert.deepEqual(baseline.placeScripts(root), [
		`${TOOLS}/dev/ahk/ahk-reload-report.cjs`,
		`${TOOLS}/dev/ahk/bench-ahk-reload.cjs`
	]);
	const moved = path.join(root, TOOLS, 'dev/ahk/bench-ahk-reload.cjs');

	assert.deepEqual(createRequire(moved)(moved), ['names', 'profile', 'report']);
	assert.equal(fs.existsSync(path.join(root, TOOLS, 'dev/ahk/doctor.cjs')), false);
});

test('a checkout that has the folder is left alone', (t) => {
	const root = checkout(t, { 'dev/ahk/bench-ahk-reload.cjs': 'as it is' });
	assert.deepEqual(baseline.placeScripts(root), []);
	assert.equal(
		fs.readFileSync(path.join(root, TOOLS, 'dev/ahk/bench-ahk-reload.cjs'), 'utf8'),
		'as it is'
	);
});

test("a checkout whose scripts have the other spelling gets this commit's names", (t) => {
	const other = (name) =>
		name.includes('-') ? name.replaceAll('-', '_') : name.replaceAll('_', '-');
	const [reload, report] = ['bench-ahk-reload.cjs', 'ahk-reload-report.cjs'];
	const root = checkout(t, {
		[`dev/ahk/${other(report)}`]: "module.exports = 'report';",
		[`dev/ahk/${other(reload)}`]: `module.exports = require('./${other(report)}');`,
		'dev/ahk/bench-ahk-of-its-own.cjs': 'unknown here'
	});
	const placed = [report, reload].map((name) => `${TOOLS}/dev/ahk/${name}`);
	assert.deepEqual(baseline.placeScripts(root).sort(), placed);
	const moved = path.join(root, placed[1]);
	assert.equal(createRequire(moved)(moved), 'report');
	const unknown = path.join(root, TOOLS, 'dev/ahk/bench-ahk-of-its-own.cjs');
	assert.equal(fs.readFileSync(unknown, 'utf8'), 'unknown here');
	assert.deepEqual(baseline.placeScripts(root), [], 'a second call has nothing to place');
});
