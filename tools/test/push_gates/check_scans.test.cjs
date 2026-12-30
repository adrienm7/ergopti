// tools/test/push_gates/check_scans.test.cjs

/**
 * ==============================================================================
 * MODULE: Files The JS Checks Read Units
 * DESCRIPTION:
 * Holds which checks a changed file runs though none names it. A check left out
 * here is a red only CI sees.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const { test } = require('node:test');
const repoPaths = require('../../lib/repo-paths.cjs');
const Scans = require('../lib/check-scans.cjs');

const LISTING = "fs.readdirSync(folder).filter((name) => name.endsWith('.lua'))";
const sourcesOf = (text) => () => [{ depth: 0, source: text }];
const hash = (text) => createHash('sha256').update(text).digest('hex').slice(0, 16);

const TESTS = '{tools.test}';
const inTests = (name) => repoPaths.rel('tools.test', name);

test('the record of the repository answers for the guard and the planner, read once', (t) => {
	const text = JSON.stringify({
		known: [`${TESTS}/*.lua`],
		checks: { one: { source: hash(LISTING), scans: [`${TESTS}/*.lua`] } }
	});
	const read = t.mock.method(fs, 'readFileSync', () => text);
	const file = inTests('new.lua');
	assert.equal(Scans.isRecordedRead('one', file), true);
	assert.equal(Scans.isRecordedRead('two', file), false);
	assert.equal(Scans.isRecordedRead('one', 'elsewhere/a.lua'), false);
	const checks = [{ id: 'one' }];
	assert.deepEqual(Scans.checksScanning(checks, [file], sourcesOf(LISTING)), ['one']);
	assert.deepEqual(Scans.checksScanning(checks, [], sourcesOf(LISTING)), []);
	assert.equal(read.mock.callCount(), 2, 'once for each question');
	assert.deepEqual(read.mock.calls[0].arguments, [Scans.RECORD, 'utf8']);
	assert.equal(Scans.isRecorded({ id: 'one' }, sourcesOf(LISTING)), true);
});

test('a copy of the tools without a record knows nothing', (t) => {
	assert.equal(Scans.RECORD, repoPaths.abs('tools', 'data', 'check-scans.json'));
	assert.ok(Object.keys(Scans.readRecord().checks).length > 100);
	t.mock.method(fs, 'existsSync', () => false);
	assert.deepEqual(Scans.readRecord(), { checks: {}, known: [] });
});
