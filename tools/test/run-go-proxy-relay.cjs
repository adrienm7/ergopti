// tools/test/run-go-proxy-relay.cjs

/**
 * ==============================================================================
 * MODULE: Go Proxy Sign-In Relay Gate
 * DESCRIPTION:
 * Runs the Go tests of the local NTLM/Negotiate relay
 * (_shared/core/network/native/go/native_http/proxyrelay and cmd/ergopti-proxy-relay,
 * {ergoptia.docs}/design/proxy-auth-relay.md) offline, with the race detector and the
 * installed toolchain only. A missing toolchain or a run in which a required
 * test did not pass is a failure: "no test files" is never green. The real
 * GSS-API test needs cgo and the host's libgssapi_krb5; it must pass, not skip.
 * On Windows it runs the tests only that system builds: the sign-in through SSPI
 * and what stands there for the features of macOS and Linux.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { spawnSync } = require('node:child_process');

const ROOT = path.resolve(__dirname, '..', '..');
const MODULE = path.join(
	ROOT,
	'apps',
	'ergoptia',
	'src',
	'_shared',
	'core',
	'network',
	'native',
	'go',
	'native_http'
);
// The relay packages only: the module's other files are spliced into Ollama
// and need its dependencies (golang.org/x/sys), which this gate never fetches.
const PACKAGES = ['./proxyrelay/', './cmd/ergopti-proxy-relay/'];

// Every test the relay must answer; a renamed or skipped one fails the gate.
const REQUIRED_TESTS = [
	'TestProbeOutcomes',
	'TestNTLMStaysOnOneConnectionAndReconnectsOnlyBeforeAToken',
	'TestProbeDeadlinesAndUnreachable',
	'TestRelayTunnelsAfterSigningIn',
	'TestRelayRefusesClientsWithoutTheRunToken',
	'TestRelayRefusesPlainHTTPAndNamesUpstreamRefusals',
	'TestLoopbackPeerOnly',
	'TestContractMirrorsTheCanonicalJSON',
	'TestGSSWithoutATicketIsSignInUnavailable',
	'TestRunServesTheChildAndReturnsItsExitCode',
	'TestListenServesUntilItsOwnerClosesStdin',
	'TestListenPrintsItsLineAndEndsAtEOF',
	'TestProbeLineMatchesTheSharedVectors'
];

// What Windows alone builds. The others are proven above, on the systems they were
// written for.
const WINDOWS_PACKAGES = ['./', './proxyrelay/'];
const WINDOWS_TESTS = [
	'TestListenerEventIsUnavailable',
	'TestCertificateFilesAreUnavailable',
	'TestForwardEndsTheChild',
	'TestSSPIProceduresExist',
	'TestSSPIAnswersBothSchemes',
	'TestSSPIExchange',
	'TestSSPIClosesAContextThatNeverStarted',
	'TestSSPITokens',
	'TestSSPICompletesWhatWindowsAsksToComplete',
	'TestSSPIRefusals'
];

/** What each kind of host runs. The race detector needs a C compiler, which Windows has not. */
const PLANS = {
	posix: { args: ['-race', ...PACKAGES], cgo: '1', tests: REQUIRED_TESTS },
	windows: {
		args: [`-run=^(?:${WINDOWS_TESTS.join('|')})$`, ...WINDOWS_PACKAGES],
		cgo: '0',
		tests: WINDOWS_TESTS
	}
};

/**
 * Lists the required tests a verbose `go test` transcript does not report as passed.
 * @param {string} transcript Combined stdout and stderr of `go test -v`.
 * @param {string[]} [tests] The required tests.
 * @returns {string[]} Missing test names, empty when every one passed.
 */
function missingPasses(transcript, tests = REQUIRED_TESTS) {
	return tests.filter((name) => !transcript.includes(`--- PASS: ${name} (`));
}

/**
 * Runs the twin and returns the process exit code.
 * @param {object} [options]
 * @param {Function} [options.spawn] Injected spawnSync for the gate's own tests.
 * @param {string} [options.platform] The host, for the gate's own tests.
 * @returns {number}
 */
function run({ spawn = spawnSync, platform = process.platform } = {}) {
	const { args, cgo, tests } = PLANS[platform === 'win32' ? 'windows' : 'posix'];
	// GOTOOLCHAIN=local never downloads a toolchain and GOPROXY=off never
	// fetches a module: the relay is standard-library only and CI stays offline.
	const result = spawn('go', ['test', '-count=1', '-v', ...args], {
		cwd: MODULE,
		encoding: 'utf8',
		env: {
			...process.env,
			CGO_ENABLED: cgo,
			GOTOOLCHAIN: 'local',
			GOPROXY: 'off',
			GOFLAGS: '-mod=readonly'
		}
	});
	if (result.error) {
		console.error(`[FAIL] Go proxy relay: the Go toolchain could not run (${result.error.code}).`);
		return 1;
	}
	const transcript = `${result.stdout || ''}${result.stderr || ''}`;
	if (result.status !== 0) {
		process.stderr.write(transcript);
		console.error(`[FAIL] Go proxy relay: go test exited with ${result.status}.`);
		return 1;
	}
	const missing = missingPasses(transcript, tests);
	if (missing.length > 0) {
		process.stderr.write(transcript);
		console.error(`[FAIL] Go proxy relay: no passing run of ${missing.join(', ')}.`);
		return 1;
	}
	console.log(`[OK] Go proxy relay: ${tests.length} required tests passed.`);
	return 0;
}

if (require.main === module) process.exitCode = run();

module.exports = { run, missingPasses, REQUIRED_TESTS, WINDOWS_TESTS };
