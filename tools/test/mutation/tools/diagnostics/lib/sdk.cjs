// tools/test/mutation/tools/diagnostics/lib/sdk.cjs

/**
 * ==============================================================================
 * MODULE: SDK Permission Fixtures
 * DESCRIPTION: The passing observation transcript and the real native source files.
 * ==============================================================================
 */
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const h = require('./harness.cjs');
const r = require('./repo.cjs');
const { ROOT, BUNDLE } = require('./envelope.cjs');
const { MODULE } = h;
const sdk = h.fresh('macos/xctest/sdk_permission_xctest_evidence.cjs');

const METHOD = 'testActualNoPromptPermissionAPIOnlyPublishesRetiredMetadata';
const SUITE = 'OwnedAutomationQueryWorkerTests';
const NAME = `-[${MODULE}Tests.${SUITE} ${METHOD}]`;
const MARKER =
	'SDK_PERMISSION_OBSERVATION caller=native-test-product target=shortcuts-events' +
	' event_class=core event_id=getd ask_user=0 nonce=19 osstatus=';
const sum = 'Executed 1 test, with 0 failures (0 unexpected) in 1 (1) seconds';
const PASSING = (code = '-1744') => [
	h.SUITE_LINE(ROOT, 'started'),
	h.SUITE_LINE(BUNDLE, 'started'),
	h.SUITE_LINE(SUITE, 'started'),
	`Test Case '${NAME}' started.`,
	MARKER + code,
	`Test Case '${NAME}' passed (0.25 seconds).`,
	h.SUITE_LINE(SUITE, 'passed'),
	sum,
	h.SUITE_LINE(BUNDLE, 'passed'),
	sum,
	h.SUITE_LINE(ROOT, 'passed'),
	sum
];
const judge = (lines, a = 0, b = 0) => sdk.evaluate(h.text(lines), a, b);
const errors = (lines) => judge(lines).errors;
const replaced = (at, line) => {
	const lines = PASSING();
	lines.splice(at, 1, line);
	return lines;
};
const inserted = (at, line) => {
	const lines = PASSING();
	lines.splice(at, 0, line);
	return lines;
};

const TEST_FILE = `${r.TESTS}/${SUITE}.swift`;
const WORKER_FILE = `${h.SWIFT_SOURCES}/OwnedAutomationQueryWorker.swift`;
const REPO = path.resolve(h.TOOLS, '..');
const SOURCE = fs.readFileSync(path.join(REPO, TEST_FILE), 'utf8');
const WORKER = fs.readFileSync(path.join(REPO, WORKER_FILE), 'utf8');

module.exports = {
	sdk,
	METHOD,
	SUITE,
	NAME,
	MARKER,
	ROOT,
	BUNDLE,
	sum,
	PASSING,
	judge,
	errors,
	replaced,
	inserted,
	TEST_FILE,
	WORKER_FILE,
	REPO,
	SOURCE,
	WORKER
};
