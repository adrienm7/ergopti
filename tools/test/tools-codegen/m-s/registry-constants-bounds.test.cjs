// tools/test/tools-codegen/m-s/registry-constants-bounds.test.cjs

/**
 * ==============================================================================
 * MODULE: Registry Constants Codegen Bound Tests
 * DESCRIPTION:
 * Runs codegen-registry-constants.cjs on the committed timing registry with one
 * value changed: the shortest and longest durations it accepts, the first it
 * refuses, and the files it says it wrote.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const toml = require('smol-toml');
const { REPO, sandbox } = require('../helpers/script-tree-lua.cjs');

const SCRIPT = 'app/codegen-registry-constants.cjs';
const SRC = `${repoPath('{ergoptia}')}/src`;
const SOURCE = `${SRC}/_shared/core/timing/data/constants.toml`;
const MAX_MS = 4294967;

const registry = () => toml.parse(fs.readFileSync(path.join(REPO, SOURCE), 'utf8'));

/** Runs the generator on the registry after `edit`. */
function generate(t, edit = () => {}) {
	const value = registry();
	edit(value);
	const box = sandbox(t, [SCRIPT], {
		[SOURCE]: toml.stringify(value),
		[`${SRC}/macos/_generated/.keep`]: '',
		[`${SRC}/windows/_generated/.keep`]: '',
		[`${SRC}/linux/_generated/.keep`]: ''
	});
	const launcher = `${SRC}/macos/launcher/Sources`;
	for (const folder of fs.readdirSync(path.join(REPO, launcher)))
		box.write(`${launcher}/${folder}/.keep`, '');
	return box.run(SCRIPT);
}

const BOUNDED = [
	['llm', 'managed_proxy_probe_timeout_ms'],
	['ui', 'user_quit_deadline_ms'],
	['ui', 'quit_handshake_margin_ms']
];

test('each bounded duration accepts one millisecond and the longest it can carry', (t) => {
	for (const [section, key] of BOUNDED)
		for (const value of [1, MAX_MS]) {
			const run = generate(t, (r) => (r[section][key] = value));
			assert.equal(run.status, 0, `${key} = ${value}: ${run.stderr}`);
		}
});

test('each bounded duration refuses one millisecond more than the longest', (t) => {
	for (const [section, key] of BOUNDED) {
		const run = generate(t, (r) => (r[section][key] = MAX_MS + 1));
		assert.equal(run.status, 1, key);
		assert.ok(
			run.stderr.endsWith(
				`[${section}].${key} must be an integer from 1 to ${MAX_MS} milliseconds.\n`
			),
			run.stderr
		);
	}
});

test('the run names each file it wrote from the repository root', (t) => {
	const { limits, launcher } = registry();
	const run = generate(t);
	assert.equal(run.status, 0, run.stderr);
	const count = Object.keys(limits).length;
	const lines = run.stdout.trimEnd().split('\n');
	assert.equal(lines[0], `[OK] ${SRC}/macos/_generated/registry_limits.lua (${count} limit(s))`);
	assert.equal(lines[1], `[OK] ${SRC}/windows/_generated/registry_limits.ahk (${count} limit(s))`);
	assert.equal(
		lines[2],
		`[OK] ${SRC}/linux/_generated/launch_timings.sh (the Linux relaunch bound)`
	);
	assert.ok(lines[3].startsWith(`[OK] ${SRC}/macos/launcher/Sources/`), lines[3]);
	assert.ok(lines[3].endsWith(` (${Object.keys(launcher).length + 3} duration(s))`), lines[3]);
});
