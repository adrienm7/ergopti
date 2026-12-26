// tools/test/mutation/tools/diagnostics/apple-shortcuts-discover.test.js

/**
 * ==============================================================================
 * MODULE: Shortcuts Discovery Probe Mutation Runner
 * DESCRIPTION:
 * Runs the probe's own controlled suite with the process environment visible to
 * the probe's context: it evaluates the probe in a bare one, where a mutation
 * instrumentation cannot read which mutant is active.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import vm from 'node:vm';

import repoPaths from '../../../../lib/repo-paths.cjs';

const require = createRequire(import.meta.url);

test('the controlled suite of the Shortcuts discovery probe passes', (t) => {
	const createContext = vm.createContext;
	t.mock.method(vm, 'createContext', (sandbox, ...rest) =>
		createContext(Object.assign(sandbox, { process: { env: process.env } }), ...rest)
	);
	const lines = [];
	t.mock.method(process.stdout, 'write', (line) => lines.push(line) > 0);
	require(
		path.join(repoPaths.abs('tools'), 'diagnostics', 'apple_shortcuts_probe', 'test_probe.cjs')
	);
	assert.ok(lines.filter((line) => String(line).startsWith('ok ')).length > 0);
});
