// tools/test/mutation/tools/diagnostics/lib/lease-checkout.cjs

/**
 * ==============================================================================
 * MODULE: Lease Silence Checkout
 * DESCRIPTION: A clean fake checkout on an admitted native runner, holding every
 * input the lease silence source receipt binds.
 * ==============================================================================
 */
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { rel } = require('#paths');
const h = require('./harness.cjs');
const r = require('./repo.cjs');

const REPO = path.resolve(h.TOOLS, '..');
const METHOD = 'testRealInnerSilenceExitZeroBecomesOuterFailureAfterReady';
const TEST_FILE = `${r.TESTS}/RemapLeaseWorkerTests.swift`;
const WORKER_FILE = `${r.LAUNCHER}/Sources/${h.MODULE}/RemapLeaseWorker.swift`;
const SOURCE = fs.readFileSync(path.join(REPO, TEST_FILE), 'utf8');
const WORKER = fs.readFileSync(path.join(REPO, WORKER_FILE), 'utf8');
const EXTRA = [
	rel('github.workflows', 'ci-macos.yml'),
	rel('tools', 'diagnostics', 'macos/xctest/lease_silence_xctest_evidence.cjs'),
	rel('tools', 'diagnostics', 'macos/xctest/run_lease_silence_native.sh'),
	rel('tools', 'diagnostics', 'macos/xctest/lease_silence_swift_child.sh'),
	rel('tools.test', 'test-lease-silence-xctest-evidence.cjs'),
	rel('tools', 'diagnostics', 'macos/xctest/swift_xctest_evidence.cjs'),
	rel('tools', 'diagnostics', 'macos/xctest/native_pac_source_evidence.cjs'),
	rel('tools.lib', 'closed-json.cjs')
];

/** A clean checkout holding the launcher and every extra input. */
function checkout(t, architecture = 'arm64') {
	const files = { [TEST_FILE]: SOURCE, [WORKER_FILE]: WORKER, 'outside.txt': 'no\n' };
	for (const extra of EXTRA) files[extra] = extra + '\n';
	const repository = r.repository(t, files);
	h.patch(t, process, { platform: 'darwin', arch: architecture === 'arm64' ? 'arm64' : 'x64' });
	h.patch(t, process.env, {
		RUNNER_ARCH: architecture === 'arm64' ? 'ARM64' : 'X64',
		GITHUB_ACTIONS: 'true',
		GITHUB_EVENT_NAME: 'workflow_dispatch',
		ERGOPTI_DEV_RELEASE_RELEASE: 'false',
		GITHUB_SHA: r.CANDIDATE,
		GITHUB_RUN_ID: '7',
		GITHUB_RUN_ATTEMPT: '2'
	});
	return repository;
}

module.exports = { REPO, METHOD, TEST_FILE, WORKER_FILE, SOURCE, WORKER, EXTRA, checkout };
