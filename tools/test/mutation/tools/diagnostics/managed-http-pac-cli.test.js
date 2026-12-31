// tools/test/mutation/tools/diagnostics/managed-http-pac-cli.test.js

/**
 * ==============================================================================
 * MODULE: Managed HTTP PAC Command Line Tests
 * DESCRIPTION: The command line of managed_http_pac_xctest_evidence.cjs.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const h = require('./lib/harness.cjs');
const { PASSING, judge } = require('./lib/managed-pac.cjs');

test('the command line writes the verdict and reports it', (t) => {
	const directory = h.tmp(t);
	const log = h.write(directory, 'log', h.text(PASSING()));
	const out = directory + '/v.json';
	const good = h.cli('macos/xctest/managed_http_pac_xctest_evidence.cjs', [log, '0', '0', out]);
	assert.equal(good.status, 0);
	assert.equal(good.stdout, 'PAC_XCTEST qualified=true cases=14/14 swift=0 capture=0\n');
	assert.equal(fs.readFileSync(out, 'utf8'), JSON.stringify(judge(PASSING()), null, 2) + '\n');
	const bad = h.cli('macos/xctest/managed_http_pac_xctest_evidence.cjs', [log, '5', '6', out]);
	assert.equal(bad.status, 5);
	assert.equal(bad.stdout, 'PAC_XCTEST qualified=false cases=14/14 swift=5 capture=6\n');
});

test('the command line refuses other argument shapes', (t) => {
	const directory = h.tmp(t);
	const log = h.write(directory, 'log', h.text(PASSING()));
	const four = [log, '0', '0', directory + '/v'];
	for (const args of [four.slice(0, 3), [...four, 'x'], [...four, '--other', log]]) {
		const result = h.cli('macos/xctest/managed_http_pac_xctest_evidence.cjs', args);
		assert.equal(result.status, 1, args.join(' '));
		assert.match(
			result.stderr,
			/^Error: Exact native PAC transcript and pipeline statuses required\./m
		);
		assert(!fs.existsSync(directory + '/v'));
	}
});
