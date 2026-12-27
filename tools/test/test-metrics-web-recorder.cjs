// tools/test/test-metrics-web-recorder.cjs

/**
 * ==============================================================================
 * MODULE: Web Typing Recorder Suite
 * DESCRIPTION:
 * Runs the behavioral test files of the metrics package web part under Node's
 * test runner. Each file is named, so the mutation lane sees which scripts this
 * check reaches; a file of the folder left out of the list fails the check, or
 * it would never run.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { runFolders } = require('./lib/behaviour-folders.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const unit = `${repoPaths.rel('metrics')}/tests/web/unit`;
const NAMES = [
	'analyser_parity.test.js',
	'live_wpm.test.js',
	'page_text.test.js',
	'recorder.test.js',
	'session_events.test.js'
];

const present = fs
	.readdirSync(path.join(repoPaths.REPO_ROOT, unit))
	.filter((name) => name.endsWith('.test.js'));
assert.deepEqual(present.sort(), NAMES, `${unit}: every test file must be named here`);

runFolders(NAMES.map((name) => ({ glob: `${unit}/${name}`, atLeast: 1 })));
