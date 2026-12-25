// tools/test/test-metrics-web-recorder.cjs

/**
 * ==============================================================================
 * MODULE: Web Typing Recorder Suite
 * DESCRIPTION:
 * Runs the behavioural test files of the metrics package web part under Node's
 * test runner. Each file is named, so the mutation lane sees which scripts this
 * check reaches.
 * ==============================================================================
 */

'use strict';

const { runFolders } = require('./lib/behaviour-folders.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const unit = `${repoPaths.rel('metrics')}/tests/web/unit`;

runFolders(
	[
		'analyser_parity.test.js',
		'live_wpm.test.js',
		'page_text.test.js',
		'recorder.test.js',
		'session_events.test.js'
	].map((name) => ({ glob: `${unit}/${name}`, atLeast: 1 }))
);
