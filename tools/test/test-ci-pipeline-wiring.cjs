// tools/test/test-ci-pipeline-wiring.cjs

/**
 * ==============================================================================
 * MODULE: CI Pipeline Wiring Guard
 * DESCRIPTION:
 * Pins how ci.yml wires its root, "Validate and plan", into the three OS lanes
 * and Release: the shape of the run graph, the plan's outputs, what each lane
 * caller passes and waits for, which secrets and permissions reach a job, how
 * the root validates inputs before it deepens the clone for the plan, and the
 * release preflight that runs before any side effect. It also proves that no
 * job of ci.yml and no step of the pipeline can be switched off, or have its
 * failure swallowed, while the run stays green.
 *
 * ROOT CAUSE ENCODED:
 * After the pipeline was split into one reusable workflow per OS, a review
 * found single-line edits that kept every contract test green and broke a
 * release: `release: false` on the Windows caller published without the exe,
 * plan's channel hard-wired to `dev` put a stable build on the dev feed,
 * `secrets: inherit` handed PAT_ERGOPTI to every box, a caller that stopped
 * needing validate let release publish over a red Validate, a deleted
 * Windows E2E step or preflight went unnoticed, and reverting plan's tag probe
 * to `git ls-remote ... | grep -q` read a network error as "tag free".
 * A second review found the next layer: `if: false` or an event condition on
 * a box caller skipped a whole OS (and release with it) on a green run;
 * `continue-on-error` on validate, plan or release forgave them; `if:
 * ${{ !cancelled() && false }}` or `npm run test:js || true` switched off
 * Validate; `if: false` on any gating step of a box (the Swift XCTest, the
 * Hammerspoon suite, the Windows LLM suites, a Linux smoke, the Linux evidence
 * gate itself), `|| true` after a test runner, or a `| tee` without pipefail
 * turned a failure green; and the Windows compiler-warning and LLM gates could
 * drop their failing exit or move into the release-only job.
 * The run graph then became hard to read: two roots each wired to every first
 * job, lanes that started with two or three jobs, and several leaf jobs per
 * lane wired to the release. GitHub flattens a called workflow into the run's
 * graph, so only its entry and exit jobs decide what the graph shows. The plan
 * job merged into validate, which deepens its clone for the plan only after
 * the checks, since several test:js gates shell out to git.
 *
 * FEATURES & RATIONALE:
 * 1. Derived, not listed: every plan output must come from a plan step that
 *    writes it, every caller input must be the plan output of the same name,
 *    and release must wait, directly or through a lane, on every other job of
 *    ci.yml. No job forgives failure; OS callers consume exact selection
 *    outputs. The publication preflight receives the retained original plan
 *    and every required lane before release can run.
 * 2. Private secrets reach a lane only on a release run, through one exact
 *    expression; the public Sparkle key is the only allow-listed exception.
 *    Every pipeline file reads contents only; release alone may write.
 * 3. The root checks TOML, then deepens its checkout with one exact script,
 *    which retries a failed fetch and rejects a clone still shallow. The
 *    parallel core matrix has a separate shallow checkout for its JS gates,
 *    properties and main-only mutations, pinned by test-desktop-ci-evidence.
 * 4. Three roots, one lane per OS: the release plan and the formatter, which
 *    every lane caller needs, and the Windows load check under Wine, which only
 *    the Windows caller needs. The publication preflight
 *    needs core and the three lanes; release needs only that preflight.
 *    Each OS exposes Unit, E2E, Build, Testbuild and Verdict in order.
 *    macOS retains every native role inside its E2E and Testbuild matrices,
 *    including the scoped manual roles and the native tooltip canvas.
 * 5. Only the steps in STEP_CONDITIONS set an `if`, each exactly its own, and
 *    e2e-linux's harnesses run under !cancelled(). No script swallows a test
 *    runner's failure with `|| true`, and every `| tee` runs under pipefail.
 * 6. The release preflight precedes the first step that writes to GitHub, the
 *    release steps keep their order, and both tag probes capture ls-remote
 *    before testing it (N5). Every assets-* upload fails on a missing file and
 *    outlives a next-day re-run, and release merges them into one folder. The
 *    asset list of the preflight is derived from the release notes by
 *    tools/test/test-release-notes-assets-are-uploaded.cjs.
 * 7. Each rule is also run on a mutated copy of the real workflow, for every
 *    form a review used, and must report it: a rule that cannot fail is
 *    reported as broken.
 * ==============================================================================
 */

'use strict';

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const BOUND = { timeout: require('./lib/hang-bound.cjs').HANG_BOUND_MS };
const pipeline = require('./ci-full-default.cjs');
const START = require('./fixtures/lane-start-conditions.cjs');
const laneNeeds = require('./lib/ci-lane-needs.cjs');
const { canRunSymlinkCase } = require('./lib/host-capabilities.cjs');
const scoped = require('./fixtures/ci-scoped-full-branches.cjs');
const {
	COMMON_DISPATCH,
	INTEGRATION_DISPATCH,
	DISTRO_UNIT_IF,
	LEFT_OUT_CONDITIONS,
	STAGE_CONDITIONS
} = require('./fixtures/ci-scoped-commands.cjs');
const macRole = require('./fixtures/macos-stage-source.cjs');
const LinuxE2E = require('./fixtures/linux-e2e-shards.cjs');
const macContract = require('./fixtures/macos-stage-contract.json');
const YAML = require('yaml');
// Initialized before early matrix admission invokes the Mac source guard.
const LEASE_SILENCE_NATIVE_BODY =
	"    name: 'Native paired lease silence · ${{ matrix.architecture }}'\n    if: ${{ github.event_name == 'workflow_dispatch' && !inputs.release }}\n    runs-on: ${{ matrix.runner }}\n    timeout-minutes: 20\n    strategy:\n      fail-fast: false\n      matrix:\n        include:\n          - runner: macos-15\n            architecture: arm64\n          - runner: macos-15-intel\n            architecture: amd64\n    steps:\n      - uses: actions/checkout@v4\n      - uses: actions/setup-node@v4\n        with:\n          node-version-file: '.node-version'\n      - name: Receive closed lease silence transcript controls\n        run: node tools/test/test-lease-silence-xctest-evidence.cjs\n      - name: Execute the actual paired native silence control\n        shell: bash\n        run: bash tools/diagnostics/run_lease_silence_native.sh '${{ matrix.architecture }}'\n      - name: Retain exact paired-process native receiving\n        if: always()\n        uses: actions/upload-artifact@v4\n        with:\n          name: lease-silence-native-${{ github.sha }}-${{ matrix.architecture }}-${{ github.run_id }}-${{ github.run_attempt }}\n          retention-days: 7\n          if-no-files-found: error\n          path: |\n            ${{ runner.temp }}/lease-silence-native/source.json\n            ${{ runner.temp }}/lease-silence-native/verdict.json\n            ${{ runner.temp }}/lease-silence-native/xctest.log\n            ${{ runner.temp }}/lease-silence-native/swift-status.txt\n            ${{ runner.temp }}/lease-silence-native/script-status.txt\n            ${{ runner.temp }}/lease-silence-native/capture-status.txt";

/** Builds a mutation seam from the actual retained step and independently fixed predicate. */
function macConditionalPrefix(head, stage = null) {
	const name = /- name: ([^\n]+)/.exec(head)?.[1];
	const expected = macContract.jobs
		.filter((job) => stage === null || job.id === stage)
		.flatMap((job) => job.steps ?? [])
		.filter((step) => step.name === name);
	assert.equal(expected.length, 1, 'One authored Mac step condition.');
	const actual = pipeline
		.jobs(MACOS_BOX)
		.filter((job) => stage === null || job.id === stage)
		.flatMap((job) => pipeline.steps(job.body))
		.filter((step) => step.name === name);
	assert.equal(actual.length, 1, 'One actual Mac condition owner.');
	assert.equal(pipeline.stepField(actual[0].body, 'if'), expected[0].if);
	const marker = '        if: ' + expected[0].if + '\n';
	const offset = actual[0].body.indexOf(marker);
	assert.ok(offset >= 0);
	return actual[0].body.slice(0, offset) + marker;
}
/** Relocates fixed original managed step bytes, preserving their complete run bodies. */
function retainedManagedStep(original) {
	const originalIf = pipeline.stepField(original, 'if');
	const environment =
		"        env:\n          GOTOOLCHAIN: 'local'\n          ERGOPTI_RELEASE: \"${{ inputs.release && 'true' || 'false' }}\"\n          ERGOPTI_RELEASE_TAG: '${{ inputs.tag }}'\n          ERGOPTI_RELEASE_VERSION: '${{ inputs.version }}'\n          ERGOPTI_RELEASE_CHANNEL: '${{ inputs.channel }}'\n          ERGOPTI_OLLAMA_EXPECTED_ARCHITECTURE: '${{ env.MACOS_STAGE_ARCHITECTURE }}'\n";
	const marker = original.indexOf('\n') + 1;
	assert.ok(marker > 0 && originalIf !== null);
	return (original.slice(0, marker) + environment + original.slice(marker)).replace(
		'        if: ' + originalIf + '\n',
		'        if: ' + macRole.condition('managed-ollama-native', originalIf) + '\n'
	);
}
function macConditionEntry(row) {
	const [file, role, name, condition] = row;
	if (file !== '.github/workflows/ci-macos.yml' || condition?.includes('steps.stage-admission'))
		return row;
	return [file, macRole.stage[role], name, macRole.condition(role, condition)];
}
/** The fixed contract is reviewed independently; altered workflow bytes cannot refresh it. */
function macStageProblems(source) {
	try {
		const actual = YAML.parse(source, { uniqueKeys: true });
		// A job that runs another one's steps through its anchor is that one's alias.
		const jobs = Object.entries(actual.jobs);
		const kept = (step) => macContract.step_fields.filter((key) => Object.hasOwn(step, key));
		const pick = (step) => Object.fromEntries(kept(step).map((key) => [key, step[key]]));
		const observed = jobs.map(([id, { steps, ...metadata }]) => {
			const [owner] = jobs.find(([, other]) => other.steps === steps);
			return {
				id,
				metadata,
				...(owner === id ? { steps: steps.map(pick) } : { same_steps: owner })
			};
		});
		assert.deepEqual(
			observed,
			macContract.jobs,
			'Mac stage/role registration or predicate differs.'
		);
		// The E2E stage job checks out once before admission; the role does not
		// check out the same commit again, so the original body's checkout is dropped.
		const expectedLease = YAML.parse('job:\n' + LEASE_SILENCE_NATIVE_BODY)
			.job.steps.filter((step) => step.uses !== 'actions/checkout@v4')
			.map((step) => ({
				...macRole.metadata(step, 'lease-silence-native'),
				if: macRole.condition('lease-silence-native', step.if)
			}));
		assert.deepEqual(
			YAML.parse(macRole.body(source, 'lease-silence-native')).steps,
			expectedLease,
			'Mac lease commands and evidence must remain exact.'
		);
		return [];
	} catch (error) {
		return ['Mac stage source refused: ' + error.message];
	}
}
function isRetainedQualification(entry, candidate, step) {
	const owner = scoped.contract.retained_steps.find(
		(owner) => owner.file === entry.rel && owner.job === candidate.id && owner.name === step.name
	);
	if (!owner) return false;
	assert.equal(
		step.body.replace(/\n+$/, ''),
		owner.body,
		'exact qualification receipt transport must remain'
	);
	return true;
}
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const manual = require('../ci/manual-ci-lanes.cjs');
const { bashExecutable } = require('../lib/git-bash.cjs');

const ENTRY = pipeline.ENTRY_REL;
const COMMON_BOX = '.github/workflows/ci-common.yml';
const MACOS_BOX = '.github/workflows/ci-macos.yml';
const WINDOWS_BOX = '.github/workflows/ci-windows.yml';
const LINUX_BOX = '.github/workflows/ci-linux.yml';
const BOXES = [MACOS_BOX, WINDOWS_BOX, LINUX_BOX];
// GitHub renders a lane job as '<Lane> / <job name>': two levels, the lane
// caller's name in ci.yml, then the job's own. A matrix job keeps the static
// stage name and GitHub appends its row, 'Linux / Unit tests (core)'; its graph
// group reads 'Matrix: Linux / Unit tests'. A name with an expression would make
// that group, and every row skipped before expansion, show the raw job id
// instead ('Matrix: Linux / test-linux'), so no lane job name may hold one. A
// single job names its subject in parentheses, 'Windows / Build (...)'.
const STAGE_NAMES = Object.freeze({
	unit: 'Unit tests',
	integration: 'Integration tests',
	e2e: 'E2E tests',
	build: 'Build',
	install: 'Install and launch',
	verdict: 'Verdict'
});
// Each lane job: its stage, and its subject when it is not a matrix (null).
const LANE_JOB_NAMES = Object.freeze({
	'shared-validation': ['unit', null],
	'common-integration': ['integration', null],
	'common-e2e': ['e2e', 'Shared UI rendering'],
	// The layout editor walk, beside the other shared UI tests in the E2E column.
	'common-e2e-studio': ['e2e', 'Studio layout editor'],
	'common-build': ['build', null],
	// The accessibility scan's shards of the received site (Install and launch).
	'common-site-a11y': ['install', null],
	'common-testbuild': ['install', null],
	'common-site-geometry': ['install', null],
	// One job judges every accessibility shard of both targets, once.
	'common-site-judge': ['install', 'Site accessibility judge'],
	'common-verdict': ['verdict', 'All mandatory results'],
	'test-ahk': ['unit', null],
	'integration-ahk': ['integration', null],
	'e2e-ahk': ['e2e', 'Engine E2E corpus'],
	'package-windows': ['build', 'Ergoptia.exe and layout installer'],
	'launch-windows': ['install', 'Compiled Ergoptia.exe'],
	'windows-ok': ['verdict', 'All mandatory results'],
	'windows-rows-ok': ['verdict', 'Unit tests only'],
	'test-linux': ['unit', null],
	'integration-linux': ['integration', null],
	'e2e-linux': ['e2e', null],
	'package-linux': ['build', '.deb, .rpm, AppImage and archive'],
	'install-linux': ['install', null],
	'linux-ok': ['verdict', 'All mandatory results'],
	'linux-rows-ok': ['verdict', 'Unit tests only'],
	'test-hs': ['unit', null],
	// One stubbed cell, so no matrix: the job names its subject.
	'integration-hs': ['integration', 'Lua module wiring, stubbed hs'],
	'e2e-ollama-build': ['e2e', null],
	'e2e-hs': ['e2e', null],
	// The macOS Build states the macOS version HOSTS assigns its runner.
	'package-macos': [
		'build',
		`Ergoptia.app, ${require('../ci/macos-stage-roles.cjs').macosName('host')}`
	],
	launch: ['install', null],
	'apple-ollama-build': ['e2e', null],
	'apple-e2e': ['e2e', null],
	'apple-launch': ['install', null],
	'apple-ok': ['verdict', 'Apple silicon'],
	'apple-unproven': ['verdict', 'Not proven on Apple silicon'],
	'macos-ok': ['verdict', 'All mandatory results'],
	'macos-rows-ok': ['verdict', 'Unit tests only']
});

// Release verifies every lane against the persisted plan, then publishes.
const RELEASE_BOX = '.github/workflows/ci-release.yml';
const releaseJobsContract = require('./lib/ci-release-jobs.cjs');
const { RELEASE_NEEDS, RELEASE_ONLY_JOBS, UPDATE_PROOF_BOX } = releaseJobsContract;
// ci.yml's caller of RELEASE_BOX: it alone needs the lanes and grants write.
const PUBLICATION = 'publication';
// The jobs of ci.yml beside the lanes: their names, what they need, and whether
// Release waits for them. When each runs is in lane-start-conditions.cjs.
const BESIDE = Object.freeze({
	complete: { name: 'Complete checks', needs: ['validate'], awaited: true },
	// A test red in some rounds only is no fault of the commit.
	unstable: { name: 'Unstable tests', needs: ['validate'], awaited: false },
	// It starts a watch that outlives the run, and must not hold it.
	follow: { name: 'Watch for jobs GitHub never starts', needs: ['validate'], awaited: false },
	'dev-site': {
		name: 'Publish the development site',
		needs: ['validate', 'core'],
		awaited: false
	}
});
const isBeside = (id) => Object.hasOwn(BESIDE, id);
// The run graph's single root: the repository-wide checks, then the release
// plan every lane and release read.
const ROOT = 'validate';
const RELEASE_INPUT = `\${{ needs.${ROOT}.outputs.release == 'true' }}`;
const RELEASE_IF =
	"github.event_name == 'push' && needs.publication-plan.outputs.release == 'true'";
const NOT_CANCELLED = '${{ !cancelled() }}';
// The native checks outside the Lua suite that stay in Linux Integration run
// once, in the native row of its matrix.
const LINUX_INTEGRATION_NATIVE_ROW = "matrix.group == 'native'";
const LINUX_INTEGRATION_DRIVER_ROW = "matrix.group == 'driver'";
// The Windows Integration lot that owns the native cohorts and real install files.
const WINDOWS_NATIVE_LOT = "matrix.lot == 'Native cohorts and contracts'";
// The package steps run in shared composite actions, whose inputs are strings
// (release is compared with 'true') and which read vars through an input.
// The Linux bundle contract script, shared by ci.yml and the fast prerelease.
const LINUX_BUNDLE_SCRIPT = require('../lib/repo-paths.cjs').rel(
	'tools.ci',
	'linux-bundle-asset.sh'
);
const SIGNPATH_STABLE_RELEASE =
	"inputs.release == 'true' && inputs.prerelease != 'true' && inputs.signpath_project_slug != ''";
// The manual official runtime acceptance is an E2E step of the network-ai row.
const MANUAL_RUNTIME_IF =
	"${{ github.event_name == 'workflow_dispatch' && !inputs.release && !cancelled() && matrix.shard == 'network-ai' }}";
// The cross-driver histogram check runs once, in one Common Integration lot.
const COMMON_HISTOGRAM_LOT =
	"steps.common-lot.outputs.feature == 'integration-generators-and-parity' && steps.common-lot.outputs.suite == 'js' && steps.common-lot.outputs.checks == ''";
const MANUAL_RUNTIME_EVIDENCE_IF = MANUAL_RUNTIME_IF;
const MANUAL_VERDICT_IF = 'always() && !cancelled()';
const LANE_IF = (os) => `needs.${ROOT}.outputs.lane_${os} == 'true'`;
// Public by design: SUPublicEDKey ships inside every app, and a CI package
// without it cannot pass the launch gate.
const PUBLIC_SECRETS = new Set(['SPARKLE_PUBLIC_KEY']);
const PREFLIGHT = 'Refuse to publish an incomplete or already-taken release';
// A step that writes to GitHub: the tag, the release, its notes, or a push. A
// read such as `gh release view` is not one.
const SIDE_EFFECT = /\bgh api\b|\bgh release (?:create|edit|upload|delete)\b|\bgit\b[^\n]*\bpush\b/;

// Floors — today: 7 plan outputs, 3 callers, 6 release-only secrets (the
// Sparkle private key and the macOS code-signing .p12 and its password, then
// Windows' certificate, password and subject). Raised from 4 with the macOS
// certificate, so dropping either of its secrets from the caller fails here.
const MIN_PLAN_OUTPUTS = 7;
const MIN_GATED_SECRETS = 6;

// The root's checks after its setup, in order, with the one command each runs.
const VALIDATE_SETUP = 'Prepare plan validation';
const COMMON_FORMAT_CHECKS = [
	[
		'Check hotstring TOML files are sorted and formatted',
		'python tools/format_toml.py --hotstrings --all --check'
	]
];
// Then the plan: the clone is deepened only after every check, because
// several test:js gates shell out to git and were written against the default
// depth-1 clone. --unshallow gives the plan the full history of every shallow
// commit, HEAD included, and --tags every tag; the plan steps follow it. The
// fetch is tried three times, as actions/checkout tried the fetch-depth: 0
// fetch the plan used to get from it, since one network error here stops
// every lane; --unshallow is passed only while the clone is still shallow,
// because an attempt can fail after completing it and --unshallow refuses a
// complete clone. The history comes without file contents, which are most of
// it: the plan reads commits, tags and trees, and Git fetches the few contents
// a diff asks for. A third failure, or a clone still shallow, fails the step.
const DEEPEN_STEP = 'Deepen history for the release plan';
const DEEPEN_SCRIPT = [
	'set -euo pipefail',
	'for attempt in 1 2 3; do',
	'    unshallow=()',
	'    if [ "$(git rev-parse --is-shallow-repository)" = true ]; then',
	'        unshallow=(--unshallow)',
	'    fi',
	'    if git fetch --prune --filter=blob:none "${unshallow[@]}" --tags origin; then',
	'        break',
	'    fi',
	'    if [ "$attempt" = 3 ]; then',
	'        echo "::error::git fetch failed 3 times: the release plan needs the full history and every tag."',
	'        exit 1',
	'    fi',
	'    echo "::warning::git fetch failed (attempt $attempt of 3), retrying in 15 s."',
	'    sleep 15',
	'done',
	'if [ "$(git rev-parse --is-shallow-repository)" != false ]; then',
	'    echo "::error::the clone is still shallow after the fetch: the release plan would number a tag from a partial history."',
	'    exit 1',
	'fi'
];
// The deepening step exactly as ci.yml writes it, for the self-check fixtures.
const DEEPEN_TEXT =
	`      - name: ${DEEPEN_STEP}\n        shell: bash\n        run: |\n` +
	DEEPEN_SCRIPT.map((line) => `          ${line}\n`).join('');
// Any other way to deepen the clone: a step before the deepening one that runs
// it would hand the checks a clone deeper than the one they were written for.
const HISTORY_FETCH =
	/\bgit\b.*\b(?:fetch|pull|clone)\b|--(?:unshallow|deepen|depth|shallow-since|shallow-exclude)\b/;
const PLAN_STEPS = ['Load the Linux release artifact contract', 'Compute tag and version'];

// The only steps of the pipeline that may set an `if`, each with its only
// accepted value. Every other step runs whenever its job runs, so no edit can
// skip a gate while its job stays green.
const MACOS_NATIVE_STEP_CONDITIONS = [
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Observe independent native Apple Shortcuts SDK preflight and discovery',
		"${{ !cancelled() && github.event_name == 'workflow_dispatch' && !inputs.release && matrix.scenario != 'xctest' }}"
	],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Retain independent native Apple Shortcuts SDK observation',
		"${{ always() && github.event_name == 'workflow_dispatch' && !inputs.release && matrix.scenario != 'xctest' }}"
	],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Observe installed Shortcuts Events metadata without launch',
		"${{ github.event_name == 'workflow_dispatch' && !inputs.release && !cancelled() && matrix.scenario != 'xctest' }}"
	],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Retain installed Shortcuts Events metadata diagnostic',
		"${{ always() && github.event_name == 'workflow_dispatch' && !inputs.release && matrix.scenario != 'xctest' }}"
	],
	// The clean source build runs in its own parallel cell and hands its sealed
	// bytes to the receiving cell, which admits them under the original build id.
	// The build is the shared build-managed-ollama action: its call carries the
	// role guard; its inlined steps take their unconditional rows from the
	// reviewed Mac stage contract.
	[MACOS_BOX, 'managed-ollama-build', 'Build the clean native source asset', null],
	[
		MACOS_BOX,
		'managed-ollama-build',
		'Seal the clean native source build for its receiving cell',
		"${{ !cancelled() && steps.ollama-native-producer.outcome == 'success' }}"
	],
	[
		MACOS_BOX,
		'managed-ollama-build',
		'Hand the clean native source build to its receiving cell',
		"${{ !cancelled() && steps.ollama-native-seal.outcome == 'success' }}"
	],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Receive and admit the clean native source asset from its build cell',
		"${{ !cancelled() && matrix.scenario != 'xctest' }}"
	],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Receive actual native model create, pull, inference and retirement',
		"${{ !cancelled() && steps.ollama-native-build.outcome == 'success' && matrix.scenario != 'xctest' }}"
	],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Qualify actual selected number-row Carbon XCTest controls',
		"${{ !cancelled() && matrix.scenario != 'runtime' }}"
	],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Retain selected number-row Carbon XCTest diagnostics',
		"${{ always() && matrix.scenario != 'runtime' }}"
	],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Qualify native input-source and launcher XCTest controls',
		"${{ !cancelled() && matrix.scenario != 'runtime' }}"
	],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Retain native input-source and launcher XCTest diagnostics',
		"${{ always() && matrix.scenario != 'runtime' }}"
	],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Retain selected-release native ownership receiving',
		"${{ always() && matrix.scenario != 'xctest' }}"
	],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Qualify actual native PAC source ownership XCTest controls',
		"${{ !cancelled() && matrix.scenario != 'runtime' }}"
	],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Qualify actual native PAC and WPAD XCTest controls',
		"${{ !cancelled() && matrix.scenario != 'runtime' }}"
	],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Retain independent native PAC XCTest diagnostics',
		"${{ always() && matrix.scenario != 'runtime' }}"
	],
	[
		MACOS_BOX,
		'item36-native',
		'Observe the actual no-prompt SDK permission API independently',
		NOT_CANCELLED
	],
	[MACOS_BOX, 'item36-native', 'Retain scoped item 36 native diagnostics', 'always()'],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Qualify actual explicit curl stream ownership',
		"${{ !cancelled() && matrix.scenario != 'xctest' }}"
	],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Receive actual independent managed HTTP native clients',
		"${{ !cancelled() && matrix.scenario != 'xctest' }}"
	],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Retain independent native HTTP clock receiving',
		"${{ always() && steps.native_http_clock.outputs.clock_expected == 'true' && matrix.scenario != 'xctest' }}"
	],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Retain independent native launcher compiler diagnostics',
		"${{ always() && matrix.scenario != 'xctest' }}"
	],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Retain independent native SDK XCTest diagnostics',
		"${{ always() && matrix.scenario != 'runtime' }}"
	],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Retain actual private-session and numeric TLS peer diagnostics',
		"${{ always() && matrix.scenario != 'xctest' }}"
	],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Retain actual native producer, catalogue and receiving evidence',
		'always()'
	],
	[
		MACOS_BOX,
		'managed-ollama-native',
		'Retain passive security service logs after native receiving failure',
		"${{ !cancelled() && failure() && (steps.managed-ollama-pac-receiving.outcome == 'failure' || steps.native_http_clock.outcome == 'failure' || steps.managed-ollama-model-receiving.outcome == 'failure') }}"
	],
	[MACOS_BOX, 'cold-bootstrap-native', 'Retain native cold bootstrap evidence', 'always()']
].map(macConditionEntry);
const WINDOWS_FILE_RETENTION = [
	{
		name: 'Retain managed Ollama file component evidence',
		condition: '${{ always() && ' + WINDOWS_NATIVE_LOT + ' }}',
		artifact:
			'windows-ollama-file-component-${{ github.sha }}-${{ github.run_id }}-${{ github.run_attempt }}',
		paths: ['${{ runner.temp }}/windows-ollama-file-component/']
	},
	{
		name: 'Retain exact managed Ollama file roots',
		condition:
			"${{ always() && env.ERGOPTI_FILE_COMPONENT_TEST_ROOT != '' && env.ERGOPTI_FILE_COMPONENT_SOURCE_ROOT != '' && " +
			WINDOWS_NATIVE_LOT +
			' }}',
		artifact:
			'windows-ollama-file-roots-${{ github.sha }}-${{ github.run_id }}-${{ github.run_attempt }}',
		paths: [
			'${{ env.ERGOPTI_FILE_COMPONENT_TEST_ROOT }}/',
			'${{ env.ERGOPTI_FILE_COMPONENT_SOURCE_ROOT }}/'
		]
	},
	{
		name: 'Retain the receiving scenario evidence',
		condition: '${{ always() && ' + WINDOWS_NATIVE_LOT + ' }}',
		artifact:
			'windows-receiving-scenarios-${{ github.sha }}-${{ github.run_id }}-${{ github.run_attempt }}',
		paths: ['${{ runner.temp }}/windows-receiving-scenarios/']
	}
];

const STEP_CONDITIONS = [
	[
		LINUX_BOX,
		'test-linux',
		'Retain Linux Lua timing diagnostics',
		'${{ !cancelled() && matrix.group }}'
	],
	[MACOS_BOX, 'test-hs', 'Retain macOS Lua timing diagnostics', '${{ !cancelled() }}'],
	// A red update is read from its logs, so they are kept whatever the verdict.
	[UPDATE_PROOF_BOX, 'update', 'Retain the evidence', 'always()'],
	// The site receipts exist only when the persisted plan ran the site chain.
	...[
		'Receive stable production browser proof',
		'Receive development production browser proof',
		'Require both exact Build and browser receipts'
	].map((name) => [COMMON_BOX, 'common-verdict', name, 'inputs.site']),
	[
		COMMON_BOX,
		'shared-validation',
		'Retain captured JS failure output',
		"always() && steps.common-lot.outputs.suite == 'js'"
	],
	[MACOS_BOX, 'lease-silence-native', 'Retain exact paired-process native receiving', 'always()'],
	...WINDOWS_FILE_RETENTION.map((owner) => [
		WINDOWS_BOX,
		'integration-ahk',
		owner.name,
		owner.condition
	]),
	...MACOS_NATIVE_STEP_CONDITIONS,
	...scoped.contract.retained_steps.map((owner) => [
		owner.file,
		owner.job,
		owner.name,
		owner.condition
	]),
	[
		WINDOWS_BOX,
		'test-ahk',
		'Retain native PAC artifact and source identity',
		"${{ always() && (steps.native-pac-build.outcome == 'success' || steps.native-pac-cache.outputs.cache-hit == 'true') }}"
	],
	// The unit runners alone save a PAC evaluator built from identical inputs;
	// the Integration lots restore it and rebuild it only on a miss.
	[
		WINDOWS_BOX,
		'test-ahk',
		'Build and test native full-URL PAC evaluator',
		"steps.native-pac-cache.outputs.cache-hit != 'true'"
	],
	[
		WINDOWS_BOX,
		'integration-ahk',
		'Build and test native full-URL PAC evaluator',
		"steps.native-pac-cache.outputs.cache-hit != 'true'"
	],
	[
		WINDOWS_BOX,
		'test-ahk',
		'Save the native PAC evaluator for identical unit runs',
		"steps.native-pac-cache.outputs.cache-hit != 'true'"
	],
	[
		LINUX_BOX,
		'package-linux',
		'Save the Flatpak runtimes',
		"steps.flatpak-cache.outputs.cache-hit != 'true'"
	],
	// The module cache is saved only when its exact key missed.
	[
		LINUX_BOX,
		'package-linux',
		'Save the Flatpak module cache',
		"steps.flatpak-builder-cache.outputs.cache-hit != 'true'"
	],
	// Each E2E row saves the Ubuntu archives it used only when the set changed.
	[LINUX_BOX, 'e2e-linux', 'Name the used Ubuntu archive set', '${{ !cancelled() }}'],
	[
		LINUX_BOX,
		'e2e-linux',
		'Save the Ubuntu archive cache',
		"${{ !cancelled() && steps.ubuntu-apt-used.outputs.count != '0' && steps.ubuntu-apt-used.outputs.key != steps.ubuntu-apt-cache.outputs.cache-matched-key }}"
	],
	// Wine's archives too; without Wine, the Windows lane loads the driver itself.
	...Object.entries({
		'Save the Ubuntu archive cache':
			"${{ steps.used.outputs.count != '0' && steps.used.outputs.key != steps.cache.outputs.cache-matched-key }}",
		'Load the driver and its test runners': "steps.wine.outputs.installed == 'true'",
		'Say that the driver was not loaded here': "steps.wine.outputs.installed != 'true'"
	}).map(([name, condition]) => [ENTRY, 'windows-load', name, condition]),
	// The shared UI job keeps its browsers' Ubuntu archives the same way, also
	// after a stopped install, so a slow mirror's next run resumes (2026-11-05).
	[COMMON_BOX, 'common-e2e', 'Name the used Ubuntu archive set', '${{ !cancelled() }}'],
	// The reading screenshots are kept for a visual review even when the
	// reading assertions failed: that is when a reviewer needs them.
	[COMMON_BOX, 'common-e2e', 'Retain the app windows reading screenshots', '${{ !cancelled() }}'],
	[
		COMMON_BOX,
		'common-e2e',
		'Save the Ubuntu archive cache',
		"${{ !cancelled() && steps.ubuntu-apt-used.outputs.count != '0' && steps.ubuntu-apt-used.outputs.key != steps.ubuntu-apt-cache.outputs.cache-matched-key }}"
	],
	[
		LINUX_BOX,
		'test-linux',
		'Emit failed unit assertions from the unit log',
		"${{ failure() && !cancelled() && steps.linux_unit.outcome == 'failure' }}"
	],
	[
		LINUX_BOX,
		'test-linux',
		'Upload failed unit log',
		"${{ failure() && !cancelled() && steps.linux_unit.outcome == 'failure' }}"
	],
	[LINUX_BOX, 'e2e-linux', 'Qualify three actual XI2 property cookies', NOT_CANCELLED],
	[LINUX_BOX, 'e2e-linux', 'Retain actual XI2 property-cookie evidence', 'always()'],
	[
		LINUX_BOX,
		'integration-linux',
		'Install prerequisites for Qualify actual LuaJIT XI2 ABI and property cookies',
		'${{ !cancelled() && ' + LINUX_INTEGRATION_NATIVE_ROW + ' }}'
	],
	[
		LINUX_BOX,
		'integration-linux',
		'Qualify actual LuaJIT XI2 ABI and property cookies',
		'${{ !cancelled() && ' + LINUX_INTEGRATION_NATIVE_ROW + ' }}'
	],
	[
		LINUX_BOX,
		'integration-linux',
		'Retain actual LuaJIT XI2 diagnostic evidence',
		'${{ always() && ' + LINUX_INTEGRATION_NATIVE_ROW + ' }}'
	],
	[
		LINUX_BOX,
		'integration-linux',
		'Qualify X11 input source activation',
		'${{ !cancelled() && ' + LINUX_INTEGRATION_NATIVE_ROW + ' }}'
	],
	[LINUX_BOX, 'e2e-linux', 'Qualify genuine Nix installed runtime', NOT_CANCELLED],
	[
		LINUX_BOX,
		'integration-linux',
		'Verify native metrics aggregation equivalence',
		LINUX_INTEGRATION_NATIVE_ROW
	],
	[
		COMMON_BOX,
		'common-integration',
		'Verify native cross-driver histogram multiplicity',
		COMMON_HISTOGRAM_LOT
	],
	...LEFT_OUT_CONDITIONS.map(([job, step, condition]) => [COMMON_BOX, job, step, condition]),
	// The rename drill moves the derived roots once, in the same generators lot.
	[
		COMMON_BOX,
		'common-integration',
		'Rename drill (move every derived root, build the site)',
		COMMON_HISTOGRAM_LOT
	],
	[
		LINUX_BOX,
		'e2e-linux',
		'Install prerequisites for Run manual official runtime and model acceptance',
		MANUAL_RUNTIME_IF
	],
	[LINUX_BOX, 'e2e-linux', 'Run manual official runtime and model acceptance', MANUAL_RUNTIME_IF],
	[LINUX_BOX, 'e2e-linux', 'Upload manual runtime acceptance evidence', MANUAL_RUNTIME_EVIDENCE_IF],
	[
		LINUX_BOX,
		'integration-linux',
		'Run the driver integration tests',
		LINUX_INTEGRATION_DRIVER_ROW
	],
	[
		LINUX_BOX,
		'integration-linux',
		'Upload failed integration log',
		"${{ failure() && !cancelled() && steps.linux_integration.outcome == 'failure' }}"
	],
	[
		LINUX_BOX,
		'integration-linux',
		'Retain integration Lua timing diagnostics',
		'${{ !cancelled() && ' + LINUX_INTEGRATION_DRIVER_ROW + ' }}'
	],
	[MACOS_BOX, 'integration-hs', 'Retain integration Lua timing diagnostics', '${{ !cancelled() }}'],
	[MACOS_BOX, 'integration-hs', 'Record actual stage role outcome', 'always()'],
	[MACOS_BOX, 'integration-hs', 'Retain exact stage role outcome', 'always()'],
	[
		COMMON_BOX,
		'common-integration',
		'Retain shared integration timings, including interrupted runs',
		'always()'
	],
	[COMMON_BOX, 'common-integration', 'Retain captured JS integration failure output', 'always()'],
	[LINUX_BOX, 'e2e-linux', 'Qualify native runtime prerequisites', NOT_CANCELLED],
	[LINUX_BOX, 'e2e-linux', 'Qualify the Go route plan twin', NOT_CANCELLED],
	[LINUX_BOX, 'e2e-linux', 'Qualify the Go proxy sign-in relay', NOT_CANCELLED],
	[LINUX_BOX, 'e2e-linux', 'Qualify native retained FD SHA-256', NOT_CANCELLED],
	[LINUX_BOX, 'e2e-linux', 'Prepare authenticated managed HTTP validation tools', NOT_CANCELLED],
	[LINUX_BOX, 'e2e-linux', 'Qualify native managed HTTP public and retained output', NOT_CANCELLED],
	[LINUX_BOX, 'e2e-linux', 'Qualify native updater archive pipeline', NOT_CANCELLED],
	[LINUX_BOX, 'e2e-linux', 'Qualify archive crypto and bin parent source controls', NOT_CANCELLED],
	[
		COMMON_BOX,
		'shared-validation',
		'Check hotstring TOML files are sorted and formatted',
		"${{ !cancelled() && steps.common-lot.outputs.suite == 'hotstrings-format' }}"
	],
	[RELEASE_BOX, 'release', 'Create git tag', "steps.preflight.outputs.create_tag == 'true'"],
	[
		RELEASE_BOX,
		'release',
		'Create draft release, verify assets and publish',
		"steps.preflight.outputs.create_release == 'true'"
	],
	[
		RELEASE_BOX,
		'release',
		'Publish channel feed for Sparkle',
		"steps.preflight.outputs.skip_feed != 'true'"
	],
	// The release steps of package-macos (smoke test, startup evidence,
	// signing, appcast, keylayout, managed assets and diagnostics) run inside
	// the shared build-macos action; their predicates come from the reviewed
	// Mac stage contract.
	[
		MACOS_BOX,
		'launcher-native',
		'Retain scoped native Brew qualification receipt',
		'${{ always() }}'
	],
	[
		MACOS_BOX,
		'launcher-native',
		'Retain archive diagnostic session',
		"${{ always() && steps.swift-launcher-tests.outputs.archive_session_dir != '' }}"
	],
	[
		MACOS_BOX,
		'launcher-native',
		'Retain closed TIS diagnostic session',
		"${{ always() && steps.swift-launcher-tests.outcome != 'skipped' && steps.swift-launcher-tests.outputs.tis_session_dir != '' }}"
	],
	[
		MACOS_BOX,
		'launcher-native',
		'Upload Swift launcher failure transcript',
		"${{ failure() && steps.swift-launcher-tests.outcome == 'failure' }}"
	],
	[
		MACOS_BOX,
		'launcher-native',
		'Run signed Hammerspoon program provider inventory',
		'${{ always() }}'
	],
	[MACOS_BOX, 'launcher-native', 'Retain native Hammerspoon provider inventory', '${{ always() }}'],
	[MACOS_BOX, 'launcher-native', 'Observe native notification constructors', '${{ always() }}'],
	[
		MACOS_BOX,
		'launcher-native',
		'Retain native notification constructor observations',
		'${{ always() }}'
	],
	[MACOS_BOX, 'launcher-native', 'Observe native Apple Shortcuts discovery', '${{ always() }}'],
	[MACOS_BOX, 'launcher-native', 'Observe native global application switcher', '${{ always() }}'],
	[
		MACOS_BOX,
		'launcher-native',
		'Retain native global application switcher observations',
		'${{ always() }}'
	],
	[MACOS_BOX, 'launcher-native', 'Retain native Apple Shortcuts observation', '${{ always() }}'],
	[MACOS_BOX, 'launch', 'Retain launch evidence', 'always()'],
	[MACOS_BOX, 'launch', 'Retain failed launch evidence of this attempt', 'failure()'],
	[
		MACOS_BOX,
		'launch',
		'Retain source-bound AppleEvent launch qualification receipt',
		"${{ contains(format('__{0}__', env.MACOS_STAGE_SCENARIO), '__clean__') || contains(format('__{0}__', env.MACOS_STAGE_SCENARIO), '__karabiner_config__') }}"
	],
	[
		MACOS_BOX,
		'tooltip-canvas',
		'Retain native captures, source, provisioning and retirement receipts',
		'always()'
	],
	[
		WINDOWS_BOX,
		'test-ahk',
		'Download AutoHotkey v2 runtime',
		"steps.cache-ahk.outputs.cache-hit != 'true'"
	],
	[
		WINDOWS_BOX,
		'integration-ahk',
		'Download AutoHotkey v2 runtime',
		"steps.cache-ahk.outputs.cache-hit != 'true'"
	],
	[WINDOWS_BOX, 'e2e-ahk', 'Download E2E runtime', "steps.cache-ahk.outputs.cache-hit != 'true'"],
	[WINDOWS_BOX, 'package-windows', 'Sign and verify Ergoptia.exe', "inputs.release == 'true'"],
	// The antivirus surface record is kept whenever the AV gate wrote one, failed
	// gate included: that record is what explains the failure.
	[
		WINDOWS_BOX,
		'package-windows',
		'Keep the Ergoptia.exe antivirus surface record',
		"${{ always() && hashFiles('ergoptia-av-surface.json') != '' }}"
	],
	// The former-name exe alias that 1.1.x updaters download is copied from
	// the signed exe and signed below, so it exists on release runs only,
	// every channel included: a 1.1.x dev install reads the dev releases.
	[
		WINDOWS_BOX,
		'package-windows',
		'Copy the signed exe to the 1.1.x update name',
		"inputs.release == 'true'"
	],
	// The detached update-asset signatures (_shared/updater/data/asset_signing.json)
	// are made on release runs only, like the Authenticode signature above.
	[
		WINDOWS_BOX,
		'package-windows',
		'Sign the update asset (detached signature)',
		"inputs.release == 'true'"
	],
	[
		LINUX_BOX,
		'package-linux',
		'Sign the update asset (detached signature)',
		"inputs.release == 'true'"
	],
	[
		LINUX_BOX,
		'package-linux',
		'Checksum and sign the AppImage (its own update asset)',
		"inputs.release == 'true'"
	],
	// SignPath runs only once the maintainer configures it, and never for a dev prerelease.
	[
		WINDOWS_BOX,
		'package-windows',
		'Upload the unsigned Ergoptia.exe for SignPath',
		SIGNPATH_STABLE_RELEASE
	],
	[WINDOWS_BOX, 'package-windows', 'Submit the SignPath signing request', SIGNPATH_STABLE_RELEASE],
	[WINDOWS_BOX, 'test-ahk', 'Annotate AHK results', 'always()'],
	[WINDOWS_BOX, 'test-ahk', 'Publish AHK execution manifest', 'always()'],
	[WINDOWS_BOX, 'e2e-ahk', 'Retain E2E native streams', 'always()'],
	// The Windows Integration lots: each check runs once, in its own lot.
	[
		WINDOWS_BOX,
		'integration-ahk',
		'Install the shipped Kana layout for real probes',
		WINDOWS_NATIVE_LOT
	],
	[WINDOWS_BOX, 'test-ahk', 'Test native compiled startup admission', "matrix.module == 'meta'"],
	// The layout matrix shard installs the AltGr Ergopti build and tables its cells.
	[
		WINDOWS_BOX,
		'test-ahk',
		'Build and install the Ergopti AltGr layout for the layout matrix',
		"matrix.module == 'layout-matrix'"
	],
	[
		WINDOWS_BOX,
		'test-ahk',
		'Summarize the layout matrix (feature x layout)',
		"${{ always() && matrix.module == 'layout-matrix' }}"
	],
	[WINDOWS_BOX, 'integration-ahk', 'Receive managed Ollama file component', WINDOWS_NATIVE_LOT],
	[WINDOWS_BOX, 'integration-ahk', 'Run native desktop AHK cohorts', WINDOWS_NATIVE_LOT],
	[WINDOWS_BOX, 'integration-ahk', 'Receive the recovery and flow scenarios', WINDOWS_NATIVE_LOT],
	// The proxy relay runs end to end once, in the native lot, with its Go pin.
	[WINDOWS_BOX, 'integration-ahk', 'Read the pinned Go toolchain', WINDOWS_NATIVE_LOT],
	[WINDOWS_BOX, 'integration-ahk', 'Install the pinned Go toolchain', WINDOWS_NATIVE_LOT],
	[
		WINDOWS_BOX,
		'integration-ahk',
		'Run the proxy relay end to end through the fake network',
		WINDOWS_NATIVE_LOT
	],
	[
		WINDOWS_BOX,
		'integration-ahk',
		'Publish native desktop AHK evidence',
		'${{ always() && ' + WINDOWS_NATIVE_LOT + ' }}'
	],
	[
		WINDOWS_BOX,
		'integration-ahk',
		'Run the full-driver startup smoke',
		"matrix.lot == 'Driver startup'"
	],
	[
		WINDOWS_BOX,
		'integration-ahk',
		'Test fresh Git clone bootstrap and warm startup',
		"matrix.lot == 'Fresh clone bootstrap'"
	],
	[
		WINDOWS_BOX,
		'integration-ahk',
		'Publish startup diagnostics',
		"${{ always() && matrix.lot != 'Native cohorts and contracts' }}"
	],
	[
		WINDOWS_BOX,
		'launch-windows',
		'Qualify programmable hotstrings in the actual compiled package',
		NOT_CANCELLED
	],
	[
		WINDOWS_BOX,
		'launch-windows',
		'Upload mandatory compiled programmable package evidence',
		'always()'
	],
	[WINDOWS_BOX, 'launch-windows', 'Upload mandatory launch evidence', 'always()'],
	// Failed upgrade setup/launch must retain its negative receipt before the verdict.
	[WINDOWS_BOX, 'launch-windows', 'Upload mandatory compiled upgrade failure evidence', 'always()'],
	[LINUX_BOX, 'install-linux', 'Prepare the container', "env.INSTALL_KIND == 'install'"],
	[
		LINUX_BOX,
		'install-linux',
		'Verify source compiler and checkout',
		"env.INSTALL_KIND == 'install'"
	],
	[LINUX_BOX, 'install-linux', 'Create the installation user', "env.INSTALL_KIND == 'install'"],
	[
		LINUX_BOX,
		'install-linux',
		'Install as an ordinary user without runtime dependencies',
		"env.INSTALL_KIND == 'install'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'The installed tree is the one the daemon expects',
		"env.INSTALL_KIND == 'install'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Record mandatory archive installation evidence',
		"env.INSTALL_KIND == 'install'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Upload mandatory archive installation evidence',
		"env.INSTALL_KIND == 'install'"
	],
	// The Unit matrix has two kinds of rows: a module group on Ubuntu's LuaJIT,
	// or a distribution's own LuaJIT in a container. Each row runs its own kind.
	// Every row asks the change impact plan first; a row the plan leaves out
	// runs nothing and records its scoped-out envelope instead.
	[
		LINUX_BOX,
		'test-linux',
		'Install LuaJIT and native event dependencies',
		"matrix.group && steps.unit-scope.outputs.run == 'true'"
	],
	[
		LINUX_BOX,
		'test-linux',
		'Run the driver unit test suite',
		"matrix.group && steps.unit-scope.outputs.run == 'true'"
	],
	[
		LINUX_BOX,
		'test-linux',
		'Record a Unit row the change impact plan left out',
		"steps.unit-scope.outputs.run == 'false'"
	],
	[
		LINUX_BOX,
		'test-linux',
		'Record mandatory unit evidence',
		"matrix.group && steps.unit-scope.outputs.run == 'true'"
	],
	[
		LINUX_BOX,
		'test-linux',
		"The unit suite on this distribution's LuaJIT",
		"matrix.distro && steps.unit-scope.outputs.run == 'true'"
	],
	[
		LINUX_BOX,
		'test-linux',
		'Upload the native distro unit log',
		"${{ !cancelled() && matrix.distro && steps.unit-scope.outputs.run == 'true' }}"
	],
	[
		LINUX_BOX,
		'test-linux',
		'Record mandatory distro unit evidence',
		"matrix.distro && steps.unit-scope.outputs.run == 'true'"
	],
	// The Integration matrix has the same two kinds: the host rows (driver,
	// native) on Ubuntu, and the integration group on each distribution.
	[LINUX_BOX, 'integration-linux', 'Install LuaJIT and native event dependencies', 'matrix.group'],
	[
		LINUX_BOX,
		'integration-linux',
		"The integration group on this distribution's LuaJIT",
		'matrix.distro'
	],
	[
		LINUX_BOX,
		'integration-linux',
		'Upload the native distro integration log',
		'${{ !cancelled() && matrix.distro }}'
	],
	[LINUX_BOX, 'integration-linux', 'Record mandatory distro integration evidence', 'matrix.distro'],
	[LINUX_BOX, 'integration-linux', 'Record mandatory integration evidence', 'matrix.group'],
	[
		LINUX_BOX,
		'install-linux',
		'Install on ${{ env.INSTALL_IMAGE }} and verify the first run',
		"env.INSTALL_KIND == 'first'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Record mandatory first-install evidence',
		"env.INSTALL_KIND == 'first'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Upload mandatory first-install evidence',
		"env.INSTALL_KIND == 'first'"
	],
	[LINUX_BOX, 'install-linux', 'Download the .deb built above (deb)', "env.INSTALL_KIND == 'deb'"],
	[
		LINUX_BOX,
		'install-linux',
		'Install it the way a user would (deb)',
		"env.INSTALL_KIND == 'deb'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'The package installed the files the daemon reads (deb)',
		"env.INSTALL_KIND == 'deb'"
	],
	[LINUX_BOX, 'install-linux', 'Launch the installed binary (deb)', "env.INSTALL_KIND == 'deb'"],
	[
		LINUX_BOX,
		'install-linux',
		'The installed shared data tree resolves and opens (deb)',
		"env.INSTALL_KIND == 'deb'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Record mandatory .deb smoke evidence (deb)',
		"env.INSTALL_KIND == 'deb'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Upload mandatory .deb smoke evidence (deb)',
		"env.INSTALL_KIND == 'deb'"
	],
	[LINUX_BOX, 'install-linux', 'Tools the job itself needs (rpm)', "env.INSTALL_KIND == 'rpm'"],
	[LINUX_BOX, 'install-linux', 'Download the .rpm built above (rpm)', "env.INSTALL_KIND == 'rpm'"],
	[
		LINUX_BOX,
		'install-linux',
		'Install it the way a user would (rpm)',
		"env.INSTALL_KIND == 'rpm'"
	],
	[LINUX_BOX, 'install-linux', 'Launch the installed binary (rpm)', "env.INSTALL_KIND == 'rpm'"],
	[
		LINUX_BOX,
		'install-linux',
		'The installed shared data tree resolves and opens (rpm)',
		"env.INSTALL_KIND == 'rpm'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Record mandatory .rpm smoke evidence (rpm)',
		"env.INSTALL_KIND == 'rpm'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Upload mandatory .rpm smoke evidence (rpm)',
		"env.INSTALL_KIND == 'rpm'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Download the AppImage built above',
		"env.INSTALL_KIND == 'appimage'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Unpack it (no FUSE on this runner)',
		"env.INSTALL_KIND == 'appimage'"
	],
	[LINUX_BOX, 'install-linux', 'Launch it', "env.INSTALL_KIND == 'appimage'"],
	[
		LINUX_BOX,
		'install-linux',
		'Every bundled ELF file loads on the oldest supported LTS',
		"env.INSTALL_KIND == 'appimage'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Every bundled ELF file finds its libraries in the image or on the recipient list',
		"env.INSTALL_KIND == 'appimage'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'It runs on the glibc distributions and is refused in words on musl',
		"env.INSTALL_KIND == 'appimage'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'It shows its tray icon on Ubuntu 22.04, offline',
		"env.INSTALL_KIND == 'appimage'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'The bundled shared data tree resolves and opens',
		"env.INSTALL_KIND == 'appimage'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Record mandatory AppImage smoke evidence',
		"env.INSTALL_KIND == 'appimage'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Upload mandatory AppImage smoke evidence',
		"env.INSTALL_KIND == 'appimage'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Download the archive built above (archive)',
		"env.INSTALL_KIND == 'archive'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Install the GLib stack for the archive launcher (archive)',
		"env.INSTALL_KIND == 'archive'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Unpack and install the tarball the way a user would (archive)',
		"env.INSTALL_KIND == 'archive'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Launch what the tarball installed (archive)',
		"env.INSTALL_KIND == 'archive'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'The installed shared data tree resolves and opens (archive)',
		"env.INSTALL_KIND == 'archive'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Record mandatory archive smoke evidence (archive)',
		"env.INSTALL_KIND == 'archive'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Upload mandatory archive smoke evidence (archive)',
		"env.INSTALL_KIND == 'archive'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Tools the job itself needs (pkgbuild)',
		"env.INSTALL_KIND == 'pkgbuild'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Download the packages built above (pkgbuild)',
		"env.INSTALL_KIND == 'pkgbuild'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Build the release recipe with makepkg (pkgbuild)',
		"env.INSTALL_KIND == 'pkgbuild'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Install the package with pacman (pkgbuild)',
		"env.INSTALL_KIND == 'pkgbuild'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Launch what the package installed (pkgbuild)',
		"env.INSTALL_KIND == 'pkgbuild'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'The installed shared data tree resolves and opens (pkgbuild)',
		"env.INSTALL_KIND == 'pkgbuild'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Record mandatory Arch package smoke evidence (pkgbuild)',
		"env.INSTALL_KIND == 'pkgbuild'"
	],
	[
		LINUX_BOX,
		'install-linux',
		'Upload mandatory Arch package smoke evidence (pkgbuild)',
		"env.INSTALL_KIND == 'pkgbuild'"
	],
	...[
		'Download the Flatpak built above (flatpak)',
		'Read the Flatpak runtime version (flatpak)',
		'Restore the Flatpak runtimes (flatpak)',
		'Install the Flatpak toolchain (flatpak)',
		'Install the Flatpak the way a user would (flatpak)',
		'Launch the Flatpak (flatpak)',
		'The sandboxed shared data tree resolves and opens (flatpak)',
		'Record mandatory Flatpak smoke evidence (flatpak)',
		'Upload mandatory Flatpak smoke evidence (flatpak)'
	].map((name) => [LINUX_BOX, 'install-linux', name, "env.INSTALL_KIND == 'flatpak'"]),
	...[
		'Download the package to update to (update)',
		'Update every published release to it (update)',
		'Record mandatory published update evidence (update)',
		'Upload mandatory published update evidence (update)'
	].map((name) => [LINUX_BOX, 'install-linux', name, "env.INSTALL_KIND == 'update'"])
].map(macConditionEntry);
// e2e-linux runs each harness under !cancelled(), so a red one hides no other;
// tools/test/test-linux-ci-evidence.cjs pins which of its steps those are. The
// job is a domain matrix: each harness condition also names its own row, as
// tools/test/fixtures/linux-e2e-shards.json assigns it.
const HARNESS_JOB = 'e2e-linux';
/** A Linux E2E condition narrowed to the step's own matrix row. */
const linuxRow = (name, condition) =>
	LinuxE2E.has(name) ? LinuxE2E.condition(name, condition) : condition;

// A command whose exit status is a gate: a test runner, a verdict script, a
// package build, an install or a launch. `|| true` after one turns its failure
// green; `|| {` with an explicit failing exit is still allowed.
const GATE_COMMAND = new RegExp(
	[
		/\btests\/(?:run\.lua|e2e\/run_e2e\.lua|hardware\/|distro\/)/,
		/\brun_all\.ahk\b|\brun_e2e\.ahk\b|\brun_llm_[a-z_]+\.ahk\b/,
		/\bswift (?:test|build)\b|\bplutil -lint\b/,
		/_test\.py\b|\bmacos_launch_gate\.py\b|\bmacos-release-launch\.py\b|\bmacos_tooltip_canvas\.py\b/,
		/\blinux-ci-evidence\.cjs (?:verify|record)\b|\bvalidate-ahk-suite-manifest\.cjs\b/,
		/\btools\/test\/test-[\w-]+\.(?:py|cjs)\b/,
		/\brun-linux-distro-unit\.sh\b/,
		/\bnpm run (?:test|build)\b/,
		/\bformat_toml\.py\b/,
		/\binstall\.sh\b|\binstalled_layout_check\.lua\b/,
		/\btools\/build\/build[\w-]*\.(?:sh|ps1)\b/,
		/\s--help\b/
	]
		.map((pattern) => pattern.source)
		.join('|')
);
const SWALLOWED = /\|\|\s*(?:true\b|:(?=\s|$)|exit\s+0\b|echo\b)/;

// The release steps, in the only order that publishes a complete release: the
// tag before the release, the release before its feed, the changelog before
// the notes that embed it.
const RELEASE_ORDER = [
	'Download all build artifacts',
	PREFLIGHT,
	'Create git tag',
	'Create draft release, verify assets and publish',
	'Publish channel feed for Sparkle',
	'Build changelog section',
	'Write release body with platform sections'
];

// Seven days on a release run, so a next-day "Re-run failed jobs" still finds
// the gated files; package-windows runs on release runs only.
const ASSET_RETENTION = new Map([
	// Inside the shared build-macos action, whose release input is a string.
	['assets-macos', "${{ inputs.release == 'true' && 7 || 1 }}"],
	['assets-windows', '7'],
	['assets-linux', "${{ inputs.release == 'true' && 7 || 1 }}"]
]);

const errors = [];

/** Drops full-line comments, which may name a forbidden form to explain it. */
function codeOf(body) {
	return body
		.split('\n')
		.filter((line) => !line.trimStart().startsWith('#'))
		.join('\n');
}

/**
 * Reads the one-line entries of a job-level block mapping such as `with:`,
 * `secrets:` or `outputs:`; null when the job has no such block.
 * @param {string} body Job body.
 * @param {string} key Job-level key.
 * @param {string} where Job id, for the messages.
 * @returns {Map<string, string>|null}
 */
function mappingOf(body, key, where) {
	const lines = body.split('\n');
	const at = lines.findIndex((line) => new RegExp(`^ {4}${key}:\\s*$`).test(line));
	if (at < 0) return null;
	const entries = new Map();
	for (let index = at + 1; index < lines.length; index++) {
		const line = lines[index];
		if (line.trim() === '' || line.trimStart().startsWith('#')) continue;
		if (line.length - line.trimStart().length <= 4) break;
		const entry = /^ {6}([A-Za-z0-9_-]+):\s*(\S.*?)\s*$/.exec(line);
		if (!entry) {
			errors.push(
				`${where}: unreadable ${key} entry '${line.trim()}'; write one \`key: value\` per line`
			);
			continue;
		}
		if (entries.has(entry[1])) errors.push(`${where}: ${key}.${entry[1]} is set twice`);
		entries.set(entry[1], entry[2]);
	}
	return entries;
}

/** Runs `read`, recording a loader error instead of stopping every other check. */
function attempt(read) {
	try {
		return read();
	} catch (error) {
		errors.push(error.message);
		return null;
	}
}

/**
 * Returns a step's script as logical lines: comments dropped, and a line ending
 * in a bash `\` or a PowerShell backtick joined with the next.
 * @param {string} body Step body.
 * @returns {string[]}
 */
function logicalLines(body) {
	const joined = [];
	let pending = '';
	for (const line of pipeline.runOf(body) ?? []) {
		const text = line.trim();
		if (text.startsWith('#')) continue;
		if (/(?:\\|`)$/.test(text)) {
			pending += `${text.slice(0, -1)} `;
			continue;
		}
		joined.push(pending + text);
		pending = '';
	}
	if (pending !== '') joined.push(pending.trim());
	return joined;
}

/**
 * Proves a rule can fail: once `from` is replaced by `to` in the pipeline file
 * `rel`, `problemsOf` must report something for the mutated pipeline.
 * @param {string} what The review form this reproduces.
 * @param {string} rel Pipeline file to mutate.
 * @param {string} from Exact text, present once in the file.
 * @param {string} to Replacement.
 * @param {(files: Array<{rel: string, text: string}>) => string[]} problemsOf The rule.
 */
function mustCatch(what, rel, from, to, problemsOf) {
	const text = pipeline.file(rel);
	const count = text.split(from).length - 1;
	if (count !== 1) {
		errors.push(
			`self-check "${what}": expected one '${from.trim()}' in ${rel}, found ${count}; re-derive the fixture`
		);
		return;
	}
	const mutated = pipeline
		.files()
		.map((entry) => (entry.rel === rel ? { rel, text: text.replace(from, () => to) } : entry));
	let problems;
	try {
		problems = problemsOf(mutated);
	} catch (error) {
		problems = [error.message];
	}
	if (problems.length === 0)
		errors.push(`self-check "${what}" went unnoticed, so this rule cannot fail`);
}

// ========================================
// ========================================
// ======= 1/ The Root And Its Plan =======
// ========================================
// ========================================

const plan = pipeline.job(ROOT);
const planSteps = pipeline.steps(plan);
const planOutputs = mappingOf(plan, 'outputs', ROOT) ?? new Map();
if (planOutputs.size < MIN_PLAN_OUTPUTS) {
	errors.push(
		`${ROOT} declares ${planOutputs.size} plan output(s) (floor ${MIN_PLAN_OUTPUTS}); the outputs block moved`
	);
}
for (const [key, value] of planOutputs) {
	const source = new RegExp(`^\\$\\{\\{ steps\\.([A-Za-z0-9_-]+)\\.outputs\\.${key} \\}\\}$`).exec(
		value
	);
	if (!source) {
		errors.push(
			`${ROOT} output ${key} must forward \${{ steps.<id>.outputs.${key} }}, got: ${value}`
		);
		continue;
	}
	const owner = planSteps.find(
		(candidate) => pipeline.stepField(candidate.body, 'id') === source[1]
	);
	if (!owner) {
		errors.push(`${ROOT} output ${key} reads step '${source[1]}', which ${ROOT} does not have`);
	} else if (
		!(
			source[1] === 'scope' &&
			[
				...['lane', 'unit_scope', 'tail'].flatMap((name) =>
					['windows', 'macos', 'linux'].map((os) => name + '_' + os)
				),
				'common_site',
				'common_scope',
				'complete'
			].includes(key)
		) &&
		!(
			source[1] === 'qualification' &&
			key === 'native_qualification_profile' &&
			pipeline.stepField(owner.body, 'run') ===
				'node tools/ci/dev-release-qualification.cjs --publication-select >> "$GITHUB_OUTPUT"'
		) &&
		!(
			source[1] === 'contract' &&
			key === 'linux_bundle' &&
			pipeline.stepField(owner.body, 'run') === `bash ${LINUX_BUNDLE_SCRIPT} >> "$GITHUB_OUTPUT"`
		) &&
		!new RegExp(`\\bemit ${key} |"${key}=`).test(codeOf(owner.body))
	) {
		errors.push(`${ROOT} output ${key} reads step '${source[1]}', which never writes ${key}`);
	}
}
const COMMON_MATRIX = '${{ fromJSON(inputs.common_plan).matrix }}';
// The Common jobs that install the Playwright browsers name an Ubuntu release
// the locked Playwright supports (test-ubuntu-ci-acquisition.cjs); the others
// follow ubuntu-latest.
const COMMON_BROWSER_RUNNERS = new Map([
	['common-e2e', 'ubuntu-24.04'],
	['common-e2e-studio', 'ubuntu-24.04'],
	['common-site-a11y', 'ubuntu-24.04'],
	['common-testbuild', 'ubuntu-24.04'],
	['common-site-geometry', 'ubuntu-24.04']
]);
/** @param {string} id Common job id. @returns {string} Its required runner. */
const commonRunner = (id) => COMMON_BROWSER_RUNNERS.get(id) || 'ubuntu-latest';

/** Admit the one root plan transport and its complete cross-workflow consumer. */
function commonPlanProblems(files) {
	const problems = [];
	try {
		const root = YAML.parse(files.find((file) => file.rel === ENTRY).text, { uniqueKeys: true });
		const common = YAML.parse(files.find((file) => file.rel === COMMON_BOX).text, {
			uniqueKeys: true
		});
		const prepare = root.jobs['prepare-common'];
		assert.deepEqual(
			prepare,
			{
				name: 'Check formatting and plan shared tests',
				'runs-on': 'ubuntu-latest',
				outputs: { plan: '${{ steps.plan.outputs.plan }}' },
				steps: [
					{ uses: 'actions/checkout@v4' },
					{
						uses: 'actions/setup-node@v4',
						with: { 'node-version-file': '.node-version', cache: 'npm' }
					},
					{ uses: 'actions/setup-python@v5', with: { 'python-version': '3.12' } },
					{ run: 'npm ci' },
					{
						name: 'Check formatting',
						run: 'python3 -m pip install --disable-pip-version-check "ruff==$(node tools/lint/format.cjs --ruff-version)"\nnode tools/lint/format.cjs --check\n'
					},
					{
						name: 'Refuse AI assistant commit identities and attribution trailers',
						env: {
							EVENT_NAME: '${{ github.event_name }}',
							PUSH_BEFORE: '${{ github.event.before }}',
							PR_BASE: '${{ github.event.pull_request.base.sha }}'
						},
						run: 'set -euo pipefail\n# The checkout is shallow; a blobless fetch gives the commit graph cheaply.\ngit fetch --no-tags --filter=blob:none --unshallow origin\nif [ "$EVENT_NAME" = pull_request ]; then\n  base="$PR_BASE"\nelif [ "$EVENT_NAME" = push ] && [ -n "$PUSH_BEFORE" ] && ! printf \'%s\' "$PUSH_BEFORE" | grep -qE \'^0+$\'; then\n  base="$PUSH_BEFORE"\nelse\n  base="$(git merge-base origin/dev HEAD)"\nfi\n# A worker branch may still await the coordinator\'s author rewrite, so\n# only a push to dev or main fails here; other runs keep their proof.\nif [ "$EVENT_NAME" = push ] && { [ "$GITHUB_REF" = refs/heads/dev ] || [ "$GITHUB_REF" = refs/heads/main ]; }; then\n  node tools/lint/check-commit-identity.cjs --range "$base..HEAD"\nelif ! node tools/lint/check-commit-identity.cjs --range "$base..HEAD"; then\n  echo "::warning::Commits authored as an AI assistant must be rewritten before they reach dev."\nfi\n'
					},
					{
						name: 'Plan every canonical feature and additional suite',
						id: 'plan',
						run: 'set -euo pipefail\nnode tools/ci/js-feature-matrix.cjs plan\n'
					}
				]
			},
			'One genuine shallow formatter and plan producer'
		);
		for (const id of ['core', 'macos', 'windows', 'linux'])
			assert.deepEqual(
				root.jobs[id].needs,
				laneNeeds(id),
				'Every lane awaits formatting and release plan, Windows also its load check'
			);
		assert.equal(root.jobs.core.with.common_plan, '${{ needs.prepare-common.outputs.plan }}');
		assert.deepEqual(root.jobs.core.permissions, { contents: 'read', actions: 'read' });
		assert.deepEqual(common.on.workflow_call.inputs.common_plan, {
			description: 'Complete source/ref-bound plan from the shallow formatter checkout',
			required: true,
			type: 'string'
		});
		const unit = common.jobs['shared-validation'];
		assert.equal(unit.needs, undefined);
		assert.deepEqual(unit.strategy, {
			'fail-fast': false,
			matrix: '${{ fromJSON(inputs.common_plan).matrix }}'
		});
		assert.equal(unit.env.COMMON_LOT, '${{ matrix.lot }}');
		assert.equal(unit.env.COMMON_PLAN, '${{ inputs.common_plan }}');
		// The verdict admits every Unit and Integration lot against the whole plan.
		assert.equal(common.jobs['common-verdict'].env.COMMON_PLAN, '${{ inputs.common_plan }}');
		assert.deepEqual(
			unit.steps.filter((step) => step.id === 'common-lot'),
			[
				{
					name: 'Admit the complete Common lot map',
					id: 'common-lot',
					run: 'node tools/ci/js-feature-matrix.cjs select unit'
				}
			]
		);
		assert.ok(
			unit.steps.findIndex((step) => step.id === 'common-lot') <
				unit.steps.findIndex((step) => step.name === 'Install native validation tools')
		);
		// The Integration lots follow every Unit lot and admit the same whole plan.
		const integration = common.jobs['common-integration'];
		assert.deepEqual(integration.needs, ['shared-validation']);
		assert.deepEqual(integration.strategy, {
			'fail-fast': false,
			matrix: '${{ fromJSON(inputs.common_plan).integration_matrix }}'
		});
		assert.equal(integration.env.COMMON_LOT, '${{ matrix.lot }}');
		assert.equal(integration.env.COMMON_PLAN, '${{ inputs.common_plan }}');
		assert.deepEqual(
			integration.steps.filter((step) => step.id === 'common-lot'),
			[
				{
					name: 'Admit the complete Common integration lot map',
					id: 'common-lot',
					run: 'node tools/ci/js-feature-matrix.cjs select integration'
				}
			]
		);
		assert.ok(
			integration.steps.findIndex((step) => step.id === 'common-lot') <
				integration.steps.findIndex((step) => step.name === 'Install native integration tools')
		);
		// The E2E jobs run beside them; Build waits for both stages.
		assert.deepEqual(common.jobs['common-e2e'].needs, ['shared-validation']);
		const expectedReads = [
			[ENTRY, '      common_plan: ${{ needs.prepare-common.outputs.plan }}'],
			[COMMON_BOX, '      matrix: ${{ fromJSON(inputs.common_plan).matrix }}'],
			[COMMON_BOX, '      COMMON_PLAN: ${{ inputs.common_plan }}'],
			[COMMON_BOX, '      matrix: ${{ fromJSON(inputs.common_plan).integration_matrix }}'],
			[COMMON_BOX, '      COMMON_PLAN: ${{ inputs.common_plan }}'],
			[COMMON_BOX, '      COMMON_PLAN: ${{ inputs.common_plan }}']
		];
		const reads = files.flatMap((file) =>
			file.text
				.split('\n')
				.filter((line) => /needs\.prepare-common\.outputs|inputs\.common_plan/.test(line))
				.map((line) => [file.rel, line])
		);
		assert.deepEqual(reads, expectedReads, 'No extra or foreign root plan readers');
	} catch (error) {
		problems.push('Common root plan transport: ' + error.message);
	}
	return problems;
}

const LUA_TIMING_RETENTION = [
	{
		file: LINUX_BOX,
		job: 'test-linux',
		producer: 'Run the driver unit test suite',
		after: 'Emit failed unit assertions from the unit log',
		directory: 'apps/ergoptia/src/linux',
		step: 'Retain Linux Lua timing diagnostics',
		// Only a module-group row runs the reporter; a distribution row keeps its raw log.
		condition: '${{ !cancelled() && matrix.group }}',
		artifact:
			'lua-timings-linux-unit-${{ matrix.group }}-${{ github.sha }}-${{ github.run_id }}-${{ github.run_attempt }}',
		path: '${{ runner.temp }}/linux-lua.json',
		command:
			'node ../../../../tools/test/report.cjs --name linux-lua --json "${{ runner.temp }}/linux-lua.json" -- luajit tests/run.lua --module="$LINUX_UNIT_GROUP" 2>&1 | tee "$RUNNER_TEMP/linux-unit.log"'
	},
	{
		file: MACOS_BOX,
		job: 'test-hs',
		producer: 'Run unit + meta tests',
		after: 'Run unit + meta tests',
		directory: 'apps/ergoptia/src/macos',
		step: 'Retain macOS Lua timing diagnostics',
		condition: '${{ !cancelled() }}',
		artifact:
			'lua-timings-macos-unit-${{ fromJSON(steps.stage-selection.outputs.cell).role }}-${{ fromJSON(steps.stage-selection.outputs.cell).scenario }}-${{ github.sha }}-${{ github.run_id }}-${{ github.run_attempt }}',
		path: '${{ runner.temp }}/macos-lua.json',
		command:
			'node ../../../../tools/test/report.cjs --name macos-lua --json "${{ runner.temp }}/macos-lua.json" -- lua5.4 tests/run.lua --module="$MACOS_UNIT_GROUP"'
	}
];

/** The jobs of its own stage a lot consumer also needs, authored independently of the roles owner. */
const SAME_STAGE_NEEDS = Object.freeze({
	'e2e-hs': Object.freeze(['e2e-ollama-build']),
	'apple-e2e': Object.freeze(['apple-ollama-build']),
	// Build waits for both shared UI E2E jobs, whose first plans the site, and
	// for the Integration lots that run beside them.
	'common-build': Object.freeze(['common-e2e-studio', 'common-integration'])
});
/** Admits only each matrix include and its exact authored stage-plan producer. */
/** Bind every human-lot output read to its exact adjacent producer and closed field. */
function lotTransport(source, rel) {
	const ranges = [];
	const problems = [];
	try {
		const document = YAML.parse(source, { uniqueKeys: true });
		const jobs = pipeline.jobsOfText(source, rel);
		const routes =
			rel === MACOS_BOX
				? [
						...[
							['e2e-ollama-build', 'e2e_ollama_build_matrix'],
							['e2e-hs', 'e2e_matrix'],
							['apple-ollama-build', 'apple_ollama_build_matrix'],
							['apple-e2e', 'apple_e2e_matrix']
						].map(([consumer, matrix]) => [
							'integration-hs',
							consumer,
							'stage-plan',
							matrix,
							'e2e_metadata',
							'Resolve exact E2E stage roles',
							'node tools/ci/macos-stage-roles.cjs plan e2e'
						]),
						...[
							['launch', 'testbuild_matrix'],
							['apple-launch', 'apple_launch_matrix']
						].map(([consumer, matrix]) => [
							'package-macos',
							consumer,
							'stage-plan',
							matrix,
							'testbuild_metadata',
							'Resolve exact test-build stage roles',
							'node tools/ci/macos-stage-roles.cjs plan testbuild'
						])
					]
				: rel === COMMON_BOX
					? [
							[
								'common-e2e',
								'common-build',
								'site-plan',
								'site_matrix',
								'site_metadata',
								'Plan both production site targets',
								'node tools/ci/site-matrix.cjs plan'
							],
							[
								'common-build',
								'common-site-a11y',
								'site-plan',
								'site_a11y_matrix',
								'site_metadata',
								'Admit the complete production site map',
								'node tools/ci/site-matrix.cjs admit'
							],
							[
								'common-build',
								'common-testbuild',
								'site-plan',
								'site_matrix',
								'site_metadata',
								'Admit the complete production site map',
								'node tools/ci/site-matrix.cjs admit'
							]
						]
					: rel === LINUX_BOX
						? [
								[
									'package-linux',
									'install-linux',
									'install-plan',
									'install_matrix',
									'install_metadata',
									'Plan every authored installation lot',
									'node tools/ci/linux-install-matrix.cjs'
								]
							]
						: [];
		if (rel === MACOS_BOX) assert.deepEqual(macStageProblems(source), []);
		for (const [producer, consumer, id, matrix, metadata, name, run] of routes) {
			const preceding = document.jobs[producer],
				receiving = document.jobs[consumer];
			// Every stage waits for the one stage before it, on every lane. A
			// matrix cell cannot need another cell, so the Mac E2E job also needs
			// the job of the managed Ollama builds its cells receive.
			const predecessors = [producer, ...(SAME_STAGE_NEEDS[consumer] ?? [])];
			assert.deepEqual(receiving.needs, predecessors, 'Exact immediate lot predecessor required');
			const outputs =
				id === 'site-plan' || id === 'install-plan'
					? [matrix === 'site_a11y_matrix' ? 'a11y_matrix' : 'matrix', 'metadata']
					: [matrix, metadata];
			for (const [index, key] of [matrix, metadata].entries())
				assert.equal(
					preceding.outputs[key],
					'${{ steps.' + id + '.outputs.' + outputs[index] + ' }}'
				);
			const expected = { name, id, run };
			if (rel === MACOS_BOX && producer === 'package-macos')
				expected.env = { MACOS_LAUNCH_SCENARIOS: '${{ steps.profile.outputs.scenarios }}' };
			assert.deepEqual(
				preceding.steps.filter((step) => step.id === id),
				[expected],
				'Mandatory exact lot producer required'
			);
			const expression = '${{ fromJSON(needs.' + producer + '.outputs.' + matrix + ') }}';
			assert.deepEqual(receiving.strategy, { 'fail-fast': false, matrix: expression });
			const selected = 'fromJSON(needs.' + producer + '.outputs.' + metadata + ')[matrix.lot]';
			const fields = [[6, 'matrix', expression]];
			if (rel === MACOS_BOX) {
				fields.push(
					[4, 'runs-on', '${{ ' + selected + '.runner }}'],
					[4, 'timeout-minutes', '${{ ' + selected + '.timeout_minutes }}']
				);
				const env = {
					MACOS_STAGE_LOT: '${{ matrix.lot }}',
					MACOS_STAGE_METADATA: '${{ needs.' + producer + '.outputs.' + metadata + ' }}',
					MACOS_STAGE_CELL: '${{ toJSON(' + selected + ') }}',
					...Object.fromEntries(
						['role', 'runner', 'architecture', 'scenario'].map((field) => [
							'MACOS_STAGE_' + field.toUpperCase(),
							'${{ ' + selected + '.' + field + ' }}'
						])
					)
				};
				assert.deepEqual(receiving.env, env);
				for (const [key, value] of Object.entries(env))
					if (key !== 'MACOS_STAGE_LOT') fields.push([6, key, value]);
			} else if (rel === COMMON_BOX) {
				const env = {
					SITE_LOT: '${{ matrix.lot }}',
					SITE_METADATA: '${{ needs.' + producer + '.outputs.' + metadata + ' }}',
					ERGOPTI_SITE_TARGET: '${{ ' + selected + '.target }}',
					BASE_PATH: '${{ ' + selected + '.base_path }}',
					ERGOPTI_SITE_SOURCE_SHA: '${{ github.sha }}'
				};
				// Each accessibility cell names the shard of the scan it runs.
				if (consumer === 'common-site-a11y') env.SITE_A11Y_SHARD = '${{ matrix.shard }}';
				assert.deepEqual(receiving.env, env);
				for (const key of ['SITE_METADATA', 'ERGOPTI_SITE_TARGET', 'BASE_PATH'])
					fields.push([6, key, env[key]]);
				assert.deepEqual(
					receiving.steps.filter((step) => step.id === 'site-plan'),
					[
						{
							name: 'Admit the complete production site map',
							id: 'site-plan',
							run: 'node tools/ci/site-matrix.cjs admit'
						}
					]
				);
				assert.equal(
					receiving.steps[3].id,
					'site-plan',
					'Admit the whole map before any production action'
				);
			} else {
				const env = Object.fromEntries(
					['id', 'kind', 'distro', 'image', 'prep', 'known'].map((field) => [
						'INSTALL_' + field.toUpperCase(),
						'${{ ' + selected + '.' + field + ' }}'
					])
				);
				assert.deepEqual(receiving.env, env);
				assert.equal(receiving.container, '${{ ' + selected + '.container }}');
				fields.push(
					[4, 'container', receiving.container],
					...Object.entries(env).map(([key, value]) => [6, key, value])
				);
				assert.deepEqual(receiving.steps[0], {
					name: 'Require a declared installation lot',
					shell: 'sh',
					run: 'set -eu\ntest -n "$INSTALL_ID"\ncase "$INSTALL_KIND" in\n  install|first|deb|rpm|appimage|archive|flatpak|pkgbuild|update) ;;\n  *) exit 1 ;;\nesac\n'
				});
				assert.equal(preceding.steps.at(-1).id, id, 'Plan only after mandatory packaging evidence');
			}
			const body = jobs.find((job) => job.id === consumer).body;
			for (const [indent, key, value] of fields) {
				const line = ' '.repeat(indent) + key + ': ' + value + '\n';
				assert.equal(body.split(line).length, 2, 'One exact metadata read field required');
				const start = source.indexOf(body) + body.indexOf(line) + indent + key.length + 2;
				ranges.push({ start, end: start + value.length });
			}
		}
	} catch (error) {
		problems.push(rel + ': human lot transport refused: ' + error.message);
		return { ranges: [], problems };
	}
	return { ranges, problems };
}

/** Keep release-plan outputs at validate and feature matrices at their exact consumers. */
function planReferenceProblems(files) {
	const problems = commonPlanProblems(files);
	for (const file of files) {
		const transport = lotTransport(file.text, file.rel);
		problems.push(...transport.problems);
		const macReferences = transport.ranges;
		const consumers =
			file.rel === COMMON_BOX
				? pipeline.jobsOfText(file.text, file.rel).filter((job) => job.id === 'shared-validation')
				: [];
		const consumer = consumers.length === 1 ? consumers[0] : null;
		const consumerStart = consumer
			? file.text.split('\n').slice(0, consumer.line).join('\n').length + 1
			: -1;
		const strategy =
			consumer && /^ {4}strategy:\n((?: {6}[^\n]*(?:\n|$)|\n)*)/m.exec(consumer.body);
		const matrixField = strategy && /^ {6}matrix: ([^\n]+)$/m.exec(strategy[0]);
		const matrixStart =
			matrixField && matrixField[1] === COMMON_MATRIX
				? consumerStart + strategy.index + matrixField.index + '      matrix: '.length
				: -1;
		for (const match of file.text.matchAll(/needs\.([A-Za-z0-9_-]+)\.outputs\.([A-Za-z0-9_-]+)/g)) {
			const owner = pipeline.jobsOfText(file.text, file.rel).find((job) => {
				const start = file.text.indexOf(job.body);
				return match.index >= start && match.index < start + job.body.length;
			});
			if (
				macReferences.some(
					({ start, end }) => match.index >= start && match.index + match[0].length <= end
				)
			)
				continue;
			if (
				file.rel === RELEASE_BOX &&
				RELEASE_ONLY_JOBS.includes(owner?.id) &&
				match[1] === 'publication-plan' &&
				planOutputs.has(match[2])
			)
				continue;
			// The update proof builds once and hands its own releases to its Macs.
			if (file.rel === UPDATE_PROOF_BOX && match[0] === 'needs.build.outputs.releases') continue;
			// The Apple silicon verdict names, to the one job after it, what no Mac ran.
			if (owner?.id === 'apple-unproven' && match[0] === 'needs.apple-ok.outputs.unproven')
				continue;
			if (
				file.rel === ENTRY &&
				owner?.id === 'core' &&
				match[1] === 'prepare-common' &&
				match[2] === 'plan' &&
				commonPlanProblems(files).length === 0
			)
				continue;
			if (match[1] !== ROOT) {
				problems.push(
					`needs.${match[1]}.outputs.${match[2]} is read, but the plan lives in ${ROOT} alone`
				);
			} else if (!planOutputs.has(match[2])) {
				problems.push(
					`needs.${ROOT}.outputs.${match[2]} is read but ${ROOT} declares no such output`
				);
			}
		}
	}
	return problems;
}
errors.push(...planReferenceProblems(pipeline.files()));

// Each output remains private to its actual matrix include and canonical producer.
for (const [producer, consumer, stage, roleStep, role] of [
	[
		'integration-hs',
		'e2e-hs',
		'e2e',
		'Run virtual-keyboard harness (stubbed hs.* — no real Hammerspoon)',
		'e2e-hs'
	],
	[
		'package-macos',
		'launch',
		'testbuild',
		'Install, launch and judge every scenario of the lot',
		'launch'
	]
]) {
	const key = stage + '_matrix';
	const reference = 'needs.' + producer + '.outputs.' + key;
	const include = '      matrix: ${{ fromJSON(' + reference + ') }}\n';
	const roleHead = '      - name: ' + roleStep + '\n';
	const rolePrefix = macConditionalPrefix(roleHead, consumer);
	assert.ok(rolePrefix.endsWith('        if: ' + macRole.condition(role) + '\n'));
	for (const [label, before, after] of [
		['foreign producer', include, include.replace('needs.' + producer, 'needs.foreign')],
		['unknown key', include, include.replace('.outputs.' + key, '.outputs.foreign')],
		['wrong consumer', '  ' + consumer + ':\n', '  foreign-consumer:\n'],
		[
			'changed producer command',
			'run: node tools/ci/macos-stage-roles.cjs plan ' + stage + '\n',
			'run: echo foreign-plan\n'
		],
		[
			'changed producer output',
			key + ': ${{ steps.stage-plan.outputs.' + key + ' }}',
			key + ': ${{ steps.foreign.outputs.' + key + ' }}'
		],
		[
			'foreign role',
			rolePrefix,
			rolePrefix.replace(
				"env.MACOS_STAGE_ROLE == '" + role + "'",
				"env.MACOS_STAGE_ROLE == 'foreign'"
			)
		],
		[
			'extra reader inside the legitimate consumer',
			roleHead,
			'      - name: Foreign matrix reader\n        run: echo "${{ ' +
				reference +
				' }}"\n' +
				roleHead
		]
	])
		mustCatch(
			'Mac ' + stage + ' matrix: ' + label,
			MACOS_BOX,
			before,
			after,
			planReferenceProblems
		);
}

/**
 * Lists how the root could stop running its checks as written, or plan from a
 * partial history: it checks out once, at the default depth, and no step
 * before the deepening one fetches history; after its setup it runs exactly
 * the four checks, each with its exact command, then the deepening step with
 * its exact script, then the two plan steps.
 * @param {Array<{rel: string, text: string}>} files The pipeline.
 * @returns {string[]}
 */
function rootProblems(files) {
	const problems = [];
	const root = pipeline
		.jobsOfText(files.find((entry) => entry.rel === ENTRY).text, ENTRY)
		.find((candidate) => candidate.id === ROOT);
	if (!root) return [`ci.yml has no ${ROOT} job`];
	const rootSteps = pipeline.steps(root.body);
	// The checks were written against a depth-1 clone without tags; a deeper
	// checkout changes what the test:js gates that shell out to git see.
	const checkouts = rootSteps.filter((candidate) =>
		/^actions\/checkout@/.test(pipeline.stepField(candidate.body, 'uses') ?? '')
	);
	if (checkouts.length !== 1 || pipeline.stepField(checkouts[0].body, 'with') !== null) {
		problems.push(
			`${ROOT} must check out once, with no with: block: its checks run on the default depth-1 clone`
		);
	}
	const deepenAt = rootSteps.findIndex((candidate) => candidate.name === DEEPEN_STEP);
	for (const earlier of deepenAt < 0 ? rootSteps : rootSteps.slice(0, deepenAt)) {
		const fetching = logicalLines(earlier.body).find((line) => HISTORY_FETCH.test(line));
		if (fetching !== undefined) {
			problems.push(
				`${ROOT} step "${earlier.name || earlier.body.trim().split('\n')[0]}" fetches history before ` +
					`"${DEEPEN_STEP}", so the checks would not run on the depth-1 clone: ${fetching}`
			);
		}
	}
	const setupAt = rootSteps.findIndex((candidate) => candidate.name === VALIDATE_SETUP);
	const after =
		setupAt < 0
			? []
			: rootSteps.slice(setupAt + 1).filter((step) => step.name !== 'Select native OS lanes');
	const expected = [
		DEEPEN_STEP,
		...PLAN_STEPS,
		'Select the proposed one-candidate native qualification',
		'Plan the native lanes the changes affect',
		'Persist the exact validated publication plan',
		'Retain the plan for failed-job reruns'
	];
	const qualifier = after.at(-4);
	if (
		pipeline.stepField(qualifier?.body ?? '', 'run') !==
		'node tools/ci/dev-release-qualification.cjs --publication-select >> "$GITHUB_OUTPUT"'
	)
		problems.push('the native qualification selector must use the sole typed owner');
	for (const field of ['RELEASE', 'PRERELEASE', 'CHANNEL', 'TAG', 'VERSION']) {
		if (
			!qualifier?.body.includes(
				'          ERGOPTI_DEV_RELEASE_' +
					field +
					': ${{ steps.meta.outputs.' +
					field.toLowerCase() +
					' }}'
			)
		)
			problems.push('qualification must bind the current plan ' + field);
	}
	if (JSON.stringify(after.map((candidate) => candidate.name)) !== JSON.stringify(expected)) {
		problems.push(
			`${ROOT} must run exactly, after "${VALIDATE_SETUP}": ${expected.join(' | ')}; ` +
				`got: ${after.map((candidate) => candidate.name).join(' | ')}`
		);
		return problems;
	}
	const producer = after.at(-2),
		upload = after.at(-1);
	if (
		pipeline.stepField(producer.body, 'run') !==
		'node tools/ci/publication-plan.cjs create ci-publication-plan.json'
	)
		problems.push('Validate must persist its final source/run-bound plan.');
	const uploadValue = YAML.parse('steps:\n' + upload.body).steps[0];
	if (
		JSON.stringify(uploadValue) !==
		JSON.stringify({
			name: 'Retain the plan for failed-job reruns',
			uses: 'actions/upload-artifact@v4',
			with: {
				name: 'ci-publication-plan-${{ github.sha }}-${{ github.run_id }}',
				path: 'ci-publication-plan.json',
				'if-no-files-found': 'error',
				overwrite: true
			}
		})
	)
		problems.push('Validate must retain its exact terminal plan artifact.');
	const bound = YAML.parse('steps:\n' + producer.body).steps[0];
	for (const [key, owner] of Object.entries({
		release: 'meta',
		version: 'meta',
		tag: 'meta',
		title: 'meta',
		prerelease: 'meta',
		channel: 'meta',
		linux_bundle: 'contract',
		native_qualification_profile: 'qualification',
		lane_windows: 'scope',
		lane_macos: 'scope',
		lane_linux: 'scope'
	}))
		if (
			bound.env['CI_PLAN_' + key.toUpperCase()] !==
			'${{ steps.' + owner + '.outputs.' + key + ' }}'
		)
			problems.push('Retained plan binding differs: ' + key);
	if (bound.env.CI_OS_SELECTION !== "${{ inputs.os_lanes || 'all' }}")
		problems.push('Retained plan selection differs.');
	for (const [name, command] of COMMON_FORMAT_CHECKS) {
		const matches = files.flatMap((entry) =>
			pipeline.jobsOfText(entry.text, entry.rel).flatMap((job) =>
				pipeline
					.steps(job.body)
					.filter((step) => step.name === name)
					.map((step) => ({ entry, job, step }))
			)
		);
		if (
			matches.length !== 1 ||
			matches[0].entry.rel !== COMMON_BOX ||
			matches[0].job.id !== 'shared-validation' ||
			pipeline.stepField(matches[0].step.body, 'run') !== command ||
			pipeline.stepField(matches[0].step.body, 'if') !==
				"${{ !cancelled() && steps.common-lot.outputs.suite == 'hotstrings-format' }}" ||
			pipeline.stepField(matches[0].step.body, 'continue-on-error') !== null
		)
			problems.push(
				'The real hotstring TOML check must run exactly once in its mandatory Common lot.'
			);
	}
	const deepen = pipeline.runOf(after[0].body) ?? [];
	if (JSON.stringify(deepen) !== JSON.stringify(DEEPEN_SCRIPT)) {
		const differs = deepen.findIndex((line, index) => line !== DEEPEN_SCRIPT[index]);
		problems.push(
			`${ROOT} step "${DEEPEN_STEP}" must run exactly its pinned script; first difference at line ` +
				`${(differs < 0 ? Math.min(deepen.length, DEEPEN_SCRIPT.length) : differs) + 1}: ` +
				`${deepen[differs] ?? '(missing)'}`
		);
	}
	return problems;
}

errors.push(...rootProblems(pipeline.files()));
for (const [what, from, to] of [
	[
		'fetch-depth: 0 on the root checkout',
		'    steps:\n      # A depth-1 clone without tags, which the checks below expect.\n      - uses: actions/checkout@v4\n',
		'    steps:\n      # A depth-1 clone without tags, which the checks below expect.\n      - uses: actions/checkout@v4\n        with:\n          fetch-depth: 0\n'
	],
	[
		'a history fetch between the checkout and the setup',
		'      - uses: actions/checkout@v4\n\n      - uses: actions/setup-python@v5\n',
		'      - uses: actions/checkout@v4\n\n      - name: Fetch all history\n        run: git fetch --depth=2147483647 --tags origin\n\n      - uses: actions/setup-python@v5\n'
	],
	[
		'a history fetch inside the setup step',
		'      - name: Prepare plan validation\n',
		'      - name: Fetch history\n        run: git pull --unshallow\n\n      - name: Prepare plan validation\n'
	],
	[
		'the deepening fetch without --unshallow',
		'        unshallow=(--unshallow)\n',
		'        unshallow=()\n'
	],
	[
		'the deepening fetch without --tags',
		' --filter=blob:none "${unshallow[@]}" --tags origin; then\n',
		' --filter=blob:none "${unshallow[@]}" origin; then\n'
	],
	[
		'the deepening fetch tried once',
		'          for attempt in 1 2 3; do\n',
		'          for attempt in 1; do\n'
	],
	[
		'a failed deepening fetch forgiven',
		'                  exit 1\n              fi\n              echo "::warning::',
		'                  exit 0\n              fi\n              echo "::warning::'
	],
	[
		'the completeness check dropped',
		'          if [ "$(git rev-parse --is-shallow-repository)" != false ]; then\n',
		'          if false; then\n'
	],
	['the deepening step dropped', DEEPEN_TEXT, '']
]) {
	mustCatch(what, ENTRY, from, to, rootProblems);
}
// Moving the fetch ahead of the checks is two edits, so it gets its own copy.
{
	const text = pipeline.file(ENTRY);
	const deepen = `${DEEPEN_TEXT}\n`;
	const setup = `      - name: ${VALIDATE_SETUP}\n`;
	if (text.split(deepen).length !== 2 || text.split(setup).length !== 2) {
		errors.push('self-check "the deepening fetch before the checks": re-derive the fixture');
	} else {
		const moved = text.replace(deepen, '').replace(setup, () => `${deepen}${setup}`);
		const files = pipeline
			.files()
			.map((entry) => (entry.rel === ENTRY ? { rel: ENTRY, text: moved } : entry));
		if (rootProblems(files).length === 0) {
			errors.push(
				'self-check "the deepening fetch before the checks" went unnoticed, so this rule cannot fail'
			);
		}
	}
}

// The Linux lane names its tarball with this output and release writes it into
// the notes and a shell command, so an unsafe name must fail the plan.
// The step runs the Linux bundle contract script, which the fast prerelease
// plan shares; the refusal is read from that script.
const contract = attempt(() => {
	const run = pipeline.runOf(pipeline.step(plan, 'Load the Linux release artifact contract'));
	if (run.join('\n') !== `bash ${LINUX_BUNDLE_SCRIPT} >> "$GITHUB_OUTPUT"`) return [];
	return require('node:fs')
		.readFileSync(require('node:path').join(pipeline.ROOT, LINUX_BUNDLE_SCRIPT), 'utf8')
		.split('\n');
});
if (contract !== null) {
	const at = (pattern) => contract.findIndex((line) => pattern.test(line.trim()));
	const checkAt = at(
		/^if \[\[ ! "\$asset_name" =~ \^\[A-Za-z0-9\._\+-\]\+\\\.tar\\\.gz\$ \]\]; then$/
	);
	const exitAt = at(/^exit 1$/);
	const emitAt = at(/^echo "linux_bundle=\$asset_name"$/);
	if (checkAt < 0 || !(checkAt < exitAt && exitAt < emitAt)) {
		errors.push(
			'plan must refuse an unsafe Linux bundle name (exit 1) before it emits linux_bundle'
		);
	}
}

// ======================================
// ======================================
// ======= 2/ The Lane Callers ==========
// ======================================
// ======================================

// What each caller needs is pinned with the graph shape in section 3.
/** Keep release qualification inputs and the independent shallow inventory producer exact. */
function callerInputProblems(id, inputs) {
	const problems = [];
	if (inputs.get('release') !== RELEASE_INPUT) {
		problems.push(
			`caller ${id} must pass release: ${RELEASE_INPUT}, got: ${inputs.get('release')}`
		);
	}
	for (const [key, value] of inputs) {
		if (key === 'release') continue;
		if (id === 'core' && key === 'common_plan') {
			if (value !== '${{ needs.prepare-common.outputs.plan }}')
				problems.push('Common plan must come from the mandatory shallow formatter owner');
			continue;
		}
		// Each lane receives its own Unit scope, Common the site chain decision.
		if (key === 'unit_scope' && id !== 'core') {
			if (value !== `\${{ needs.${ROOT}.outputs.unit_scope_${id} }}`)
				problems.push(`caller ${id} must pass its own Unit scope, got: ${value}`);
			continue;
		}
		// Whether the plan runs its later stages, as a Boolean.
		if (key === 'tail' && id !== 'core') {
			if (value !== `\${{ needs.${ROOT}.outputs.tail_${id} == 'true' }}`)
				problems.push(`caller ${id} must pass its own later stages decision, got: ${value}`);
			continue;
		}
		if (key === 'site' && id === 'core') {
			if (value !== `\${{ needs.${ROOT}.outputs.common_site == 'true' }}`)
				problems.push(`Common must receive the site chain decision as a Boolean, got: ${value}`);
			continue;
		}
		if (value !== `\${{ needs.${ROOT}.outputs.${key} }}`) {
			problems.push(
				`caller ${id} must pass ${key}: \${{ needs.${ROOT}.outputs.${key} }}, got: ${value}`
			);
		}
	}
	if (id === 'core' && !inputs.has('common_plan'))
		problems.push('Common caller requires the complete shallow formatter plan');
	return problems;
}

// Release reads only the dispatch selection and the lane results, and its
// publication secrets only on a push: the release job cannot run otherwise.
const PUBLICATION_INPUTS = [
	['os_lanes', "${{ inputs.os_lanes || 'all' }}"],
	['lane_results', '${{ toJSON(needs) }}']
];
const PUBLICATION_SECRETS = [
	'PAT_ERGOPTI',
	'HOMEBREW_TAP_TOKEN',
	'WINDOWS_SIGNING_CERTIFICATE_BASE64',
	'WINDOWS_SIGNING_CERTIFICATE_PASSWORD',
	'WINDOWS_SIGNER_SUBJECT',
	'SIGNPATH_API_TOKEN'
];
/** Lists how the Release caller could leak a secret or forge the lane results. */
function publicationCallerProblems(body) {
	const problems = [];
	const inputs = [...(mappingOf(body, 'with', PUBLICATION) ?? new Map())];
	if (JSON.stringify(inputs) !== JSON.stringify(PUBLICATION_INPUTS))
		problems.push(`${PUBLICATION} must pass exactly ${JSON.stringify(PUBLICATION_INPUTS)}`);
	const secrets = [...(mappingOf(body, 'secrets', PUBLICATION) ?? new Map())];
	const expected = PUBLICATION_SECRETS.map((key) => [
		key,
		`\${{ github.event_name == 'push' && secrets.${key} || '' }}`
	]);
	if (JSON.stringify(secrets) !== JSON.stringify(expected))
		problems.push(`${PUBLICATION} must pass each publication secret on a push only`);
	if (pipeline.field(body, 'if') !== MANUAL_VERDICT_IF)
		problems.push(`${PUBLICATION} must run after every lane, whatever their results`);
	return problems;
}
const publicationBody = pipeline.job(PUBLICATION);
errors.push(...publicationCallerProblems(publicationBody));
for (const [label, before, after] of [
	['dropped lane results', '      lane_results: ${{ toJSON(needs) }}\n', ''],
	['forged selection', "${{ inputs.os_lanes || 'all' }}", "'all'"],
	[
		'ungated token',
		"PAT_ERGOPTI: ${{ github.event_name == 'push' && secrets.PAT_ERGOPTI || '' }}",
		'PAT_ERGOPTI: ${{ secrets.PAT_ERGOPTI }}'
	],
	['skipped on a red lane', 'if: always() && !cancelled()', 'if: success()']
]) {
	const altered = publicationBody.replace(before, after);
	assert.notEqual(altered, publicationBody, label);
	assert.ok(publicationCallerProblems(altered).length > 0, label);
}

const callers = pipeline.calls().filter((call) => call.id !== PUBLICATION && !isBeside(call.id));
if (callers.length !== 4)
	errors.push(`ci.yml must call Common and the three OS lanes, found ${callers.length} call(s)`);
let gatedSecrets = 0;
for (const call of callers) {
	const body = pipeline.job(call.id);
	// The release input is the only computed one: a false value on a release
	// run skips the lane's release build while the lane still succeeds.
	const inputs = mappingOf(body, 'with', call.id) ?? new Map();
	errors.push(...callerInputProblems(call.id, inputs));
	const inlineSecrets = /^ {4}secrets:[ \t]*([^\s#].*)$/m.exec(body);
	if (inlineSecrets) {
		errors.push(
			`caller ${call.id} must list each secret it passes, never secrets: ${inlineSecrets[1].trim()}`
		);
	}
	for (const [key, value] of mappingOf(body, 'secrets', call.id) ?? new Map()) {
		if (PUBLIC_SECRETS.has(key)) {
			if (value !== `\${{ secrets.${key} }}`)
				errors.push(`caller ${call.id} must pass ${key}: \${{ secrets.${key} }}`);
			continue;
		}
		gatedSecrets++;
		const gated = `\${{ needs.${ROOT}.outputs.release == 'true' && secrets.${key} || '' }}`;
		if (value !== gated) {
			errors.push(
				`caller ${call.id} passes the private ${key} outside a release run; it must be exactly ${gated}, got: ${value}`
			);
		}
	}
}

for (const [label, id, entries] of [
	['missing Common plan', 'core', [['release', RELEASE_INPUT]]],
	[
		'foreign Common producer',
		'core',
		[
			['release', RELEASE_INPUT],
			['common_plan', '${{ needs.validate.outputs.plan }}']
		]
	],
	[
		'foreign Common output',
		'core',
		[
			['release', RELEASE_INPUT],
			['common_plan', '${{ needs.prepare-common.outputs.matrix }}']
		]
	],
	[
		'Common plan routed into Windows',
		'windows',
		[
			['release', RELEASE_INPUT],
			['common_plan', '${{ needs.prepare-common.outputs.plan }}']
		]
	],
	[
		'Common plan routed into macOS',
		'macos',
		[
			['release', RELEASE_INPUT],
			['common_plan', '${{ needs.prepare-common.outputs.plan }}']
		]
	],
	[
		'Common plan routed into Linux',
		'linux',
		[
			['release', RELEASE_INPUT],
			['common_plan', '${{ needs.prepare-common.outputs.plan }}']
		]
	],
	[
		'qualification input uses inventory owner',
		'core',
		[
			['release', RELEASE_INPUT],
			['common_plan', '${{ needs.prepare-common.outputs.plan }}'],
			['version', '${{ needs.prepare-common.outputs.version }}']
		]
	],
	[
		'release predicate weakened',
		'core',
		[
			['release', 'true'],
			['common_plan', '${{ needs.prepare-common.outputs.plan }}']
		]
	]
])
	assert.ok(callerInputProblems(id, new Map(entries)).length > 0, label);

if (gatedSecrets < MIN_GATED_SECRETS) {
	errors.push(
		`found ${gatedSecrets} release-only secret(s) passed to the lanes (floor ${MIN_GATED_SECRETS}); the secrets parse drifted`
	);
}
if (/^\s*secrets:\s*inherit\b/m.test(pipeline.text())) {
	errors.push(
		'no job may use secrets: inherit, which hands every secret, PAT_ERGOPTI included, to the called workflow'
	);
}

const COMMON_INPUTS = ['release', 'version', 'tag', 'prerelease', 'channel'];

/** Preserve the reusable Common caller, literal inventory, exact union and browser custody. */
/** Keep production output custody separate from the existing source-rendering E2Es. */
/** Pin the actual receipt pair consumer; a display-only final job cannot pass. */
function commonVerdictProblems(source) {
	const problems = [];
	try {
		const job = YAML.parse(source, { uniqueKeys: true }).jobs['common-verdict'];
		const site = 'inputs.site';
		assert.deepEqual(job, {
			name: 'Verdict (All mandatory results)',
			needs: [
				'common-integration',
				'common-e2e',
				'common-e2e-studio',
				'common-build',
				'common-site-a11y',
				'common-testbuild',
				'common-site-geometry',
				'common-site-judge'
			],
			if: 'always()',
			'runs-on': 'ubuntu-latest',
			permissions: { contents: 'read', actions: 'read' },
			env: {
				COMMON_PLAN: '${{ inputs.common_plan }}',
				COMMON_SCOPE: '${{ inputs.common_scope }}',
				COMMON_PREDECESSOR_RESULT: '${{ needs.common-integration.result }}',
				SITE_PREDECESSOR_RESULT: '${{ needs.common-site-judge.result }}',
				GH_TOKEN: '${{ github.token }}',
				ERGOPTI_DEV_RELEASE_RELEASE: '${{ inputs.release }}',
				ERGOPTI_DEV_RELEASE_PRERELEASE: '${{ inputs.prerelease }}',
				ERGOPTI_DEV_RELEASE_CHANNEL: '${{ inputs.channel }}',
				ERGOPTI_DEV_RELEASE_TAG: '${{ inputs.tag }}',
				ERGOPTI_DEV_RELEASE_VERSION: '${{ inputs.version }}'
			},
			steps: [
				{ uses: 'actions/checkout@v4' },
				{
					uses: 'actions/setup-node@v4',
					with: { 'node-version-file': '.node-version', cache: 'npm' }
				},
				{
					name: 'Download exact source-bound qualification',
					uses: 'actions/download-artifact@v4',
					with: { name: 'assets-qualification-core-js', path: 'qualification' }
				},
				{
					name: 'Download completed feature timings',
					uses: 'actions/download-artifact@v4',
					with: { pattern: 'core-js-timings-*', path: 'feature-timings' }
				},
				{ run: 'npm ci' },
				{
					name: 'Require every declared check exactly once',
					run: scoped.contract.receipt_consumers[0].body + '\n'
				},
				{
					name: 'Download the original validated plan',
					uses: 'actions/download-artifact@v4',
					with: {
						name: 'ci-publication-plan-${{ github.sha }}-${{ github.run_id }}',
						path: 'publication-plan'
					}
				},
				{
					name: 'Require the site chain the plan decided',
					env: { NEEDS: '${{ toJSON(needs) }}', CI_SITE: '${{ inputs.site }}' },
					run: 'node tools/ci/common-site-verdict.cjs publication-plan/ci-publication-plan.json'
				},
				{
					name: 'Receive stable production browser proof',
					if: site,
					uses: 'actions/download-artifact@v4',
					with: { name: 'common-site-testbuild-main', path: 'site-proof/main' }
				},
				{
					name: 'Receive development production browser proof',
					if: site,
					uses: 'actions/download-artifact@v4',
					with: { name: 'common-site-testbuild-dev', path: 'site-proof/dev' }
				},
				{
					name: 'Require both exact Build and browser receipts',
					if: site,
					run: 'node tools/ci/site-verdict.cjs verify site-proof'
				}
			]
		});
	} catch (error) {
		problems.push('Shared Verdict must receive both tested receipt pairs: ' + error.message);
	}
	return problems;
}

// Both Common JS jobs run the generator registry (npm run gen through the
// no-drift and drift-guard gates), and the Windows layout installer stub is
// generated by makensis: a job whose apt step drops nsis fails every lot that
// regenerates, as Integration (Generators and parity) did once.
const GENERATOR_JOBS = ['shared-validation', 'common-integration'];

function commonGeneratorToolProblems(source) {
	const problems = [];
	const jobs = YAML.parse(source, { uniqueKeys: true }).jobs;
	for (const id of GENERATOR_JOBS) {
		const installs = (jobs[id]?.steps || []).filter(
			(step) => typeof step.run === 'string' && step.run.includes('tools/ci/ubuntu_apt.py')
		);
		if (installs.length !== 1)
			problems.push(`Common ${id} must install its native tools through one ubuntu_apt.py step`);
		else if (!/\bnsis\b/.test(installs[0].run.split('ubuntu_apt.py')[1]))
			problems.push(`Common ${id} must install nsis: its JS lots regenerate the makensis stub`);
	}
	return problems;
}

function commonSiteProblems(source) {
	const errors = [];
	try {
		const doc = require('yaml').parse(source);
		const same = (a, b, label) => {
			if (JSON.stringify(a) !== JSON.stringify(b)) errors.push(label);
		};
		const command = (job, name, run) => {
			const rows = job.steps.filter((s) => s.name === name);
			if (
				rows.length !== 1 ||
				rows[0].run !== run ||
				rows[0].if !== undefined ||
				rows[0]['continue-on-error'] !== undefined
			)
				errors.push(name);
		};
		const build = doc.jobs['common-build'],
			scan = doc.jobs['common-site-a11y'],
			test = doc.jobs['common-testbuild'],
			judge = doc.jobs['common-site-judge'];
		same(
			build.needs,
			['common-e2e', 'common-e2e-studio', 'common-integration'],
			'Build after both shared UI E2E jobs and the Integration lots'
		);
		for (const [job, previous, name, timeout] of [
			[build, 'common-e2e', 'Build', 60],
			[scan, 'common-build', 'Install and launch', 55],
			// The browser tests run beside the accessibility shards.
			[test, 'common-build', 'Install and launch', 55]
		]) {
			if (job !== build) same(job.needs, [previous], 'adjacent production stage');
			same(job.name, name, 'actual API stage name');
			same(
				job['runs-on'],
				commonRunner(
					job === build ? 'common-build' : job === scan ? 'common-site-a11y' : 'common-testbuild'
				),
				'production runner'
			);
			same(job['timeout-minutes'], timeout, 'bounded production stage');
			same(
				job.strategy,
				{
					'fail-fast': false,
					matrix:
						'${{ fromJSON(needs.' +
						previous +
						'.outputs.' +
						(job === scan ? 'site_a11y_matrix' : 'site_matrix') +
						') }}'
				},
				'two exact independent production targets'
			);
			same(
				job.env,
				{
					SITE_LOT: '${{ matrix.lot }}',
					SITE_METADATA: '${{ needs.' + previous + '.outputs.site_metadata }}',
					ERGOPTI_SITE_TARGET:
						'${{ fromJSON(needs.' + previous + '.outputs.site_metadata)[matrix.lot].target }}',
					BASE_PATH:
						'${{ fromJSON(needs.' + previous + '.outputs.site_metadata)[matrix.lot].base_path }}',
					ERGOPTI_SITE_SOURCE_SHA: '${{ github.sha }}',
					...(job === scan ? { SITE_A11Y_SHARD: '${{ matrix.shard }}' } : {})
				},
				'actual source and separate target'
			);
			for (const key of ['if', 'continue-on-error', 'permissions'])
				if (job[key] !== undefined) errors.push('production job ' + key);
			same(
				job.outputs,
				job === build
					? {
							site_matrix: '${{ steps.site-plan.outputs.matrix }}',
							site_metadata: '${{ steps.site-plan.outputs.metadata }}',
							site_a11y_matrix: '${{ steps.site-plan.outputs.a11y_matrix }}'
						}
					: undefined,
				'whole map forwarding only from Build'
			);
			same(
				job.steps[3],
				{
					name: 'Admit the complete production site map',
					id: 'site-plan',
					run: 'node tools/ci/site-matrix.cjs admit'
				},
				'admit the whole source map before production'
			);
			for (const step of job.steps)
				for (const key of ['if', 'continue-on-error'])
					if (step[key] !== undefined) errors.push('production step ' + key);
			same(
				job.steps.slice(0, 3),
				[
					// Only the job that builds needs the history the pages are dated from.
					job === build
						? { uses: 'actions/checkout@v4', with: { 'fetch-depth': 0 } }
						: { uses: 'actions/checkout@v4' },
					{
						uses: 'actions/setup-node@v4',
						with: { 'node-version-file': '.node-version', cache: 'npm' }
					},
					{ run: 'npm ci' }
				],
				'actual production dependencies'
			);
		}
		same(build.steps.length, 6, 'closed production build steps');
		command(
			build,
			'Build and seal production site — ${{ matrix.lot }}',
			'set -euo pipefail\nbundle="$RUNNER_TEMP/common-site-$ERGOPTI_SITE_TARGET"\nmkdir "$bundle"\nnpm run build\ncmp -- apps/site/src/web/static/CNAME build/CNAME\nmv build "$bundle/site"\nnode tools/ci/site-artifact.cjs seal "$bundle/site" "$bundle/build.json"\n'
		);
		same(
			build.steps[5],
			{
				name: 'Retain exact production site',
				uses: 'actions/upload-artifact@v4',
				with: {
					name: 'common-site-build-${{ env.ERGOPTI_SITE_TARGET }}',
					path: '${{ runner.temp }}/common-site-${{ env.ERGOPTI_SITE_TARGET }}/',
					'include-hidden-files': true,
					'if-no-files-found': 'error',
					overwrite: true
				}
			},
			'retain complete sealed output'
		);
		same(scan.steps.length, 8, 'closed accessibility shard steps');
		same(
			scan.steps[4],
			{
				name: 'Install the accessibility scan browser',
				'timeout-minutes': 30,
				run: 'node tools/ci/install-playwright.cjs chromium'
			},
			'the scan browser engine'
		);
		same(
			scan.steps[5],
			{
				name: 'Receive exact production site to scan',
				uses: 'actions/download-artifact@v4',
				with: {
					name: 'common-site-build-${{ env.ERGOPTI_SITE_TARGET }}',
					path: '${{ runner.temp }}/received-site'
				}
			},
			'scan the actual target build'
		);
		command(
			scan,
			'Scan received production site accessibility — ${{ matrix.lot }}, ${{ matrix.shard }}',
			'set -euo pipefail\nmkdir "$RUNNER_TEMP/site-a11y"\nnode tools/test/browser/site-accessibility.playwright.cjs "$RUNNER_TEMP/received-site/site" "$BASE_PATH" --shard="$SITE_A11Y_SHARD" --raw="$RUNNER_TEMP/site-a11y/$SITE_A11Y_SHARD.json"\n'
		);
		same(
			scan.steps[7],
			{
				name: 'Retain accessibility shard results',
				uses: 'actions/upload-artifact@v4',
				with: {
					name: 'common-site-a11y-${{ env.ERGOPTI_SITE_TARGET }}-${{ matrix.shard }}',
					path: '${{ runner.temp }}/site-a11y/',
					'if-no-files-found': 'error',
					overwrite: true
				}
			},
			'retain each shard result'
		);
		same(test.steps.length, 8, 'closed production receiving steps');
		same(
			test.steps[4],
			{
				name: 'Install production site browsers',
				'timeout-minutes': 30,
				run: 'node tools/ci/install-playwright.cjs chromium webkit'
			},
			'both production browser engines'
		);
		same(
			test.steps[5],
			{
				name: 'Receive exact production site',
				uses: 'actions/download-artifact@v4',
				with: {
					name: 'common-site-build-${{ env.ERGOPTI_SITE_TARGET }}',
					path: '${{ runner.temp }}/received-site'
				}
			},
			'receive the actual target build'
		);
		command(
			test,
			'Test received production site — ${{ matrix.lot }}',
			`set -euo pipefail\nnode ${require('../lib/repo-paths.cjs').rel('tools.test')}/browser/site-artifact-smoke.playwright.cjs "$RUNNER_TEMP/received-site/site" "$RUNNER_TEMP/received-site/build.json" "$RUNNER_TEMP/site-testbuild.json"\nnode ${require('../lib/repo-paths.cjs').rel('tools.test')}/browser/site-overflow.playwright.cjs "$RUNNER_TEMP/received-site/site" "$BASE_PATH"\nnode ${require('../lib/repo-paths.cjs').rel('tools.test')}/browser/site-structure.playwright.cjs "$RUNNER_TEMP/received-site/site" "$BASE_PATH"\nnode ${require('../lib/repo-paths.cjs').rel('tools.test')}/browser/keyboard-operability.playwright.cjs "$RUNNER_TEMP/received-site/site" "$BASE_PATH"\nnode ${require('../lib/repo-paths.cjs').rel('tools.test')}/browser/keyboards-use-keyviz.playwright.cjs "$RUNNER_TEMP/received-site/site" "$BASE_PATH"\nmkdir "$RUNNER_TEMP/site-proof"\ncp "$RUNNER_TEMP/received-site/build.json" "$RUNNER_TEMP/site-proof/build.json"\ncp "$RUNNER_TEMP/site-testbuild.json" "$RUNNER_TEMP/site-proof/site-testbuild.json"\n`
		);
		same(
			test.steps[7],
			{
				name: 'Retain production browser proof',
				uses: 'actions/upload-artifact@v4',
				with: {
					name: 'common-site-testbuild-${{ env.ERGOPTI_SITE_TARGET }}',
					path: '${{ runner.temp }}/site-proof/',
					'if-no-files-found': 'error',
					overwrite: true
				}
			},
			'retain actual production proof'
		);
		// One judge of every shard of both targets, after the shards and the
		// browser tests; the deployment admission requires its success.
		same(
			judge,
			{
				name: 'Install and launch (Site accessibility judge)',
				needs: ['common-site-a11y', 'common-testbuild', 'common-site-geometry'],
				'runs-on': 'ubuntu-latest',
				'timeout-minutes': 15,
				steps: [
					{ uses: 'actions/checkout@v4' },
					{
						uses: 'actions/setup-node@v4',
						with: { 'node-version-file': '.node-version', cache: 'npm' }
					},
					{ run: 'npm ci' },
					...['main', 'dev'].map((target) => ({
						name:
							'Receive every ' +
							(target === 'main' ? 'stable' : 'development') +
							' site accessibility shard',
						uses: 'actions/download-artifact@v4',
						with: {
							pattern: 'common-site-a11y-' + target + '-*',
							path: '${{ runner.temp }}/site-a11y/' + target,
							'merge-multiple': true
						}
					})),
					{
						name: 'Judge every accessibility shard of both sites',
						run:
							'set -euo pipefail\n' +
							'node tools/test/browser/site-accessibility.playwright.cjs judge "$RUNNER_TEMP/site-a11y/main" \'\'\n' +
							'node tools/test/browser/site-accessibility.playwright.cjs judge "$RUNNER_TEMP/site-a11y/dev" /dev\n'
					}
				]
			},
			'one exact judge of every accessibility shard'
		);
	} catch (error) {
		errors.push(error.message);
	}
	return errors;
}

/** Publication gets write permission only after receiving the exact tested artifact. */
const SITE_PRODUCER_CONDITION =
	"${{ github.event_name == 'workflow_dispatch' || (github.event.workflow_run.event == 'push' && github.event.workflow_run.conclusion == 'success') }}";

const SITE_NOT_SUPERSEDED_STEP = "steps.admit.outputs.superseded == 'false'";
const SITE_NOT_SUPERSEDED_JOB = "needs.preflight.outputs.superseded == 'false'";

const SITE_RUN_NAME =
	"Deploy site (${{ github.event_name == 'workflow_dispatch' && format('run {0}', inputs.run_id) || github.event.workflow_run.head_branch }})";

function siteDeploymentProblems(source) {
	const errors = [];
	try {
		const doc = require('yaml').parse(source);
		const same = (a, b, label) => {
			if (JSON.stringify(a) !== JSON.stringify(b)) errors.push(label);
		};
		same(
			doc.on,
			{
				workflow_run: { workflows: ['CI'], types: ['completed'], branches: ['main'] },
				workflow_dispatch: {
					inputs: {
						run_id: {
							description: 'Exact successful canonical CI run containing the tested site',
							required: true,
							type: 'string'
						}
					}
				}
			},
			'every completed run of main, and the exact run a dispatch names'
		);
		same(doc['run-name'], SITE_RUN_NAME, 'the run names its producer');
		same(doc.permissions, { contents: 'read', actions: 'read' }, 'read-only before preflight');
		same(Object.keys(doc.jobs), ['preflight', 'deploy'], 'closed publication chain');
		const pre = doc.jobs.preflight,
			deploy = doc.jobs.deploy;
		same(pre.needs, undefined, 'preflight entry');
		same(pre.permissions, undefined, 'preflight cannot gain write permission');
		same(deploy.needs, ['preflight'], 'write job awaits completed byte verification');
		same(
			deploy.permissions,
			{ contents: 'write', actions: 'read' },
			'write permission only after preflight'
		);
		same(
			deploy.concurrency,
			{ group: 'deploy-site-gh-pages', 'cancel-in-progress': false },
			'serialize shared publication branch'
		);
		same(
			deploy.env,
			{
				SITE_TARGET: '${{ needs.preflight.outputs.target }}',
				SITE_SOURCE_SHA: '${{ needs.preflight.outputs.source_sha }}'
			},
			'publish admitted source and target'
		);
		same(
			pre.outputs,
			Object.fromEntries(
				[
					'superseded',
					'source_sha',
					'target',
					'run_id',
					'build_artifact_id',
					'testbuild_artifact_id'
				].map((key) => [key, '${{ steps.admit.outputs.' + key + ' }}'])
			),
			'forward actual admission'
		);
		// A failed, cancelled or dispatched CI run has no site to publish: the
		// receiver used to start for it and fail red on every dev push. The
		// condition mirrors the admission's own event check, which still refuses.
		same(pre.if, SITE_PRODUCER_CONDITION, 'only a successful push reaches the receiver');
		for (const job of [pre, deploy]) {
			same(job['runs-on'], 'ubuntu-latest', 'publication runner');
			same(job['timeout-minutes'], 20, 'bounded publication');
			// A superseded source is skipped whole: the receiver steps after admission and
			// the write job wait for the admission's own explicit 'false', never for a
			// missing output, so an admission that emitted nothing publishes nothing.
			if (job !== pre)
				same(job.if, SITE_NOT_SUPERSEDED_JOB, 'publication job runs only for a current source');
			for (const key of ['continue-on-error', 'strategy', 'uses'])
				if (job[key] !== undefined) errors.push('publication job ' + key);
			job.steps.forEach((step, index) => {
				if (step['continue-on-error'] !== undefined)
					errors.push('publication step continue-on-error');
				const gated = job === pre && index >= 4;
				if (gated)
					same(step.if, SITE_NOT_SUPERSEDED_STEP, 'receiver step skips a superseded source');
				else if (step.if !== undefined) errors.push('publication step if');
			});
			same(
				job.steps[0],
				{
					name: 'Checkout trusted receiver',
					uses: 'actions/checkout@v4',
					with: { 'persist-credentials': false }
				},
				'trusted receiver without stored token'
			);
			same(
				job.steps[1],
				{ uses: 'actions/setup-node@v4', with: { 'node-version-file': '.node-version' } },
				'canonical receiver runtime'
			);
		}
		same(pre.steps.length, 9, 'closed preflight steps');
		same(deploy.steps.length, 8, 'closed publication steps');
		// The producer's persisted plan says whether it tested its own site or
		// reuses the site of the green run it names. download-artifact would match
		// its name against the newest hundred artifacts only.
		same(
			pre.steps[2],
			{
				name: "Receive the producer's persisted plan",
				env: {
					GH_TOKEN: '${{ github.token }}',
					PRODUCER_RUN_ID:
						"${{ github.event_name == 'workflow_dispatch' && inputs.run_id || github.event.workflow_run.id }}"
				},
				run: [
					'set -euo pipefail',
					'[[ "$PRODUCER_RUN_ID" =~ ^[1-9][0-9]*$ ]]',
					'sha="$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$PRODUCER_RUN_ID" --jq .head_sha)"',
					'[[ "$sha" =~ ^[0-9a-f]{40}$ ]]',
					'gh run download "$PRODUCER_RUN_ID" --repo "$GITHUB_REPOSITORY" --name "ci-publication-plan-$sha-$PRODUCER_RUN_ID" --dir "$RUNNER_TEMP/producer-plan"',
					''
				].join('\n')
			},
			'producer plan receiving'
		);
		same(
			pre.steps[3],
			{
				name: 'Admit exact completed producer',
				id: 'admit',
				env: { GH_TOKEN: '${{ github.token }}' },
				run: 'node tools/ci/site-deploy-admission.cjs admit "$GITHUB_EVENT_PATH" "$RUNNER_TEMP/producer-plan/ci-publication-plan.json" "$RUNNER_TEMP/site-admission.json"'
			},
			'actual metadata admission'
		);
		const downloaded = (prefix, key, directory, name, gate) => ({
			name,
			...(gate ? { if: gate } : {}),
			uses: 'actions/download-artifact@v4',
			with: {
				'artifact-ids': '${{ ' + prefix + '.' + key + ' }}',
				'merge-multiple': true,
				'run-id': '${{ ' + prefix + '.run_id }}',
				'github-token': '${{ github.token }}',
				path: '${{ runner.temp }}/' + directory
			}
		});
		same(
			pre.steps[4],
			{
				name: 'Checkout exact producer source',
				if: SITE_NOT_SUPERSEDED_STEP,
				uses: 'actions/checkout@v4',
				with: {
					ref: '${{ steps.admit.outputs.source_sha }}',
					path: 'producer-source',
					'persist-credentials': false
				}
			},
			'exact read-only source checkout'
		);
		same(
			pre.steps[5],
			downloaded(
				'steps.admit.outputs',
				'build_artifact_id',
				'received-site',
				'Receive selected build artifact',
				SITE_NOT_SUPERSEDED_STEP
			),
			'preflight exact build ID'
		);
		same(
			pre.steps[6],
			downloaded(
				'steps.admit.outputs',
				'testbuild_artifact_id',
				'received-testbuild',
				'Receive selected browser proof',
				SITE_NOT_SUPERSEDED_STEP
			),
			'preflight exact proof ID'
		);
		const verify = (admission) =>
			'node tools/ci/site-deploy-admission.cjs verify "$RUNNER_TEMP/' +
			admission +
			'/site-admission.json" "$RUNNER_TEMP/received-site/site" "$RUNNER_TEMP/received-site/build.json" "$RUNNER_TEMP/received-testbuild/site-testbuild.json" "$GITHUB_WORKSPACE/producer-source"';
		same(
			pre.steps[7],
			{
				name: 'Verify tested bytes and source',
				if: SITE_NOT_SUPERSEDED_STEP,
				env: { GH_TOKEN: '${{ github.token }}' },
				run: verify('').replace('$RUNNER_TEMP//', '$RUNNER_TEMP/')
			},
			'preflight actual byte and proof receiving'
		);
		same(
			pre.steps[8],
			{
				name: 'Retain admitted producer identity',
				if: SITE_NOT_SUPERSEDED_STEP,
				uses: 'actions/upload-artifact@v4',
				with: {
					name: 'site-deployment-admission',
					path: '${{ runner.temp }}/site-admission.json',
					'if-no-files-found': 'error',
					overwrite: true
				}
			},
			'retain validated admission'
		);
		same(
			deploy.steps[2],
			{
				name: 'Checkout exact publication source',
				uses: 'actions/checkout@v4',
				with: { ref: '${{ needs.preflight.outputs.source_sha }}', path: 'producer-source' }
			},
			'exact publication source'
		);
		same(
			deploy.steps[3],
			{
				name: 'Receive admitted producer identity',
				uses: 'actions/download-artifact@v4',
				with: { name: 'site-deployment-admission', path: '${{ runner.temp }}/admission' }
			},
			'receive admitted identity'
		);
		same(
			deploy.steps[4],
			downloaded(
				'needs.preflight.outputs',
				'build_artifact_id',
				'received-site',
				'Receive selected build artifact'
			),
			'publication exact build ID'
		);
		same(
			deploy.steps[5],
			downloaded(
				'needs.preflight.outputs',
				'testbuild_artifact_id',
				'received-testbuild',
				'Receive selected browser proof'
			),
			'publication exact proof ID'
		);
		same(
			deploy.steps[6],
			{
				name: 'Verify tested bytes and source again',
				env: { GH_TOKEN: '${{ github.token }}' },
				run: verify('admission')
			},
			'repeat actual receiving before mutation'
		);
		const publish = deploy.steps[7];
		same(publish.name, 'Deploy to GitHub Pages', 'terminal publication owner');
		same(publish['working-directory'], 'producer-source', 'isolated admitted source checkout');
		same(
			publish.env,
			{ GH_TOKEN: '${{ github.token }}' },
			'read API token for final source freshness'
		);
		for (const line of [
			'set -euo pipefail',
			'test "$(git rev-parse HEAD)" = "$SITE_SOURCE_SHA"',
			'case "$SITE_TARGET" in',
			'main) DEPLOY_DIR=.; LABEL=ergopti.fr/ ;;',
			'dev) DEPLOY_DIR=dev; LABEL=ergopti.fr/dev/ ;;',
			'*) exit 1 ;;',
			'SITE="$RUNNER_TEMP/received-site/site"',
			'cmp -- apps/site/src/web/static/CNAME "$SITE/CNAME"',
			'if [[ "$SITE_TARGET" == main ]]; then',
			'test ! -e "$SITE/dev"',
			'node "$GITHUB_WORKSPACE/tools/ci/site-deploy-admission.cjs" current "$RUNNER_TEMP/admission/site-admission.json"',
			'GHP="$RUNNER_TEMP/gh-pages"',
			'test ! -e "$GHP"',
			'git worktree add -b gh-pages "$GHP" FETCH_HEAD',
			'git worktree add --orphan -b gh-pages "$GHP"',
			"! -name '.git'",
			"! -name 'dev'",
			'cp -r "$SITE"/. "$GHP"/',
			'rm -rf "${GHP:?}/$DEPLOY_DIR"',
			'cp -r "$SITE"/. "$GHP/$DEPLOY_DIR/"',
			'cmp -- apps/site/src/web/static/CNAME "$GHP/$DEPLOY_DIR/CNAME"',
			'touch "$GHP/.nojekyll"',
			'git -C "$GHP" add -A',
			'if git -C "$GHP" diff --cached --quiet; then',
			'exit 0',
			'git -C "$GHP" commit -m "deploy: ${LABEL} from ${SITE_SOURCE_SHA} (${SITE_TARGET})"',
			'git -C "$GHP" push origin gh-pages'
		]) {
			if (!publish.run.split('\n').some((row) => row.trim().replace(/\s+\\$/, '') === line))
				errors.push('publication must retain ' + line);
		}
		if (
			/npm|build\/|github\.sha|github\.ref_name|GITHUB_REF_NAME|continue-on-error|\|\| true/.test(
				publish.run
			)
		)
			errors.push('no source rebuild or default event identity fallback');
		if (
			publish.run.indexOf('cmp -- apps/site/src/web/static/CNAME "$SITE/CNAME"') >
			publish.run.indexOf('git config')
		)
			errors.push('domain before mutation');
		if (publish.run.indexOf('test ! -e "$SITE/dev"') > publish.run.indexOf('git config'))
			errors.push('received main cannot overwrite dev');
		if (
			!publish.run.includes(
				'node "$GITHUB_WORKSPACE/tools/ci/site-deploy-admission.cjs" current "$RUNNER_TEMP/admission/site-admission.json"\ngit -C "$GHP" push origin gh-pages'
			)
		)
			errors.push('current target tip immediately before push');
	} catch (error) {
		errors.push(error.message);
	}
	return errors;
}

const SITE_BUILD_REFUSALS = [
	['missing production build', '  common-build:\n', '  foreign-build:\n'],
	['missing production testbuild', '  common-testbuild:\n', '  foreign-testbuild:\n'],
	[
		'crossed Build dependency',
		'    needs: [common-e2e, common-e2e-studio, common-integration]\n',
		'    needs: [common-verdict]\n'
	],
	[
		'Build beside the layout editor walk',
		'    needs: [common-e2e, common-e2e-studio, common-integration]\n',
		'    needs: [common-e2e, common-integration]\n'
	],
	[
		'Build beside the Integration lots',
		'    needs: [common-e2e, common-e2e-studio, common-integration]\n',
		'    needs: [common-e2e, common-e2e-studio]\n'
	],
	[
		'crossed accessibility dependency',
		"  common-site-a11y:\n    name: 'Install and launch'\n    needs: [common-build]\n",
		"  common-site-a11y:\n    name: 'Install and launch'\n    needs: [common-e2e]\n"
	],
	[
		'Testbuild after the accessibility shards again',
		"  common-testbuild:\n    name: 'Install and launch'\n    needs: [common-build]\n",
		"  common-testbuild:\n    name: 'Install and launch'\n    needs: [common-site-a11y]\n"
	],
	['missing accessibility judge', '  common-site-judge:\n', '  foreign-judge:\n'],
	[
		'judge before the browser tests',
		'    needs: [common-site-a11y, common-testbuild, common-site-geometry]\n',
		'    needs: [common-site-a11y]\n'
	],
	[
		'skipped accessibility judge',
		'      - name: Judge every accessibility shard of both sites\n',
		'      - name: Judge every accessibility shard of both sites\n        if: false\n'
	],
	[
		'unjudged accessibility shards',
		'site-accessibility.playwright.cjs judge "$RUNNER_TEMP/site-a11y/main" \'\'\n',
		'site-accessibility.playwright.cjs "$RUNNER_TEMP/site-a11y/main" \'\' --only=/\n'
	],
	[
		'development shards judged as the stable site',
		'site-accessibility.playwright.cjs judge "$RUNNER_TEMP/site-a11y/dev" /dev\n',
		'site-accessibility.playwright.cjs judge "$RUNNER_TEMP/site-a11y/dev" \'\'\n'
	],
	[
		'foreign accessibility shards',
		'          pattern: common-site-a11y-main-*\n',
		'          pattern: common-site-a11y-*\n'
	],
	[
		'unretained accessibility shard',
		'          path: ${{ runner.temp }}/site-a11y/\n',
		'          path: missing.json\n'
	],
	[
		'one accessibility shard per lot',
		'      SITE_A11Y_SHARD: ${{ matrix.shard }}\n',
		'      SITE_A11Y_SHARD: pages-en\n'
	],
	[
		'wrong scanned target',
		'          name: common-site-build-${{ env.ERGOPTI_SITE_TARGET }}\n          path: ${{ runner.temp }}/received-site\n\n      - name: Scan',
		'          name: common-site-build-main\n          path: ${{ runner.temp }}/received-site\n\n      - name: Scan'
	],
	[
		'forgiven production build',
		'  common-build:\n',
		'  common-build:\n    continue-on-error: true\n'
	],
	[
		'skipped production browser',
		'      - name: Test received production site — ${{ matrix.lot }}\n',
		'      - name: Test received production site — ${{ matrix.lot }}\n        if: false\n'
	],
	['unverified domain', '          cmp -- apps/site/src/web/static/CNAME build/CNAME\n', ''],
	[
		'unsealed output',
		'          node tools/ci/site-artifact.cjs seal "$bundle/site" "$bundle/build.json"\n',
		''
	],
	[
		'hidden output omitted',
		'          include-hidden-files: true\n',
		'          include-hidden-files: false\n'
	],
	[
		'Testbuild rebuild fallback',
		'      - name: Test received production site — ${{ matrix.lot }}\n',
		'      - run: npm run build\n\n      - name: Test received production site — ${{ matrix.lot }}\n'
	],
	[
		'wrong downloaded target',
		'          name: common-site-build-${{ env.ERGOPTI_SITE_TARGET }}\n          path: ${{ runner.temp }}/received-site\n\n      - name: Test received',
		'          name: common-site-build-main\n          path: ${{ runner.temp }}/received-site\n\n      - name: Test received'
	],
	[
		'missing browser proof',
		'          path: ${{ runner.temp }}/site-proof/\n',
		'          path: missing.json\n'
	],
	[
		'false stable base',
		'      BASE_PATH: ${{ fromJSON(needs.common-e2e.outputs.site_metadata)[matrix.lot].base_path }}\n',
		"      BASE_PATH: '/dev'\n"
	]
];
const SITE_DEPLOY_REFUSALS = [
	[
		'steps.admit.outputs build_artifact_id must flatten the one exact admitted ID',
		'          artifact-ids: ${{ steps.admit.outputs.build_artifact_id }}\n          merge-multiple: true\n',
		'          artifact-ids: ${{ steps.admit.outputs.build_artifact_id }}\n'
	],
	[
		'steps.admit.outputs testbuild_artifact_id must flatten the one exact admitted ID',
		'          artifact-ids: ${{ steps.admit.outputs.testbuild_artifact_id }}\n          merge-multiple: true\n',
		'          artifact-ids: ${{ steps.admit.outputs.testbuild_artifact_id }}\n'
	],
	[
		'needs.preflight.outputs build_artifact_id must flatten the one exact admitted ID',
		'          artifact-ids: ${{ needs.preflight.outputs.build_artifact_id }}\n          merge-multiple: true\n',
		'          artifact-ids: ${{ needs.preflight.outputs.build_artifact_id }}\n'
	],
	[
		'needs.preflight.outputs testbuild_artifact_id must flatten the one exact admitted ID',
		'          artifact-ids: ${{ needs.preflight.outputs.testbuild_artifact_id }}\n          merge-multiple: true\n',
		'          artifact-ids: ${{ needs.preflight.outputs.testbuild_artifact_id }}\n'
	],
	['main artifact overwrites dev', '              test ! -e "$SITE/dev"\n', ''],
	[
		'missing final source freshness',
		'          node "$GITHUB_WORKSPACE/tools/ci/site-deploy-admission.cjs" current "$RUNNER_TEMP/admission/site-admission.json"\n',
		''
	],
	[
		'premature write permission',
		'permissions:\n  contents: read\n',
		'permissions:\n  contents: write\n'
	],
	['missing preflight edge', '    needs: [preflight]\n', '    needs: []\n'],
	['forgiven preflight', '  preflight:\n', '  preflight:\n    continue-on-error: true\n'],
	[
		'run labelled with the default branch',
		'  Deploy site (${{ github.event_name',
		'  Deploy site (main ${{ github.event_name'
	],
	[
		'receiver switched off',
		" || (github.event.workflow_run.event == 'push' && github.event.workflow_run.conclusion == 'success') }}\n",
		' && false }}\n'
	],
	[
		'receiver admits a failed main producer',
		" && github.event.workflow_run.conclusion == 'success') }}\n",
		') }}\n'
	],
	[
		"dev's runs published by the tools of main",
		'    branches: [main]\n',
		'    branches: [main, dev]\n'
	],
	[
		'publication job skipped on its own',
		'    needs: [preflight]\n',
		'    needs: [preflight]\n    if: false\n'
	],
	['domain-only changes excluded', '    branches: [main]\n', '    branches: [dev]\n'],
	['missing exact manual identity', '      run_id:\n', '      latest:\n'],
	[
		'wrong source checkout',
		'          ref: ${{ steps.admit.outputs.source_sha }}\n',
		'          ref: main\n'
	],
	[
		'wrong selected build ID',
		'          artifact-ids: ${{ steps.admit.outputs.build_artifact_id }}\n',
		'          artifact-ids: 1\n'
	],
	[
		'wrong selected proof ID',
		'          artifact-ids: ${{ needs.preflight.outputs.testbuild_artifact_id }}\n',
		'          artifact-ids: 1\n'
	],
	[
		'missing preflight verification',
		'      - name: Verify tested bytes and source\n',
		'      - name: Missing byte verification\n'
	],
	[
		'missing publication verification',
		'      - name: Verify tested bytes and source again\n',
		'      - name: Missing repeated verification\n'
	],
	[
		'root copy from source',
		'              cp -r "$SITE"/. "$GHP"/\n',
		'              cp -r build/. "$GHP"/\n'
	],
	[
		'development overwrite root',
		'              cp -r "$SITE"/. "$GHP/$DEPLOY_DIR/"\n',
		'              cp -r "$SITE"/. "$GHP"/\n'
	],
	['main erases dev', "                     ! -name 'dev' \\\n", ''],
	['missing root nojekyll', '          touch "$GHP/.nojekyll"\n', ''],
	[
		'missing copied domain check',
		'          cmp -- apps/site/src/web/static/CNAME "$GHP/$DEPLOY_DIR/CNAME"\n',
		''
	],
	['wrong commit source', 'from ${SITE_SOURCE_SHA}', 'from ${GITHUB_SHA}']
];

function commonProblems(files) {
	const problems = commonPlanProblems(files);
	const entry = files.find((file) => file.rel === ENTRY);
	const common = files.find((file) => file.rel === COMMON_BOX);
	const callers = entry ? pipeline.jobsOfText(entry.text, ENTRY) : [];
	const call = callers.find((job) => job.id === 'core');
	const children = common ? pipeline.jobsOfText(common.text, COMMON_BOX) : [];
	const byId = new Map(children.map((job) => [job.id, job]));
	const child = byId.get('shared-validation');
	const prepare = callers.find((job) => job.id === 'prepare-common');
	const verdict = byId.get('common-verdict');
	const integration = byId.get('common-integration');
	const browser = byId.get('common-e2e');
	const studioBrowser = byId.get('common-e2e-studio');
	if (!call || pipeline.field(call.body, 'uses') !== './.github/workflows/ci-common.yml')
		problems.push('core must call the exact reusable Common workflow');
	if (
		!call ||
		JSON.stringify(pipeline.needsOf(call.body)) !== JSON.stringify([ROOT, 'prepare-common'])
	)
		problems.push('Common caller must await validation and the independent formatter');
	for (const key of ['if', 'continue-on-error', 'secrets', 'runs-on', 'strategy', 'env', 'steps'])
		if (call && pipeline.field(call.body, key) !== null)
			problems.push('Common caller must set no ' + key);
	const fieldBlock = (body, key) =>
		new RegExp('^ {4}' + key + ':\\n((?: {6}[^\\n]*(?:\\n|$)|\\n)*)', 'm')
			.exec(body)?.[0]
			.trimEnd();
	const callerInputs =
		'    with:\n      common_plan: ${{ needs.prepare-common.outputs.plan }}\n' +
		"      site: ${{ needs.validate.outputs.common_site == 'true' }}\n" +
		'      common_scope: ${{ needs.validate.outputs.common_scope }}\n' +
		COMMON_INPUTS.map(
			(key) =>
				`      ${key}: \${{ needs.validate.outputs.${key}${key === 'release' ? " == 'true'" : ''} }}`
		).join('\n');
	if (!call || fieldBlock(call.body, 'with') !== callerInputs)
		problems.push(
			'Common caller must forward exactly the canonical plan inputs and the change impact plan'
		);
	const dependencies = {
		'shared-validation': [],
		'common-verdict': [
			'common-integration',
			'common-e2e',
			'common-e2e-studio',
			'common-build',
			'common-site-a11y',
			'common-testbuild',
			'common-site-geometry',
			'common-site-judge'
		],
		'common-integration': ['shared-validation'],
		'common-e2e': ['shared-validation'],
		'common-e2e-studio': ['shared-validation'],
		'common-build': ['common-e2e', 'common-e2e-studio', 'common-integration'],
		'common-site-a11y': ['common-build'],
		'common-testbuild': ['common-build'],
		'common-site-geometry': ['common-build'],
		'common-site-judge': ['common-site-a11y', 'common-testbuild', 'common-site-geometry']
	};
	if (
		JSON.stringify(children.map((job) => job.id).sort()) !==
		JSON.stringify(Object.keys(dependencies).sort())
	)
		problems.push(
			'Common must retain its complete Unit, Integration, E2E, Build and Testbuild chain'
		);
	for (const [id, needs] of Object.entries(dependencies)) {
		const job = byId.get(id);
		if (!job || JSON.stringify(pipeline.needsOf(job.body)) !== JSON.stringify(needs))
			problems.push(id + ' must await its exact mandatory prerequisites');
		for (const key of ['if', 'continue-on-error', 'uses', 'secrets'])
			if (
				job &&
				pipeline.field(job.body, key) !==
					(key !== 'if'
						? null
						: id === 'common-verdict'
							? 'always()'
							: // The site chain runs when the persisted plan says so.
								['common-e2e', 'common-e2e-studio'].includes(id)
								? 'inputs.site'
								: null)
			)
				problems.push(id + ' must set no ' + key);
		if (!job || pipeline.field(job.body, 'runs-on') !== commonRunner(id))
			problems.push(id + ' must retain its Ubuntu runner');
	}
	const strategy = '    strategy:\n      fail-fast: false\n      matrix: ' + COMMON_MATRIX;
	if (!child || fieldBlock(child.body, 'strategy') !== strategy)
		problems.push('Common must consume the exact prepared inventory matrix without fail-fast');
	if (
		!integration ||
		fieldBlock(integration.body, 'strategy') !==
			'    strategy:\n      fail-fast: false\n      matrix: ${{ fromJSON(inputs.common_plan).integration_matrix }}'
	)
		problems.push('Common Integration must consume the exact prepared integration matrix');
	if (
		!prepare ||
		fieldBlock(prepare.body, 'outputs') !==
			'    outputs:\n      plan: ${{ steps.plan.outputs.plan }}'
	)
		problems.push('Common must expose the actual prepared matrix');
	const environment =
		'    env:\n' +
		['RELEASE', 'PRERELEASE', 'CHANNEL', 'TAG', 'VERSION']
			.map((key) => `      ERGOPTI_DEV_RELEASE_${key}: \${{ inputs.${key.toLowerCase()} }}`)
			.join('\n');
	for (const job of [child, integration, verdict])
		if (
			!job ||
			fieldBlock(job.body, 'env') !==
				(job !== verdict
					? environment.replace(
							'    env:\n',
							'    env:\n      COMMON_LOT: ${{ matrix.lot }}\n      COMMON_PLAN: ${{ inputs.common_plan }}\n      COMMON_SCOPE: ${{ inputs.common_scope }}\n'
						)
					: environment.replace(
							'    env:\n',
							'    env:\n      COMMON_PLAN: ${{ inputs.common_plan }}\n      COMMON_SCOPE: ${{ inputs.common_scope }}\n      COMMON_PREDECESSOR_RESULT: ${{ needs.common-integration.result }}\n      SITE_PREDECESSOR_RESULT: ${{ needs.common-site-judge.result }}\n      GH_TOKEN: ${{ github.token }}\n'
						))
		)
			problems.push('Common must retain exact qualification input bindings');
	if (common) {
		if (/^concurrency:/m.test(common.text))
			problems.push('Common must leave concurrency ownership with its root caller');
		const onStart = common.text.indexOf('\non:\n');
		const permissionStart = common.text.indexOf('\npermissions:\n');
		const trigger = common.text.slice(onStart + 1, permissionStart);
		const names = [...trigger.matchAll(/^ {6}([a-z_]+):$/gm)].map((match) => match[1]);
		if (
			onStart < 0 ||
			permissionStart <= onStart ||
			!trigger.startsWith('on:\n  workflow_call:\n    inputs:\n') ||
			JSON.stringify(names) !==
				JSON.stringify(['common_plan', 'site', 'common_scope', ...COMMON_INPUTS]) ||
			[...trigger.matchAll(/^ {2}([a-z_]+):$/gm)].some((match) => match[1] !== 'workflow_call')
		)
			problems.push('Common must accept only its exact workflow_call interface');
		for (const key of ['common_plan', 'site', 'common_scope', ...COMMON_INPUTS]) {
			const type = key === 'release' || key === 'site' ? 'boolean' : 'string';
			if (
				!new RegExp(
					'^ {6}' +
						key +
						':\\n(?: {8}description:[^\\n]*\\n)? {8}required: true\\n {8}type: ' +
						type +
						'(?=\\n|$)',
					'm'
				).test(trigger)
			)
				problems.push('Common input ' + key + ' must retain its required type');
		}
		if (!common.text.includes('permissions:\n  contents: read\n\njobs:\n'))
			problems.push('Common must retain read-only contents permission');
	}
	const exactStep = (job, name, command) => {
		const matches = job ? pipeline.steps(job.body).filter((step) => step.name === name) : [];
		if (
			matches.length !== 1 ||
			pipeline.runOf(matches[0].body)?.join('\n') !== command ||
			pipeline.stepField(matches[0].body, 'if') !== null ||
			pipeline.stepField(matches[0].body, 'continue-on-error') !== null
		)
			problems.push(name + ' must retain its mandatory exact command');
		return matches[0]?.body;
	};
	const plan = exactStep(
		prepare,
		'Plan every canonical feature and additional suite',
		'set -euo pipefail\nnode tools/ci/js-feature-matrix.cjs plan'
	);
	if (!plan || pipeline.stepField(plan, 'id') !== 'plan')
		problems.push('Common matrix output must come from its actual plan step');
	const selected = exactStep(
		child,
		'Admit the complete Common lot map',
		'node tools/ci/js-feature-matrix.cjs select unit'
	);
	if (!selected || pipeline.stepField(selected, 'id') !== 'common-lot')
		problems.push('Common must admit the whole source-owned lot map before dispatch.');
	const integrationSelected = exactStep(
		integration,
		'Admit the complete Common integration lot map',
		'node tools/ci/js-feature-matrix.cjs select integration'
	);
	if (!integrationSelected || pipeline.stepField(integrationSelected, 'id') !== 'common-lot')
		problems.push('Common Integration must admit the whole source-owned lot map before dispatch.');
	const integrationDispatch = exactStep(
		integration,
		'Run shared integration suite',
		INTEGRATION_DISPATCH
	);
	if (
		!integrationDispatch ||
		pipeline.stepField(integrationDispatch, 'env') !==
			'SUITE: ${{ steps.common-lot.outputs.suite }} FEATURE: ${{ steps.common-lot.outputs.feature }} LOT_CHECKS: ${{ steps.common-lot.outputs.checks }}'
	)
		problems.push('Common Integration must dispatch the exact feature from its declared matrix');
	const dispatch = exactStep(child, 'Run shared validation suite', COMMON_DISPATCH);
	if (
		!dispatch ||
		pipeline.stepField(dispatch, 'env') !==
			'SUITE: ${{ steps.common-lot.outputs.suite }} FEATURE: ${{ steps.common-lot.outputs.feature }} LOT_CHECKS: ${{ steps.common-lot.outputs.checks }}'
	)
		problems.push('Common must dispatch the exact suite and feature from its declared matrix');
	// The verdict admits the Unit lots: the E2E job that held it may be skipped.
	const consumer = scoped.contract.receipt_consumers[0];
	exactStep(verdict, consumer.step, consumer.body);
	for (const [name, artifact, directory] of [
		[
			'Download exact source-bound qualification',
			'name: assets-qualification-core-js',
			'qualification'
		],
		['Download completed feature timings', 'pattern: core-js-timings-*', 'feature-timings']
	]) {
		const matches = verdict
			? pipeline.steps(verdict.body).filter((step) => step.name === name)
			: [];
		if (
			matches.length !== 1 ||
			pipeline.stepField(matches[0].body, 'uses') !== 'actions/download-artifact@v4' ||
			pipeline.stepField(matches[0].body, 'with') !== `${artifact} path: ${directory}` ||
			pipeline.stepField(matches[0].body, 'if') !== null ||
			pipeline.stepField(matches[0].body, 'continue-on-error') !== null
		)
			problems.push(name + ' must acquire its exact source-bound evidence');
	}
	for (const [name, command] of [
		['Install shared UI browsers', 'node tools/ci/install-playwright.cjs chromium webkit'],
		['Test shared hotstring editor rendering', 'npm run test:browser:hotstring-editor'],
		['Test shared Versions installation rendering', 'npm run test:browser:changelog-install'],
		['Test shared layout optimizer page', 'npm run test:browser:layout-optimizer'],
		['Test the Studio keyboard walk', 'npm run test:browser:studio-keyboard'],
		['Test the Studio undo and redo history', 'npm run test:browser:studio-history'],
		['Test the Studio typing try', 'npm run test:browser:studio-try'],
		['Test the typing trainer', 'npm run test:browser:ergotype'],
		['Test the app windows accessibility', 'npm run test:browser:app-accessibility'],
		[
			'Test the app windows reading preferences',
			'npm run test:browser:app-reading -- --shots="$RUNNER_TEMP/app-reading-shots"'
		],
		['Test the app windows zoom and reflow', 'npm run test:browser:app-zoom'],
		['Test the app windows visual geometry', 'npm run test:browser:app-geometry']
	])
		exactStep(browser, name, command);
	// The layout editor walk runs in its own job of the E2E column, once.
	for (const [name, command] of [
		['Install the layout editor browser', 'node tools/ci/install-playwright.cjs chromium'],
		['Test shared layout editor page', 'npm run test:browser:layout-editor']
	])
		exactStep(studioBrowser, name, command);
	if (
		browser &&
		pipeline.steps(browser.body).some((step) => step.name === 'Test shared layout editor page')
	)
		problems.push('The layout editor walk must run once, in its own E2E job');
	if (verdict) {
		// The Unit lots are admitted before the site chain is judged.
		const steps = pipeline.steps(verdict.body);
		const admission = steps.findIndex((step) => step.name === consumer.step);
		const site = steps.findIndex((step) => step.name === 'Require the site chain the plan decided');
		if (admission < 0 || site < 0 || admission >= site)
			problems.push('Unit receipt admission must precede the site chain verdict');
	}
	if (common)
		problems.push(
			...commonSiteProblems(common.text),
			...commonVerdictProblems(common.text),
			...commonGeneratorToolProblems(common.text)
		);
	return problems;
}
errors.push(...commonProblems(pipeline.files()));

for (const [label, from, to] of [
	[
		'Unit drops nsis',
		'libxml2-utils clang lld llvm nsis p7zip-full\n',
		'libxml2-utils clang lld llvm p7zip-full\n'
	],
	[
		'Integration drops nsis',
		'libxml2-utils luajit sqlite3 nsis\n',
		'libxml2-utils luajit sqlite3\n'
	]
])
	mustCatch(label, COMMON_BOX, from, to, (files) =>
		commonGeneratorToolProblems(files.find((file) => file.rel === COMMON_BOX).text)
	);

for (const [label, from, to] of [
	['missing site Verdict', '  common-verdict:\n', '  missing-verdict:\n'],
	['Verdict wrong predecessor', '      - common-site-judge\n', ''],
	[
		'Verdict forged aggregate',
		'      SITE_PREDECESSOR_RESULT: ${{ needs.common-site-judge.result }}\n',
		'      SITE_PREDECESSOR_RESULT: success\n'
	],
	[
		'Verdict missing stable proof',
		'          name: common-site-testbuild-main\n',
		'          name: foreign\n'
	],
	[
		'Verdict missing development proof',
		'          name: common-site-testbuild-dev\n',
		'          name: foreign\n'
	],
	[
		'Verdict omits actual receipt receiving',
		'run: node tools/ci/site-verdict.cjs verify site-proof',
		'run: echo passed'
	],
	[
		'Verdict forgives receiving',
		'      - name: Require both exact Build and browser receipts\n',
		'      - name: Require both exact Build and browser receipts\n        continue-on-error: true\n'
	]
])
	mustCatch(label, COMMON_BOX, from, to, (files) =>
		commonVerdictProblems(files.find((file) => file.rel === COMMON_BOX).text)
	);

for (const [label, from, to] of SITE_BUILD_REFUSALS) {
	const source = pipeline.file(COMMON_BOX);
	assert.equal(source.split(from).length, 2, label + ' has one real source seam');
	assert.ok(commonSiteProblems(source.replace(from, () => to)).length > 0, label);
}

assert.deepEqual(
	planReferenceProblems(pipeline.files()),
	[],
	'actual prepared matrix keeps its exact Common consumer'
);
for (const [label, from, to] of [
	['foreign matrix producer', COMMON_MATRIX, '${{ fromJSON(needs.foreign.outputs.matrix) }}'],
	[
		'unknown prepared output',
		COMMON_MATRIX,
		'${{ fromJSON(needs.prepare-common.outputs.foreign) }}'
	],
	['unknown root output', COMMON_MATRIX, '${{ fromJSON(needs.validate.outputs.foreign) }}'],
	[
		'noncanonical matrix expression',
		COMMON_MATRIX,
		'${{ fromJSON(needs.prepare-common.outputs.matrix) || false }}'
	],
	[
		'arbitrary step script in the legitimate consumer',
		'      - name: Run shared validation suite\n',
		'      - name: Foreign prepared output reader\n        run: echo "${{ needs.prepare-common.outputs.matrix }}"\n\n      - name: Run shared validation suite\n'
	],
	[
		'arbitrary job field in the legitimate consumer',
		"    name: 'Unit tests'\n",
		"    name: 'Unit tests ${{ needs.prepare-common.outputs.matrix }}'\n"
	],
	[
		'foreign Common consumer',
		'  common-e2e:\n',
		'  common-e2e:\n    env:\n      FORGED_MATRIX: ${{ needs.prepare-common.outputs.matrix }}\n'
	],
	[
		'prepared output outside a job',
		'jobs:\n',
		'env:\n  FORGED_MATRIX: ${{ needs.prepare-common.outputs.matrix }}\njobs:\n'
	],
	[
		'duplicate Common consumer',
		'  shared-validation:\n',
		'  shared-validation:\n    runs-on: ubuntu-latest\n    env:\n      FORGED_MATRIX: ${{ needs.prepare-common.outputs.matrix }}\n  shared-validation:\n'
	]
]) {
	mustCatch(label, COMMON_BOX, from, to, planReferenceProblems);
}
mustCatch(
	'prepared matrix cannot become a release caller input',
	ENTRY,
	'      version: ${{ needs.validate.outputs.version }}\n      tag: ${{ needs.validate.outputs.tag }}\n      prerelease: ${{ needs.validate.outputs.prerelease }}\n      channel: ${{ needs.validate.outputs.channel }}\n\n',
	'      version: ${{ needs.validate.outputs.version }}\n      tag: ${{ needs.prepare-common.outputs.matrix }}\n      prerelease: ${{ needs.validate.outputs.prerelease }}\n      channel: ${{ needs.validate.outputs.channel }}\n\n',
	planReferenceProblems
);
for (const [what, file, from, to] of [
	['missing Common workflow call', ENTRY, '    uses: ./.github/workflows/ci-common.yml\n', ''],
	[
		'redirected Common workflow call',
		ENTRY,
		'./.github/workflows/ci-common.yml',
		'./.github/workflows/foreign.yml'
	],
	[
		'dropped Common plan input',
		ENTRY,
		pipeline.job('core'),
		pipeline.job('core').replace('      tag: ${{ needs.validate.outputs.tag }}\n', '')
	],
	['Common caller skips', ENTRY, "    name: 'Common'\n", "    name: 'Common'\n    if: false\n"],
	[
		'Common claims caller concurrency',
		COMMON_BOX,
		'\npermissions:\n',
		'\nconcurrency: caller-group\n\npermissions:\n'
	],
	['Common missing child', COMMON_BOX, '  shared-validation:\n', '  foreign:\n'],
	[
		'Common child skips',
		COMMON_BOX,
		'  shared-validation:\n',
		'  shared-validation:\n    if: false\n'
	],
	[
		'Common serializes fail-fast',
		COMMON_BOX,
		'      fail-fast: false\n      matrix: ' + COMMON_MATRIX,
		'      fail-fast: true\n      matrix: ' + COMMON_MATRIX
	],
	[
		'Common withdraws canonical matrix',
		COMMON_BOX,
		COMMON_MATRIX,
		`\${{ fromJSON('["js","properties"]') }}`
	],
	[
		'Common changes release binding',
		COMMON_BOX,
		pipeline.job('shared-validation'),
		pipeline
			.job('shared-validation')
			.replace(
				'      ERGOPTI_DEV_RELEASE_RELEASE: ${{ inputs.release }}\n',
				'      ERGOPTI_DEV_RELEASE_RELEASE: false\n'
			)
	],
	[
		'Common changes input type',
		COMMON_BOX,
		'resolved a release\n        required: true\n        type: boolean\n',
		'resolved a release\n        required: true\n        type: string\n'
	],
	[
		'Common drops shared command',
		COMMON_BOX,
		// The Integration dispatch has the same line; the next one tells them apart.
		'js) npm run test:js -- --feature "$FEATURE" ${LOT_CHECKS:+"--only=$LOT_CHECKS"} ;;\n              properties)',
		'js) echo skipped-shared-validation ;;\n              properties)'
	],
	[
		'Common omits prepare dependency',
		ENTRY,
		pipeline.job('core'),
		pipeline.job('core').replace('needs: [validate, prepare-common]', 'needs: [validate]')
	],
	[
		'Common omits a unit verdict prerequisite',
		COMMON_BOX,
		'    needs: [shared-validation]\n    runs-on: ubuntu-latest\n    timeout-minutes: 60\n',
		'    needs: [prepare-common]\n    runs-on: ubuntu-latest\n    timeout-minutes: 60\n'
	],
	[
		'Common browsers bypass exact unit union',
		COMMON_BOX,
		'      - name: Require every declared check exactly once\n',
		'      - name: Require every declared check exactly once\n        if: false\n'
	],
	[
		'Common substitutes matrix planner',
		ENTRY,
		'node tools/ci/js-feature-matrix.cjs plan',
		'node tools/ci/foreign-matrix.cjs'
	],
	[
		'Common drops planner identity',
		ENTRY,
		pipeline.job('prepare-common'),
		pipeline.job('prepare-common').replace('        id: plan\n', '        id: foreign\n')
	],
	[
		'Common changes feature input',
		COMMON_BOX,
		pipeline.job('shared-validation'),
		pipeline
			.job('shared-validation')
			.replace(
				'          FEATURE: ${{ steps.common-lot.outputs.feature }}\n',
				'          FEATURE: foreign\n'
			)
	],
	[
		'Common Integration changes feature input',
		COMMON_BOX,
		pipeline.job('common-integration'),
		pipeline
			.job('common-integration')
			.replace(
				'          FEATURE: ${{ steps.common-lot.outputs.feature }}\n',
				'          FEATURE: foreign\n'
			)
	],
	[
		'Common Integration runs the unit lots',
		COMMON_BOX,
		'      matrix: ${{ fromJSON(inputs.common_plan).integration_matrix }}\n',
		'      matrix: ${{ fromJSON(inputs.common_plan).matrix }}\n'
	],
	[
		'Common Integration admits a unit lot',
		COMMON_BOX,
		'        run: node tools/ci/js-feature-matrix.cjs select integration\n',
		'        run: node tools/ci/js-feature-matrix.cjs select unit\n'
	],
	[
		'Common E2E waits for no unit lot',
		COMMON_BOX,
		"    name: 'E2E tests (Shared UI rendering)'\n    needs: [shared-validation]\n",
		"    name: 'E2E tests (Shared UI rendering)'\n"
	],
	[
		'Common layout editor E2E waits for no unit lot',
		COMMON_BOX,
		"    name: 'E2E tests (Studio layout editor)'\n    needs: [shared-validation]\n",
		"    name: 'E2E tests (Studio layout editor)'\n"
	],
	[
		'Common Integration drops its suite',
		COMMON_BOX,
		'              js) npm run test:js -- --feature "$FEATURE" ${LOT_CHECKS:+"--only=$LOT_CHECKS"} ;;\n              left-out) echo',
		'              js) echo skipped-integration ;;\n              left-out) echo'
	],
	[
		'Common omits property dispatch',
		COMMON_BOX,
		'    properties) npm run test:properties ;;',
		'    properties) echo skipped ;;'
	],
	[
		'Common omits mutation dispatch',
		COMMON_BOX,
		'    mutation) npm run test:mutation ;;',
		'    mutation) echo skipped ;;'
	],
	[
		'Common omits mutation rehearsal dispatch',
		COMMON_BOX,
		'    mutation-rehearsal) npm run test:mutation-rehearsal ;;',
		'    mutation-rehearsal) echo skipped ;;'
	],
	[
		'Common omits qualified union consumer',
		COMMON_BOX,
		'node tools/ci/validate-js-feature-results.cjs feature-timings',
		'echo skipped-union'
	],
	[
		'Common substitutes qualification artifact',
		COMMON_BOX,
		'          name: assets-qualification-core-js\n          path: qualification',
		'          name: unrelated-qualification\n          path: qualification'
	],
	[
		'Common substitutes feature artifacts',
		COMMON_BOX,
		'          pattern: core-js-timings-*\n',
		'          pattern: unrelated-timings-*\n'
	],
	[
		'Common drops browser command',
		COMMON_BOX,
		'npm run test:browser:hotstring-editor',
		'echo skipped-hotstring-browser'
	]
])
	mustCatch(what, file, from, to, commonProblems);

/** Reject additional issuers, missing consumers and changed readonly union commands. */
function checkCommonReceiptConsumer() {
	const owners = scoped.contract.receipt_consumers.filter((owner) => owner.file === COMMON_BOX);
	assert.equal(owners.length, 1);
	const owner = owners[0];
	// The verdict admits the Unit lots: the site chain that held it may be skipped.
	assert.equal(owner.job, 'common-verdict');
	assert.equal(owner.scope, 'core-js-suite');
	assert.equal(owner.issuer_job, 'shared-validation');
	assert.equal(owner.issuer_step, 'Run shared validation suite');
	assert.equal(owner.issuer_command, 'npm run test:js');
	const source = pipeline.rawFiles().find((entry) => entry.rel === COMMON_BOX).text;
	const job = pipeline.jobsOfText(source, COMMON_BOX).find((entry) => entry.id === owner.job);
	const step = pipeline.step(job.body, owner.step);
	assert.equal(pipeline.runOf(step).join('\n'), owner.body);
	assert.ok(scoped.projectScopedSteps(source, COMMON_BOX));
	const retained = scoped.contract.retained_steps.filter((entry) => entry.file === COMMON_BOX);
	assert.equal(retained.length, 2);
	for (const entry of retained) {
		const child = pipeline
			.jobsOfText(source, COMMON_BOX)
			.find((candidate) => candidate.id === entry.job);
		const transport = pipeline.step(child.body, entry.name).replace(/\n+$/, '');
		assert.match(transport, /^ {10}overwrite: true$/m);
		assert.equal(
			isRetainedQualification(
				{ rel: COMMON_BOX },
				{ id: entry.job },
				{ name: entry.name, body: transport }
			),
			true
		);
		const missingOverwrite = transport.replace('          overwrite: true', '');
		assert.notEqual(missingOverwrite, transport);
		assert.throws(() =>
			isRetainedQualification(
				{ rel: COMMON_BOX },
				{ id: entry.job },
				{ name: entry.name, body: missingOverwrite }
			)
		);
	}
	for (const [before, after] of [
		[owner.step, 'Unknown readonly consumer'],
		[
			'--validate-scope-receipt qualification/stable-core-js-suite.json',
			'--receipt qualification/stable-core-js-suite.json'
		],
		[
			'node tools/ci/validate-js-feature-results.cjs feature-timings',
			'node tools/ci/validate-js-feature-results.cjs feature-timings || true'
		],
		['node tools/ci/validate-js-feature-results.cjs feature-timings', 'echo skipped-union']
	]) {
		const changed = source.replace(before, after);
		assert.notEqual(changed, source);
		assert.throws(() => scoped.projectScopedSteps(changed, COMMON_BOX));
	}
	assert.throws(() => scoped.projectScopedSteps(source.replace(step, ''), COMMON_BOX));
	const unknown =
		'      - name: Unknown receipt reader\n        run: node tools/ci/dev-release-qualification.cjs --scope core-js-suite --validate-scope-receipt qualification/stable-core-js-suite.json\n';
	assert.throws(() => scoped.projectScopedSteps(source.replace(step, step + unknown), COMMON_BOX));
}
checkCommonReceiptConsumer();

// Release waits for every original job: its caller in ci.yml must reach every
// other job of ci.yml through needs, and inside ci-release.yml publication
// waits for the preflight. The dispatch-only verdict cannot run on a release
// push and is checked independently below.
const topJobs = pipeline.jobs(ENTRY);
const needsById = new Map(
	topJobs.map((candidate) => [candidate.id, pipeline.needsOf(candidate.body)])
);
const awaited = new Set();
const pending = [...(needsById.get(PUBLICATION) ?? [])];
while (pending.length > 0) {
	const id = pending.pop();
	if (awaited.has(id)) continue;
	awaited.add(id);
	pending.push(...(needsById.get(id) ?? []));
}
for (const candidate of topJobs) {
	const isExempt = candidate.id === PUBLICATION || BESIDE[candidate.id]?.awaited === false;
	if (!isExempt && !awaited.has(candidate.id)) {
		errors.push(`release can publish without waiting for ${candidate.id}`);
	}
}
if (pipeline.field(pipeline.job(PUBLICATION), 'uses') !== `./${RELEASE_BOX}`)
	errors.push(`${PUBLICATION} must call ${RELEASE_BOX}`);
if (JSON.stringify(pipeline.needsOf(pipeline.job('release'))) !== JSON.stringify(RELEASE_NEEDS))
	errors.push(`release must wait for ${RELEASE_NEEDS.join(', ')}`);

// ============================================
// ============================================
// ======= 3/ One Root, One Lane Per OS =======
// ============================================
// ============================================

/**
 * Lists every way the run graph could stop reading as one root, one lane per
 * OS and one release. GitHub draws no box around a called workflow: it
 * flattens its jobs into the run's graph, so a second job without needs in a
 * lane is a second edge from the root, and a second job nothing needs is a
 * second edge into the release. Release still needs the root: it reads the
 * plan from it, and a plan handed through the lanes' outputs would depend on
 * those outputs surviving "Re-run failed jobs", where a lost value skips the
 * release instead of failing it.
 * @param {Array<{rel: string, text: string}>} files The pipeline.
 * @returns {string[]}
 */
// Exact intended independent receiver from the previously reviewed manual enrollment design.

/**
 * Each lane's jobs in file order, with the exact needs and the stage of each.
 * Every lane reads unit -> integration -> E2E -> build -> install and launch
 * -> verdict. Stages follow one another strictly: no job runs beside the
 * stage before the verdict, and the verdict waits for the last stage alone. A
 * run whose later stages the change impact plan left out ends on the verdict of
 * its Unit rows instead: exactly one of the two runs.
 */
const LANE_GRAPHS = {
	[MACOS_BOX]: macRole.GRAPH,
	[WINDOWS_BOX]: [
		['test-ahk', [], 'unit'],
		['integration-ahk', ['test-ahk'], 'integration'],
		['e2e-ahk', ['integration-ahk'], 'e2e'],
		['package-windows', ['e2e-ahk'], 'build'],
		['launch-windows', ['package-windows'], 'testbuild'],
		['windows-ok', ['launch-windows'], 'verdict'],
		['windows-rows-ok', ['test-ahk'], 'rows-verdict']
	],
	[LINUX_BOX]: [
		['test-linux', [], 'unit'],
		['integration-linux', ['test-linux'], 'integration'],
		['e2e-linux', ['integration-linux'], 'e2e'],
		['package-linux', ['e2e-linux'], 'build'],
		['install-linux', ['package-linux'], 'testbuild'],
		['linux-ok', ['install-linux'], 'verdict'],
		['linux-rows-ok', ['test-linux'], 'rows-verdict']
	]
};

function graphProblems(files) {
	const problems = [];
	const topLevel = pipeline.jobsOfText(files.find((entry) => entry.rel === ENTRY).text, ENTRY);
	const roots = topLevel
		.filter((candidate) => pipeline.needsOf(candidate.body).length === 0)
		.map((candidate) => candidate.id);
	if (JSON.stringify(roots) !== JSON.stringify(['prepare-common', ROOT])) {
		problems.push(
			`ci.yml must have exactly the formatter and release-plan roots, ${ROOT}, that need nothing; got [${roots.join(', ')}]`
		);
	}
	const lanes = topLevel.filter(
		(candidate) =>
			pipeline.field(candidate.body, 'uses') !== null &&
			candidate.id !== PUBLICATION &&
			!isBeside(candidate.id)
	);
	for (const [id, { needs }] of Object.entries(BESIDE)) {
		const beside = topLevel.find((candidate) => candidate.id === id);
		if (!beside || JSON.stringify(pipeline.needsOf(beside.body)) !== JSON.stringify(needs))
			problems.push(`${id} must need exactly [${needs.join(', ')}]`);
	}
	// The load check runs only when the plan runs the Windows lane it guards.
	const load = topLevel.find((candidate) => candidate.id === 'windows-load');
	if (!load || JSON.stringify(pipeline.needsOf(load.body)) !== JSON.stringify([ROOT]))
		problems.push('the Windows load check must follow the release plan alone');
	for (const lane of lanes) {
		const needs = pipeline.needsOf(lane.body);
		if (JSON.stringify(needs) !== JSON.stringify(laneNeeds(lane.id))) {
			problems.push(
				`caller ${lane.id} must need [${laneNeeds(lane.id).join(', ')}], so the roots fan out to one job per lane; got [${needs.join(', ')}]`
			);
		}
	}
	const releaseEntry = files.find((entry) => entry.rel === RELEASE_BOX);
	const releaseJobs = releaseEntry ? pipeline.jobsOfText(releaseEntry.text, RELEASE_BOX) : [];
	const release = releaseJobs.find((candidate) => candidate.id === 'release');
	const releaseNeeds = release ? [...pipeline.needsOf(release.body)].sort() : [];
	const expectedRelease = [...RELEASE_NEEDS].sort();
	if (JSON.stringify(releaseNeeds) !== JSON.stringify(expectedRelease)) {
		problems.push(
			`release must need exactly its publication preflight, [${expectedRelease.join(', ')}]; got [${releaseNeeds.join(', ')}]`
		);
	}
	const preflight = releaseJobs.find((candidate) => candidate.id === 'publication-plan');
	if (!preflight || pipeline.needsOf(preflight.body).length !== 0) {
		problems.push(`the publication preflight must be the entry of ${RELEASE_BOX}`);
	}
	if (
		JSON.stringify(releaseJobs.map((job) => job.id)) !==
		JSON.stringify([...RELEASE_NEEDS, 'release'])
	) {
		problems.push(`${RELEASE_BOX} must contain only ${RELEASE_NEEDS.join(', ')} and release`);
	}
	const film = releaseJobs.find((candidate) => candidate.id === 'promo-film');
	if (
		!film ||
		JSON.stringify(pipeline.needsOf(film.body)) !== JSON.stringify(['publication-plan']) ||
		pipeline.field(film.body, 'if') !== (release && pipeline.field(release.body, 'if'))
	) {
		problems.push(
			`the film render must follow the publication preflight and run only for a release`
		);
	}
	const verdict = topLevel.find((candidate) => candidate.id === PUBLICATION);
	if (
		!verdict ||
		pipeline.field(verdict.body, 'uses') !== `./${RELEASE_BOX}` ||
		JSON.stringify(pipeline.needsOf(verdict.body)) !==
			JSON.stringify(['macos', 'windows', 'linux', 'core', 'complete'])
	) {
		problems.push('the release caller must wait for the shared core and every OS result');
	}
	if (
		topLevel.length !== 8 + Object.keys(BESIDE).length ||
		topLevel.some(
			(job) =>
				!isBeside(job.id) &&
				![
					'prepare-common',
					'windows-load',
					'validate',
					'core',
					'macos',
					'windows',
					'linux',
					PUBLICATION
				].includes(job.id)
		)
	) {
		problems.push(
			'ci.yml must contain only the two roots, the Windows load check, the four lane callers, Release and the jobs beside them'
		);
	}
	for (const rel of BOXES) {
		const entry = files.find((candidate) => candidate.rel === rel);
		if (!entry) {
			problems.push(`${rel} is not part of the pipeline`);
			continue;
		}
		const jobs = pipeline.jobsOfText(entry.text, rel);
		const graph = LANE_GRAPHS[rel];
		const sequence = graph.map(([id]) => id);
		if (JSON.stringify(jobs.map((job) => job.id)) !== JSON.stringify(sequence)) {
			problems.push(
				`${rel} must expose unit tests, integration tests, E2E, package, installed launch and verdict in order`
			);
		}
		for (const [id, expected, stage] of graph) {
			const job = jobs.find((candidate) => candidate.id === id);
			if (!job || JSON.stringify(pipeline.needsOf(job.body)) !== JSON.stringify(expected)) {
				problems.push(`${rel} ${id} must need exactly ${expected.join(', ')}`);
			}
			if (job && rel !== MACOS_BOX && !['unit', 'verdict', 'rows-verdict'].includes(stage)) {
				const expectedOutputs = [
					'    outputs:',
					...(id === 'package-linux'
						? [
								'      install_matrix: ${{ steps.install-plan.outputs.matrix }}',
								'      install_metadata: ${{ steps.install-plan.outputs.metadata }}'
							]
						: []),
					'      ci_predecessors: ${{ toJSON(needs) }}',
					'      ci_source_sha: ${{ github.sha }}',
					'      ci_run_id: ${{ github.run_id }}',
					'      ci_attempt: ${{ github.run_attempt }}'
				].join('\n');
				const blocks = [...job.body.matchAll(/^ {4}outputs:\n((?: {6}[^\n]*(?:\n|$)|\n)*)/gm)];
				if (blocks.length !== 1 || blocks[0][0].trimEnd() !== expectedOutputs)
					problems.push(`${rel} ${id} must retain genuine adjacent scheduler custody`);
			}
			if (job && pipeline.field(job.body, 'continue-on-error') !== macRole.toleranceOf(id)) {
				problems.push(`${rel} ${id} must remain a mandatory phase`);
			}
			const expectedCondition = macRole.admission(id, STAGE_CONDITIONS[stage]);
			if (job && pipeline.field(job.body, 'if') !== expectedCondition) {
				problems.push(`${rel} ${id} must retain its exact mandatory admission`);
			}
		}
		if (rel === MACOS_BOX) problems.push(...macStageProblems(entry.text));
		const needsOfJob = new Map(
			jobs.map((candidate) => [candidate.id, pipeline.needsOf(candidate.body)])
		);
		const entries = jobs
			.filter((candidate) => needsOfJob.get(candidate.id).length === 0)
			.map((candidate) => candidate.id);
		const needed = new Set([...needsOfJob.values()].flat());
		const exits = jobs
			.filter((candidate) => !needed.has(candidate.id))
			.map((candidate) => candidate.id);
		if (JSON.stringify(entries) !== JSON.stringify([sequence[0]]))
			problems.push(rel + ' must retain exactly its unit entry.');
		const verdicts = graph.filter(([, , stage]) => stage.endsWith('verdict')).map(([id]) => id);
		if (JSON.stringify(exits) !== JSON.stringify(verdicts))
			problems.push(rel + ' must retain exactly its verdict exits.');
		for (const [id, needs] of needsOfJob) {
			for (const need of needs) {
				if (!needsOfJob.has(need))
					problems.push(`${rel} job ${id} needs ${need}, which is not a job of its file`);
			}
		}
	}
	return problems;
}

for (const role of [
	'tooltip-canvas',
	'managed-ollama-native',
	'cold-bootstrap-native',
	'item36-native',
	'lease-silence-native'
]) {
	const source = pipeline.file(MACOS_BOX);
	const stage = macRole.stage[role];
	const job = pipeline.jobsOfText(source, MACOS_BOX).find((job) => job.id === stage);
	const steps = macRole.selected(job.body, role);
	const first = steps[0].body;
	const predicate = pipeline.stepField(first, 'if');
	for (const [label, altered] of [
		['missing role', ''],
		['duplicate role', first + '\n' + first],
		[
			'reassigned role',
			first.replace("env.MACOS_STAGE_ROLE == '" + role + "'", "env.MACOS_STAGE_ROLE == 'foreign'")
		],
		['conditional role', first.replace(predicate, 'false')],
		['forgiven role', first + '\n        continue-on-error: true'],
		['broad manual admission', first.replace(predicate, 'always()')]
	])
		mustCatch(role + ': ' + label, MACOS_BOX, first, altered, graphProblems);
	for (const [label, property] of [
		['cross-lane prerequisite', '    needs: test-linux\n'],
		['cycle', '    needs: ' + stage + '\n'],
		['release output', '    outputs:\n      assets: fake\n'],
		['inherited secret', '    secrets: inherit\n']
	])
		mustCatch(
			role + ': ' + label,
			MACOS_BOX,
			'  ' + stage + ':\n',
			'  ' + stage + ':\n' + property,
			graphProblems
		);
}
for (const [label, before, after] of [
	[
		'lease source runner wrong',
		'tools/diagnostics/run_lease_silence_native.sh',
		'tools/diagnostics/foreign_native.sh'
	],
	[
		'lease closed parser omitted',
		'node tools/test/test-lease-silence-xctest-evidence.cjs',
		'echo omitted'
	],
	[
		'lease status absent',
		'            ${{ runner.temp }}/lease-silence-native/swift-status.txt\n',
		''
	],
	[
		'native runner authority',
		pipeline.job('e2e-hs'),
		pipeline
			.job('e2e-hs')
			.replace(
				'runs-on: ${{ fromJSON(needs.integration-hs.outputs.e2e_metadata)[matrix.lot].runner }}',
				'runs-on: ubuntu-latest'
			)
	],
	[
		'native timeout authority',
		pipeline.job('e2e-hs'),
		pipeline
			.job('e2e-hs')
			.replace(
				'timeout-minutes: ${{ fromJSON(needs.integration-hs.outputs.e2e_metadata)[matrix.lot].timeout_minutes }}',
				'timeout-minutes: 360'
			)
	]
])
	mustCatch(label, MACOS_BOX, before, after, graphProblems);

// Independent Linux suites still gate packaging and the mandatory verdict.
// Ordered Linux suites still gate packaging and the mandatory verdict.
for (const [what, from, to] of [
	[
		'Linux E2E omits its integration prerequisite',
		"  e2e-linux:\n    name: 'E2E tests'\n    needs: [integration-linux]\n",
		"  e2e-linux:\n    name: 'E2E tests'\n"
	],
	[
		'Linux integration omits its unit prerequisite',
		"  integration-linux:\n    name: 'Integration tests'\n    needs: [test-linux]\n",
		"  integration-linux:\n    name: 'Integration tests'\n"
	],
	['Linux package omits E2E', '    needs: [e2e-linux]\n', '    needs: []\n'],
	[
		'Linux package admits a failed E2E on manual dispatch',
		'    needs: [e2e-linux]\n',
		"    needs: [e2e-linux]\n    if: ${{ !cancelled() && (needs.e2e-linux.result == 'success' || github.event_name == 'workflow_dispatch') }}\n"
	],
	[
		'Linux package runs whatever the E2E result',
		'    needs: [e2e-linux]\n',
		'    needs: [e2e-linux]\n    if: always()\n'
	],
	[
		'Linux E2E forwards an integration predicate for a diagnostic build',
		'      ci_attempt: ${{ github.run_attempt }}\n\n    steps:\n      - uses: actions/checkout@v4\n\n      # The rows spent',
		'      ci_attempt: ${{ github.run_attempt }}\n      ci_integration_result: ${{ needs.integration-linux.result }}\n\n    steps:\n      - uses: actions/checkout@v4\n\n      # The rows spent'
	]
]) {
	mustCatch(what, LINUX_BOX, from, to, graphProblems);
}

// Unit completion precedes Integration, Integration precedes E2E, and neither
// conditions nor forgiveness may turn any required phase into a silent success.
for (const [rel, id, unit] of [
	[WINDOWS_BOX, 'integration-ahk', 'test-ahk'],
	[WINDOWS_BOX, 'e2e-ahk', 'integration-ahk'],
	[MACOS_BOX, 'integration-hs', 'test-hs'],
	[MACOS_BOX, 'e2e-hs', 'integration-hs'],
	[LINUX_BOX, 'integration-linux', 'test-linux'],
	[LINUX_BOX, 'e2e-linux', 'integration-linux']
]) {
	const prerequisite =
		rel === MACOS_BOX
			? id === 'integration-hs'
				? `    needs:\n      - ${unit}\n    outputs:`
				: `      actions: read\n    needs:\n      - ${unit}\n      - e2e-ollama-build\n    runs-on: \${{ fromJSON(needs.${unit}`
			: `    needs: [${unit}]\n${id.startsWith('integration-') ? '    if: inputs.tail\n' : ''}`;
	for (const suffix of ['    if: false\n', '    continue-on-error: true\n']) {
		mustCatch(
			`${id} must remain mandatory`,
			rel,
			prerequisite,
			rel === MACOS_BOX
				? id === 'integration-hs'
					? prerequisite.replace('    outputs:', suffix + '    outputs:')
					: prerequisite.replace('    runs-on:', suffix + '    runs-on:')
				: prerequisite + suffix,
			graphProblems
		);
	}
}

errors.push(...graphProblems(pipeline.files()));
// E2E needs Integration and Build needs E2E; both read Actions evidence, and each anchor names its own runner.
// The receiving E2E job and Build also need the managed Ollama build job.
const MACOS_E2E_NEEDS_BLOCK = '    needs:\n      - integration-hs\n      - e2e-ollama-build\n';
const MACOS_E2E_NEEDS =
	'      actions: read\n' +
	MACOS_E2E_NEEDS_BLOCK +
	'    runs-on: ${{ fromJSON(needs.integration-hs';
const MACOS_BUILD_NEEDS_BLOCK = '    needs:\n      - e2e-ollama-build\n      - e2e-hs\n';
const MACOS_BUILD_NEEDS =
	'      actions: read\n' +
	MACOS_BUILD_NEEDS_BLOCK +
	'    # Outside a release a red cell never hides whether the application starts';
const MACOS_LAUNCH_NEEDS = `    needs:\n      - package-macos\n    if: ${START.launch}\n`;
const MACOS_INTEGRATION_NEEDS = '    needs:\n      - test-hs\n    outputs:\n';
for (const [what, rel, from, to] of [
	[
		'a second root in ci.yml',
		ENTRY,
		'\njobs:\n',
		'\njobs:\n  lint:\n    runs-on: ubuntu-latest\n    steps:\n      - run: echo lint\n'
	],
	[
		'a caller that no longer needs the root',
		ENTRY,
		"    name: 'Linux'\n    needs: [validate, prepare-common]\n",
		"    name: 'Linux'\n"
	],
	[
		'a caller that also needs another lane',
		ENTRY,
		"    name: 'Windows'\n    needs: [validate, prepare-common, windows-load]\n",
		"    name: 'Windows'\n    needs: [validate, macos]\n"
	],
	[
		'a Windows lane that starts before its driver loads',
		ENTRY,
		"    name: 'Windows'\n    needs: [validate, prepare-common, windows-load]\n",
		"    name: 'Windows'\n    needs: [validate, prepare-common]\n"
	],
	[
		'release that no longer waits for a lane',
		ENTRY,
		'    needs:\n      - macos\n      - windows\n      - linux\n      - core\n',
		'    needs: [core, macos, windows]\n'
	],
	[
		'release that stops reading the plan from the root',
		RELEASE_BOX,
		releaseJobsContract.afterPreflight('promo-film'),
		'    needs: [macos, windows, linux]\n'
	],
	[
		'a sixth entry in the macOS lane',
		MACOS_BOX,
		MACOS_E2E_NEEDS,
		MACOS_E2E_NEEDS.replace(MACOS_E2E_NEEDS_BLOCK, '')
	],
	[
		'macOS E2E stops waiting for the managed Ollama builds it receives',
		MACOS_BOX,
		MACOS_E2E_NEEDS,
		MACOS_E2E_NEEDS.replace('      - e2e-ollama-build\n', '')
	],
	[
		'macOS packaging stops waiting for E2E',
		MACOS_BOX,
		MACOS_BUILD_NEEDS,
		MACOS_BUILD_NEEDS.replace(MACOS_BUILD_NEEDS_BLOCK, '    needs: []\n')
	],
	[
		'macOS packaging stops admitting the managed Ollama build job',
		MACOS_BOX,
		MACOS_BUILD_NEEDS,
		MACOS_BUILD_NEEDS.replace('      - e2e-ollama-build\n', '')
	],
	[
		'macOS packaging waits for units only',
		MACOS_BOX,
		MACOS_BUILD_NEEDS,
		MACOS_BUILD_NEEDS.replace('      - e2e-hs\n', '      - test-hs\n')
	],
	[
		'macOS packaging runs beside E2E again, after Integration only',
		MACOS_BOX,
		MACOS_BUILD_NEEDS,
		MACOS_BUILD_NEEDS.replace('      - e2e-hs\n', '      - integration-hs\n')
	],
	[
		'macOS packaging also waits for Integration',
		MACOS_BOX,
		MACOS_BUILD_NEEDS,
		MACOS_BUILD_NEEDS.replace('      - e2e-hs\n', '      - integration-hs\n      - e2e-hs\n')
	],
	[
		'native canvas stops waiting for integration tests',
		MACOS_BOX,
		MACOS_E2E_NEEDS,
		MACOS_E2E_NEEDS.replace(MACOS_E2E_NEEDS_BLOCK, '    needs: []\n')
	],
	[
		'native canvas stops waiting for E2E',
		MACOS_BOX,
		MACOS_E2E_NEEDS,
		MACOS_E2E_NEEDS.replace('      - integration-hs\n', '      - package-macos\n')
	],
	[
		'macOS E2E skips its integration prerequisite',
		MACOS_BOX,
		MACOS_E2E_NEEDS,
		MACOS_E2E_NEEDS.replace('      - integration-hs\n', '      - test-hs\n')
	],
	[
		'macOS integration omits its unit prerequisite',
		MACOS_BOX,
		MACOS_INTEGRATION_NEEDS,
		MACOS_INTEGRATION_NEEDS.replace('    needs:\n      - test-hs\n', '')
	],
	[
		'macOS test build waits for E2E beside Build again',
		MACOS_BOX,
		MACOS_LAUNCH_NEEDS,
		MACOS_LAUNCH_NEEDS.replace('      - package-macos\n', '      - e2e-hs\n      - package-macos\n')
	],
	[
		'macOS test build stops waiting for Build',
		MACOS_BOX,
		MACOS_LAUNCH_NEEDS,
		MACOS_LAUNCH_NEEDS.replace('      - package-macos\n', '      - e2e-hs\n')
	],
	[
		'a third entry in the Linux lane',
		LINUX_BOX,
		"    name: 'Install and launch'\n    runs-on: ubuntu-latest\n    needs: [package-linux]\n",
		"    name: 'Install and launch'\n    runs-on: ubuntu-latest\n"
	],
	['a third entry in the Windows lane', WINDOWS_BOX, '    needs: [e2e-ahk]\n', ''],
	[
		'Windows packaging stops waiting for unit and integration tests',
		WINDOWS_BOX,
		"  e2e-ahk:\n    name: 'E2E tests (Engine E2E corpus)'\n    needs: [integration-ahk]\n    runs-on: windows-latest\n    outputs:\n      ci_predecessors: ${{ toJSON(needs) }}\n",
		"  e2e-ahk:\n    name: 'E2E tests (Engine E2E corpus)'\n    needs: [integration-ahk]\n    runs-on: windows-latest\n    outputs:\n      ci_predecessors: success\n"
	],
	[
		'Windows packaging stops waiting for E2E tests',
		WINDOWS_BOX,
		'    needs: [e2e-ahk]\n',
		'    needs: [test-ahk]\n'
	],
	[
		'Windows E2E omits its integration prerequisite',
		WINDOWS_BOX,
		"  e2e-ahk:\n    name: 'E2E tests (Engine E2E corpus)'\n    needs: [integration-ahk]\n",
		"  e2e-ahk:\n    name: 'E2E tests (Engine E2E corpus)'\n"
	],
	[
		'Windows E2E skips its integration prerequisite',
		WINDOWS_BOX,
		"  e2e-ahk:\n    name: 'E2E tests (Engine E2E corpus)'\n    needs: [integration-ahk]\n",
		"  e2e-ahk:\n    name: 'E2E tests (Engine E2E corpus)'\n    needs: [test-ahk]\n"
	],
	[
		'Windows integration omits its unit prerequisite',
		WINDOWS_BOX,
		"  integration-ahk:\n    name: 'Integration tests'\n    needs: [test-ahk]\n",
		"  integration-ahk:\n    name: 'Integration tests'\n"
	],
	[
		'Linux E2E skips its integration prerequisite',
		LINUX_BOX,
		"  e2e-linux:\n    name: 'E2E tests'\n    needs: [integration-linux]\n",
		"  e2e-linux:\n    name: 'E2E tests'\n    needs: [test-linux]\n"
	],
	[
		'a second exit in the macOS lane',
		MACOS_BOX,
		'    needs:\n      - launch\n',
		'    needs:\n      - test-hs\n'
	],
	[
		'a second exit in the Linux lane',
		LINUX_BOX,
		'    needs: [install-linux]\n    if: always() && inputs.tail\n',
		'    if: always() && inputs.tail\n'
	]
]) {
	mustCatch(what, rel, from, to, graphProblems);
}

// ==========================================
// ==========================================
// ======= 4/ Every Job Gates The Run =======
// ==========================================
// ==========================================

/**
 * Lists how a job of ci.yml could skip or forgive a lane. A skipped lane skips
 * release too, so a pull request shows green without that OS and a push to
 * dev or main silently publishes nothing; a forgiven job lets the run pass red.
 * @param {Array<{rel: string, text: string}>} files The pipeline.
 * @returns {string[]}
 */
function topJobProblems(files) {
	const problems = [];
	const jobs = [ENTRY, RELEASE_BOX].flatMap((rel) => {
		const entry = files.find((candidate) => candidate.rel === rel);
		if (!entry) {
			problems.push(`${rel} is not part of the pipeline`);
			return [];
		}
		return pipeline.jobsOfText(entry.text, rel);
	});
	for (const candidate of jobs) {
		const expected =
			// The film render and the update proof run for a release only, as Publish, which needs them.
			candidate.file === RELEASE_BOX && RELEASE_ONLY_JOBS.includes(candidate.id)
				? RELEASE_IF
				: candidate.file === ENTRY && candidate.id === PUBLICATION
					? MANUAL_VERDICT_IF
					: candidate.file === ENTRY && ['windows', 'macos', 'linux'].includes(candidate.id)
						? LANE_IF(candidate.id)
						: // The Windows caller needs it, and Release refuses a planned lane that is skipped.
							candidate.file === ENTRY && candidate.id === 'windows-load'
							? LANE_IF('windows')
							: candidate.file === ENTRY && isBeside(candidate.id)
								? START[candidate.id]
								: null;
		const condition = pipeline.field(candidate.body, 'if');
		if (condition !== expected) {
			problems.push(
				expected === null
					? `${candidate.file} job ${candidate.id} must set no job-level if (got: ${condition}): a skipped lane reads as green`
					: `${candidate.file} job ${candidate.id} must keep exactly if: ${expected}, got: ${condition}`
			);
		}
		const forgiven = pipeline.field(candidate.body, 'continue-on-error');
		if (forgiven !== null) {
			problems.push(
				`${candidate.file} job ${candidate.id} sets continue-on-error: ${forgiven}; its failure must fail the run`
			);
		}
	}
	if (!jobs.some((candidate) => candidate.file === RELEASE_BOX && candidate.id === 'release'))
		problems.push(`${RELEASE_BOX} has no release job`);
	return problems;
}

/**
 * Rejects permissions outside each exact role: three Common custody jobs, and
 * the macOS caller with its E2E stage (whose managed Ollama cells receive the
 * parallel clean build artifact) and its Build (which waits beside E2E for the
 * qualified native inputs), and the Windows caller with its Build (whose
 * token SignPath uses to fetch the unsigned exe), may read Actions evidence;
 * release and its caller
 * in ci.yml alone may write repository contents.
 * @param {Array<{rel: string, text: string}>} files The pipeline.
 * @returns {string[]}
 */
function permissionProblems(files) {
	const problems = [];
	const evidenceReaders = new Set([
		`${ENTRY}:core`,
		// The path scope reads the last green dev run from the CI run listing.
		`${ENTRY}:validate`,
		`${COMMON_BOX}:common-verdict`,
		`${ENTRY}:macos`,
		...['e2e-hs', 'package-macos', 'apple-e2e', 'apple-ok'].map((id) => `${MACOS_BOX}:${id}`),
		// SignPath reads the Windows Build job and downloads its unsigned exe
		// with that job's token; its caller grants the same ceiling.
		`${ENTRY}:windows`,
		`${WINDOWS_BOX}:package-windows`,
		// The release preflight reads the run's own jobs for the timing summary.
		`${RELEASE_BOX}:publication-plan`
	]);
	// Each starts one workflow and runs no code of the commit with that token.
	const dispatchers = new Set([`${ENTRY}:follow`, `${ENTRY}:dev-site`]);
	const grantOf = (rel, id) => {
		// The Release caller grants its preflight's actions: read too.
		if (rel === ENTRY && id === PUBLICATION) return 'contents: write actions: read';
		if (rel === RELEASE_BOX && id === 'release') return 'contents: write';
		if (evidenceReaders.has(`${rel}:${id}`)) return 'contents: read actions: read';
		return dispatchers.has(`${rel}:${id}`) ? 'actions: write' : null;
	};
	for (const entry of files) {
		const lines = entry.text.split('\n');
		const at = lines.findIndex((line) => /^permissions:/.test(line));
		const granted = [];
		if (at >= 0) {
			const inline = lines[at].replace(/^permissions:/, '').trim();
			if (inline !== '') granted.push(inline);
			for (let index = at + 1; index < lines.length; index++) {
				if (lines[index].trim() === '' || lines[index].trimStart().startsWith('#')) continue;
				if (!/^\s/.test(lines[index])) break;
				granted.push(lines[index].trim());
			}
		}
		if (granted.join(', ') !== 'contents: read') {
			problems.push(
				`${entry.rel} must grant exactly permissions: contents: read, got: ${granted.join(', ') || 'none'}`
			);
		}
		for (const candidate of pipeline.jobsOfText(entry.text, entry.rel)) {
			const value = pipeline.field(candidate.body, 'permissions');
			const expected = grantOf(entry.rel, candidate.id);
			if (dispatchers.has(`${entry.rel}:${candidate.id}`) && /\buses:/.test(candidate.body))
				problems.push(`${entry.rel} job ${candidate.id} must run no action with its token`);
			if (value !== expected) {
				problems.push(
					`${entry.rel} job ${candidate.id} must ${expected ? `grant exactly ${expected}` : 'not widen the permissions'}, got: ${value}`
				);
			}
		}
	}
	return problems;
}

// The independent benchmark also receives a repository token on every main push.
// Include it here even though it is not called by the release workflow.
const benchmarkWorkflow = {
	rel: '.github/workflows/bench.yml',
	text: fs.readFileSync(path.resolve(__dirname, '../../.github/workflows/bench.yml'), 'utf8')
};
errors.push(
	...topJobProblems(pipeline.files()),
	...permissionProblems([...pipeline.files(), benchmarkWorkflow])
);

// The remap runtime workflow is dispatch or path-filtered, never called by ci.yml, so
// nothing else proves it exists, reads contents only, builds the revision the runtime
// patch set is anchored to, and covers every C++ test the shared lane cannot compile.
{
	const root = path.resolve(__dirname, '../..');
	const read = (rel) => fs.readFileSync(path.join(root, rel), 'utf8');
	const rel = '.github/workflows/remap-runtime-build.yml';
	const text = read(rel);
	errors.push(...permissionProblems([{ rel, text }]));
	const pinned = /UPSTREAM = "([0-9a-f]{40})"/.exec(
		read('tools/build/remap_runtime_patch.py')
	)?.[1];
	if (!pinned || !text.includes(`ref: ${pinned}\n`))
		errors.push(
			`${rel} must check out the Karabiner-Elements revision ${pinned} of remap_runtime_patch.py`
		);
	// test-remap-runtime-run-admission.cjs holds which job of it may be forgiven.
	if (!/\n {2}vendor-header-tests:\n/.test(text))
		errors.push(`${rel} must keep one vendor-header-tests job`);
	const names = fs.readdirSync(path.join(root, 'tools/diagnostics'));
	const runner = read('tools/test/run-hs274-diagnostics-tests.cjs');
	const pythonTests = names
		.filter((name) => /^hs274_.+_test\.py$/.test(name))
		.map((name) => read(`tools/diagnostics/${name}`));
	const uncovered = (workflowText) =>
		names
			.filter((entry) => /^hs274-.+-test\.cpp$/.test(entry))
			.filter(
				(name) =>
					!workflowText.includes(name.replace(/\.cpp$/, '')) &&
					!runner.includes(`'${name}'`) &&
					!pythonTests.some((source) => source.includes(name))
			);
	for (const name of uncovered(text))
		errors.push(
			`tools/diagnostics/${name} is compiled by no lane (${rel}, the runner, a Python suite)`
		);
	// The rule must fail when a vendor-header test leaves the workflow.
	const dropped = text.replace(/ {10}compile hs274-baseline-v2-test\n.*\n/, '');
	if (!uncovered(dropped).includes('hs274-baseline-v2-test.cpp'))
		errors.push(`${rel}: the coverage rule did not report a dropped baseline-v2 test`);
}
for (const [what, from, to] of [
	['if: false on the Windows caller', '  windows:\n', '  windows:\n    if: false\n'],
	[
		'a push-only condition on the Linux caller',
		'  linux:\n',
		"  linux:\n    if: github.event_name == 'push'\n"
	],
	['always() on the macOS caller', '  macos:\n', '  macos:\n    if: always()\n'],
	['if: false on validate', '  validate:\n', '  validate:\n    if: false\n'],
	['continue-on-error on validate', '  validate:\n', '  validate:\n    continue-on-error: true\n'],
	[
		'continue-on-error on the Windows caller',
		'  windows:\n',
		'  windows:\n    continue-on-error: true\n'
	],
	[
		'continue-on-error on the Release caller',
		`  ${PUBLICATION}:\n`,
		`  ${PUBLICATION}:\n    continue-on-error: true\n`
	],
	['if: false on the Release caller', `    if: ${MANUAL_VERDICT_IF}\n`, '    if: false\n']
]) {
	mustCatch(what, ENTRY, from, to, topJobProblems);
}
for (const [what, from, to] of [
	['continue-on-error on release', '  release:\n', '  release:\n    continue-on-error: true\n'],
	...releaseJobsContract.statusFunctionFixtures(RELEASE_IF),
	['if: false on the preflight', '  publication-plan:\n', '  publication-plan:\n    if: false\n']
]) {
	mustCatch(what, RELEASE_BOX, from, to, topJobProblems);
}
for (const [what, rel, from, to] of [
	['missing token permissions', ENTRY, 'permissions:\n  contents: read\n', ''],
	[
		'write-all at the top of ci.yml',
		ENTRY,
		'permissions:\n  contents: read\n',
		'permissions: write-all\n'
	],
	[
		'contents: write for a lane',
		LINUX_BOX,
		'permissions:\n  contents: read\n',
		'permissions:\n  contents: write\n'
	],
	[
		'a write grant on a caller',
		ENTRY,
		"    name: 'macOS'\n",
		"    name: 'macOS'\n    permissions:\n      contents: write\n"
	],
	[
		'a write grant on the preflight',
		RELEASE_BOX,
		"    name: 'Verify all lanes and original plan'\n",
		"    name: 'Verify all lanes and original plan'\n    permissions:\n      contents: write\n"
	],
	[
		'write-all at the top of ci-release.yml',
		RELEASE_BOX,
		'permissions:\n  contents: read\n',
		'permissions: write-all\n'
	]
]) {
	mustCatch(what, rel, from, to, permissionProblems);
}

assert.deepEqual(
	permissionProblems([...pipeline.files(), benchmarkWorkflow]),
	[],
	'Only exact Common evidence readers and release may override workflow permissions.'
);
for (const [rel, id] of [
	[ENTRY, 'core'],
	[COMMON_BOX, 'common-verdict'],
	[RELEASE_BOX, 'publication-plan']
]) {
	const matches = pipeline.jobsOfText(pipeline.file(rel), rel).filter((job) => job.id === id);
	assert.equal(matches.length, 1, id + ' has one actual permission owner');
	const body = matches[0].body;
	const grant = '    permissions:\n      contents: read\n      actions: read\n';
	assert.equal(body.split(grant).length, 2, id + ' has one exact evidence grant');
	for (const [label, replacement] of [
		['missing evidence permission', ''],
		['repository write permission', grant.replace('contents: read', 'contents: write')],
		['Actions write permission', grant.replace('actions: read', 'actions: write')],
		['extra permission', grant + '      checks: read\n'],
		['all write permissions', '    permissions: write-all\n'],
		['duplicate permission', grant + grant]
	])
		mustCatch(id + ' ' + label, rel, body, body.replace(grant, replacement), permissionProblems);
}
for (const [rel, id] of [
	[ENTRY, 'prepare-common'],
	[ENTRY, 'windows'],
	[ENTRY, 'macos'],
	[ENTRY, 'linux'],
	[COMMON_BOX, 'shared-validation'],
	[COMMON_BOX, 'common-e2e'],
	[COMMON_BOX, 'common-build'],
	[COMMON_BOX, 'common-testbuild'],
	[WINDOWS_BOX, 'launch-windows'],
	[MACOS_BOX, 'launch'],
	[LINUX_BOX, 'install-linux']
]) {
	const matches = pipeline.jobsOfText(pipeline.file(rel), rel).filter((job) => job.id === id);
	assert.equal(matches.length, 1, id + ' has one actual unrelated job');
	const body = matches[0].body;
	mustCatch(
		id + ' cannot inherit a Common evidence grant',
		rel,
		body,
		'    permissions:\n      contents: read\n      actions: read\n' + body,
		permissionProblems
	);
}

// ============================================
// ============================================
// ======= 5/ The Windows Gating Suites =======
// ============================================
// ============================================

// Unit/native gates belong to test-ahk and the engine harness to e2e-ahk.
// Both run on every profile, before packaging in a fresh workspace. Each
// must keep the failing exit of its failure branch.
const WINDOWS_GATES = [
	{
		name: 'Install the shipped Kana layout for real probes',
		run: './tools/test/install-ci-kana-layout.ps1'
	},
	{
		name: 'Build and test native navigation event owner',
		run: './tools/build/build_windows_nav_owner.ps1'
	},
	{
		name: 'Verify AHK source encoding (UTF-8 BOM + LF)',
		exits: [['if ($failures.Count -gt 0) {', '1']]
	},
	{
		name: 'Run AHK test suite',
		uses: [
			'tests\\run_all.ahk',
			'tools\\test\\validate-ahk-suite-manifest.cjs',
			'tools\\test\\test-ahk-suite-manifest.cjs" --ahk $ahk'
		],
		exits: [
			['if ($manifestExit -ne 0) {', '$manifestExit'],
			['if ($exit -ne 0) {', '$exit']
		]
	},
	{
		name: 'Run isolated AHK LLM suites',
		uses: ['run_llm_model_browser.ahk'],
		exits: [['if ($failed -gt 0) {', '1']]
	},
	{
		name: 'Check for AHK compiler warnings',
		uses: ['tests\\run_all.ahk', '--dry-run'],
		exits: [
			['if ($errors) {', '1'],
			['if ($warnings) {', '1']
		]
	},
	{
		name: 'Run E2E suite (Strategy A — pure engine injection)',
		job: 'e2e-ahk',
		uses: ['tests\\e2e\\run_e2e.ahk'],
		exits: [['if ($exit -ne 0) {', '$exit']]
	}
];

const testAhkAt = attempt(() => pipeline.locate('test-ahk'));
if (testAhkAt !== null && testAhkAt.file !== WINDOWS_BOX) {
	errors.push(`test-ahk must be a job of ${WINDOWS_BOX}, found in ${testAhkAt.file}`);
}
for (const gate of WINDOWS_GATES) {
	const found = attempt(() => pipeline.step(pipeline.job(gate.job ?? 'test-ahk'), gate.name));
	if (!found) {
		errors.push(
			`"${gate.name}" must run in job ${gate.job ?? 'test-ahk'} of ${WINDOWS_BOX}, which runs on every run`
		);
		continue;
	}
	if (pipeline.stepField(found, 'if') !== (gate.condition ?? null))
		errors.push(`"${gate.name}" gates the Windows box and must run exactly where it is owned`);
	if (pipeline.stepField(found, 'continue-on-error') !== null)
		errors.push(`"${gate.name}" gates the Windows box and must not set continue-on-error`);
	if (gate.run && pipeline.stepField(found, 'run') !== gate.run) {
		errors.push(
			`"${gate.name}" must run exactly \`${gate.run}\`, got: ${pipeline.stepField(found, 'run')}`
		);
	}
	const script = pipeline.runOf(found) ?? [];
	const code = script.filter((line) => !line.trimStart().startsWith('#')).join('\n');
	for (const token of gate.uses ?? []) {
		if (!code.includes(token)) errors.push(`"${gate.name}" no longer runs ${token}`);
	}
	for (const [opener, exit] of gate.exits ?? []) {
		const block = attempt(() => pipeline.scriptBlock(script, opener));
		if (block !== null && !pipeline.blockExits(block, exit)) {
			errors.push(
				`"${gate.name}": the branch \`${opener}\` must end with exit ${exit}, so the failure fails the step`
			);
		}
	}
}

// The release build never consumes a cached build product: package-windows
// compiles and tests the shipped native helpers clean on every run, while the
// unit runners may share one build per exact input set.
const NATIVE_CACHE_KEY = 'windows-native-pac-unit-';
function buildCacheProblems(files) {
	const problems = [];
	const entry = files.find((file) => file.rel === WINDOWS_BOX);
	const jobs = entry ? pipeline.jobsOfText(entry.text, WINDOWS_BOX) : [];
	const build = jobs.find((job) => job.id === 'package-windows');
	if (!build) return ['package-windows is missing'];
	// Named or not, any step of the release build that uses a cache action.
	for (const line of build.body.split('\n'))
		if (/^\s*(?:-\s+)?uses:\s*['"]?actions\/cache(?:\/(?:restore|save))?@/.test(line))
			problems.push(
				`package-windows uses a cache (${line.trim()}); the release build compiles clean`
			);
	if (build.body.includes(NATIVE_CACHE_KEY))
		problems.push('package-windows reads the unit-runner native helper cache');
	const unit = jobs.find((job) => job.id === 'test-ahk');
	if (!unit || !unit.body.includes('key: ' + NATIVE_CACHE_KEY))
		problems.push('the unit-runner native PAC cache key changed; re-derive this rule');
	return problems;
}
{
	const found = buildCacheProblems(pipeline.files());
	errors.push(...found);
	const buildBody = pipeline.job('package-windows');
	const checkout = '      - uses: actions/checkout@v4\n';
	if (buildBody.split(checkout).length !== 2)
		errors.push('package-windows needs one checkout to anchor the cache refusal controls');
	else
		for (const [what, step] of [
			[
				'a restored native PAC build in package-windows',
				'      - name: Restore the native PAC evaluator built from these exact inputs\n        uses: actions/cache/restore@v4\n        with:\n          path: apps/ergoptia/src/windows/vendor/ergopti_network_pac.exe\n          key: windows-native-pac-unit-x\n'
			],
			[
				'a cached build tree in package-windows',
				'      - name: Cache the build tree\n        uses: actions/cache@v4\n        with:\n          path: build\n          key: build-tree\n'
			],
			[
				'a saved build in package-windows',
				'      - name: Save the build\n        uses: actions/cache/save@v4\n        with:\n          path: build\n          key: build-tree\n'
			]
		])
			mustCatch(
				what,
				WINDOWS_BOX,
				buildBody,
				buildBody.replace(checkout, () => checkout + '\n' + step),
				buildCacheProblems
			);
}

// ==============================================
// ==============================================
// ======= 6/ No Step Can Switch A Gate Off =====
// ==============================================
// ==============================================

const conditionKey = (rel, job, name) => `${rel} job ${job} step "${name}"`;
const CONDITIONS = new Map(
	STEP_CONDITIONS.map(([rel, job, name, condition]) => [
		conditionKey(rel, job, name),
		rel === LINUX_BOX && job === HARNESS_JOB ? linuxRow(name, condition) : condition
	])
);
if (CONDITIONS.size !== STEP_CONDITIONS.length) errors.push('STEP_CONDITIONS names one step twice');
for (const job of macContract.jobs)
	for (const [index, step] of (job.steps ?? []).entries()) {
		const key = conditionKey(MACOS_BOX, job.id, step.name || '@' + index);
		if (CONDITIONS.has(key)) assert.equal(CONDITIONS.get(key), step.if ?? null);
		CONDITIONS.set(key, step.if ?? null);
	}

/**
 * Lists every step of the pipeline that could be skipped, or whose gate could
 * fail without failing the step.
 * @param {Array<{rel: string, text: string}>} files The pipeline.
 * @returns {string[]}
 */
function stepProblems(files) {
	const problems = [];
	const unseen = new Set(CONDITIONS.keys());
	for (const entry of files) {
		for (const candidate of pipeline.jobsOfText(entry.text, entry.rel)) {
			for (const [index, found] of pipeline.steps(candidate.body).entries()) {
				const where = conditionKey(
					entry.rel,
					candidate.id,
					entry.rel === MACOS_BOX ? found.name || '@' + index : found.name
				);
				unseen.delete(where);
				const condition = pipeline.stepField(found.body, 'if');
				const expected = CONDITIONS.get(where) ?? null;
				const harness =
					entry.rel === LINUX_BOX &&
					candidate.id === HARNESS_JOB &&
					condition === linuxRow(found.name, NOT_CANCELLED);
				if (condition !== expected && !harness) {
					problems.push(
						expected === null
							? `${where} sets if: ${condition}; only the steps in STEP_CONDITIONS may be conditional`
							: `${where} must keep exactly if: ${expected}, got: ${condition}`
					);
				}
				for (const line of logicalLines(found.body)) {
					if (GATE_COMMAND.test(line) && SWALLOWED.test(line)) {
						problems.push(`${where} swallows the failure of a gate: ${line.slice(0, 160)}`);
					}
				}
				// GitHub runs a step with no shell: key as `bash -e`, without
				// pipefail, so `runner | tee log` reports tee's success.
				const code = (pipeline.runOf(found.body) ?? []).filter(
					(line) => !line.trimStart().startsWith('#')
				);
				// This condition admits one native SDK case, not a broader filtered cohort.
				if (
					where ===
					conditionKey(
						MACOS_BOX,
						'e2e-hs',
						'Observe the actual no-prompt SDK permission API independently'
					)
				) {
					const commands = logicalLines(found.body).filter((line) => /\bswift test\b/.test(line));
					const expectedCommand =
						'script -q /dev/null swift test --package-path apps/ergoptia/src/macos/launcher' +
						' --scratch-path "$RUNNER_TEMP/swift-launcher-ci"' +
						" --filter 'OwnedAutomationQueryWorkerTests.testActualNoPromptPermissionAPIOnlyPublishesRetiredMetadata'" +
						' 2>&1 | tee "$transcript"';
					if (commands.length !== 1 || commands[0].replace(/\s+/g, ' ') !== expectedCommand)
						problems.push(
							`${where} must select only the original production-process SDK observation case`
						);
				}
				if (
					code.some((line) => /\|\s*tee\b/.test(line)) &&
					pipeline.stepField(found.body, 'shell') !== 'bash' &&
					!code.some((line) => /^\s*set -[a-z]*o pipefail\b/.test(line))
				) {
					problems.push(
						`${where} pipes into tee without pipefail (set -euo pipefail or shell: bash)`
					);
				}
			}
		}
	}
	for (const key of unseen)
		problems.push(`STEP_CONDITIONS lists ${key}, which the pipeline no longer has`);
	return problems;
}

const WINDOWS_FILE_RECEIVER_LINES = [
	'node "$root/tools/test/test-managed-ollama-protocol.cjs" --windows-file-port 1> $modelsOut 2> $modelsErr',
	'& "$windowsPowerShellDirectory/powershell.exe" -NoLogo -NoProfile -NonInteractive -File "$root/apps/ergoptia/src/windows/tests/unit/ai/servers/test_ollama_install_files.ps1" 1> $out 2> $err',
	'if ($modelsExit -ne 0) { throw "File component source models refused (exit $modelsExit)." }',
	'if ($nativeExit -ne 0 -or $stderr.Length -ne 0 -or',
	'& "$windowsPowerShellDirectory/powershell.exe" -NoLogo -NoProfile -NonInteractive -File "$root/apps/ergoptia/src/windows/tests/unit/ai/servers/test_ollama_managed_bootstrap.ps1" 1> $bootstrapOut 2> $bootstrapErr',
	'if ($bootstrapExit -ne 0 -or $bootstrapStderr.Length -ne 0 -or'
];

// These uploads retain failed component and receiving evidence; they do not admit
// skipping the actual file-component receiver or a conditional Windows lane.
function windowsFileRetentionProblems(files) {
	const steps = files
		.filter((entry) => entry.rel === WINDOWS_BOX)
		.flatMap((entry) => pipeline.jobsOfText(entry.text, entry.rel))
		.filter((job) => job.id === 'integration-ahk')
		.flatMap((job) => pipeline.steps(job.body));
	const problems = [];
	const receivers = steps.filter((step) => step.name === 'Receive managed Ollama file component');
	const script = receivers.length === 1 ? pipeline.runOf(receivers[0].body).join('\n') : '';
	// This closed receiver uses ordinary statements. Multiline comments/strings
	// cannot witness execution; reject their unsupported delimiters locally.
	const commands = /<#|#>|@["']|["']@/.test(script)
		? []
		: receivers.length === 1
			? logicalLines(receivers[0].body)
			: [];
	if (
		receivers.length !== 1 ||
		pipeline.stepField(receivers[0].body, 'if') !== WINDOWS_NATIVE_LOT ||
		!WINDOWS_FILE_RECEIVER_LINES.every((command) => commands.includes(command))
	)
		problems.push('managed Ollama file component receiver and both failing exits remain mandatory');
	for (const owner of WINDOWS_FILE_RETENTION) {
		const found = steps.filter((step) => step.name === owner.name);
		if (found.length !== 1) {
			problems.push(`${owner.name} must exist once in integration-ahk`);
			continue;
		}
		const expected =
			`      - name: ${owner.name}\n` +
			`        if: ${owner.condition}\n` +
			'        uses: actions/upload-artifact@v4\n' +
			'        with:\n' +
			`          name: ${owner.artifact}\n` +
			'          path: |\n' +
			owner.paths.map((item) => `            ${item}\n`).join('') +
			'          if-no-files-found: error';
		if (found[0].body.replace(/\n+$/, '') !== expected)
			problems.push(
				`${owner.name} must retain its exact condition, upload action, source-bound name and paths`
			);
	}
	return problems;
}

errors.push(...windowsFileRetentionProblems(pipeline.files()));
for (const owner of WINDOWS_FILE_RETENTION) {
	const head = `      - name: ${owner.name}\n`;
	for (const changed of ['', 'false', 'success()', '${{ always() && false }}'])
		mustCatch(
			`managed component retention condition ${owner.name}: ${changed || '(none)'}`,
			WINDOWS_BOX,
			head + `        if: ${owner.condition}\n`,
			head + (changed ? `        if: ${changed}\n` : ''),
			stepProblems
		);
	const actual = pipeline.step(pipeline.job('integration-ahk'), owner.name);
	for (const [description, from, to] of [
		['missing step', actual, ''],
		['renamed step', owner.name, 'Unowned managed component evidence'],
		['different action', 'actions/upload-artifact@v4', 'actions/upload-artifact@v3'],
		['missing evidence allowed', 'if-no-files-found: error', 'if-no-files-found: warn'],
		['unbound artifact', owner.artifact, 'unbound-component-evidence'],
		...owner.paths.map((item) => ['missing root', `            ${item}\n`, ''])
	])
		mustCatch(
			`${owner.name}: ${description}`,
			WINDOWS_BOX,
			actual,
			actual.replace(from, () => to),
			windowsFileRetentionProblems
		);
}
const componentHead = '      - name: Receive managed Ollama file component\n';
for (const condition of ['false', 'success()', 'inputs.release', "matrix.lot == 'Driver startup'"])
	mustCatch(
		`managed file component receiver runs only in its own lot: ${condition}`,
		WINDOWS_BOX,
		componentHead + `        if: ${WINDOWS_NATIVE_LOT}\n`,
		componentHead + `        if: ${condition}\n`,
		windowsFileRetentionProblems
	);
const componentBody = pipeline.step(
	pipeline.job('integration-ahk'),
	'Receive managed Ollama file component'
);
for (const command of [
	'test-managed-ollama-protocol.cjs" --windows-file-port',
	'tests/unit/ai/servers/test_ollama_install_files.ps1"',
	// The throw, not the stderr print that shares its condition.
	'if ($modelsExit -ne 0) { throw',
	'if ($nativeExit -ne 0 -or $stderr.Length -ne 0 -or',
	'tests/unit/ai/servers/test_ollama_managed_bootstrap.ps1"',
	'if ($bootstrapExit -ne 0 -or $bootstrapStderr.Length -ne 0 -or'
])
	mustCatch(
		`missing mandatory component receiver boundary: ${command}`,
		WINDOWS_BOX,
		componentBody,
		componentBody.replace(command, '# omitted boundary'),
		windowsFileRetentionProblems
	);

// A retained literal in a PowerShell comment is not an executed receiver.
for (const command of WINDOWS_FILE_RECEIVER_LINES)
	mustCatch(
		`commented mandatory component boundary: ${command}`,
		WINDOWS_BOX,
		componentBody,
		componentBody.replace(command, '# ' + command),
		windowsFileRetentionProblems
	);

// The Windows receiving scenarios ([PHYS-W] in TODO.md) run once, in the native
// lot, through their one runner, whose census names every case it requires.
const WINDOWS_RECEIVING_STEP = 'Receive the recovery and flow scenarios';
const WINDOWS_RECEIVING_RUNNER = './tools/test/run-windows-receiving-scenarios.ps1';
const WINDOWS_RECEIVING_SLUGS = [
	'phys-w-receiving-migration-tree',
	'phys-w-receiving-migration-acl',
	'phys-w-receiving-migration-journal',
	'phys-w-receiving-updater-swap',
	'phys-w-receiving-dpapi',
	'phys-w-receiving-widget-position',
	'phys-w-receiving-recycle-bin',
	'phys-w-receiving-selection-focus'
];
function windowsReceivingProblems(files) {
	const steps = files
		.filter((entry) => entry.rel === WINDOWS_BOX)
		.flatMap((entry) => pipeline.jobsOfText(entry.text, entry.rel))
		.filter((job) => job.id === 'integration-ahk')
		.flatMap((job) => pipeline.steps(job.body));
	const found = steps.filter((step) => step.name === WINDOWS_RECEIVING_STEP);
	const problems = [];
	if (
		found.length !== 1 ||
		pipeline.stepField(found[0].body, 'if') !== WINDOWS_NATIVE_LOT ||
		pipeline.stepField(found[0].body, 'shell') !== 'powershell' ||
		JSON.stringify(logicalLines(found[0].body)) !== JSON.stringify([WINDOWS_RECEIVING_RUNNER])
	)
		problems.push(
			`${WINDOWS_RECEIVING_STEP} must run ${WINDOWS_RECEIVING_RUNNER} once, in Windows PowerShell, in the native lot`
		);
	return problems;
}
errors.push(...windowsReceivingProblems(pipeline.files()));
{
	const receiver = pipeline.step(pipeline.job('integration-ahk'), WINDOWS_RECEIVING_STEP);
	for (const [description, from, to] of [
		['missing step', receiver, ''],
		['renamed step', WINDOWS_RECEIVING_STEP, 'Receive some scenarios'],
		[
			'other lot',
			`        if: ${WINDOWS_NATIVE_LOT}\n`,
			"        if: matrix.lot == 'Driver startup'\n"
		],
		['pwsh instead of Windows PowerShell', '        shell: powershell\n', '        shell: pwsh\n'],
		[
			'commented runner',
			`        run: ${WINDOWS_RECEIVING_RUNNER}`,
			`        run: '# ${WINDOWS_RECEIVING_RUNNER}'`
		],
		['extra filter', WINDOWS_RECEIVING_RUNNER, `${WINDOWS_RECEIVING_RUNNER} -Ahk none`]
	])
		mustCatch(
			`Windows receiving scenarios: ${description}`,
			WINDOWS_BOX,
			receiver,
			receiver.replace(from, () => to),
			windowsReceivingProblems
		);
	// Every audited scenario keeps at least one case in the runner's census, and
	// the census selects nothing else.
	const census = fs.readFileSync(
		path.join(__dirname, '..', '..', WINDOWS_RECEIVING_RUNNER),
		'utf8'
	);
	const block = census.match(/\$ExpectedNames = @\(\n([\s\S]*?)\n\)/);
	const names = block ? [...block[1].matchAll(/^ {4}'(.+)',?$/gm)].map((match) => match[1]) : [];
	if (names.length === 0)
		errors.push(`${WINDOWS_RECEIVING_RUNNER} must declare its census of receiving cases`);
	for (const name of names)
		if (!WINDOWS_RECEIVING_SLUGS.some((slug) => name.endsWith(`(${slug})`)))
			errors.push(`receiving case outside the audited scenarios: ${name}`);
	for (const slug of WINDOWS_RECEIVING_SLUGS)
		if (!names.some((name) => name.endsWith(`(${slug})`)))
			errors.push(`the receiving census has no case for ${slug}`);
}

// Multiline comments and literal here-string payloads are not active receivers.
for (const [opening, closing] of [
	['<#', '#>'],
	["$unused = @'", "'@"]
])
	mustCatch(
		'inactive multiline component receiver',
		WINDOWS_BOX,
		componentBody,
		componentBody.replace('        run: |\n', '        run: |\n          ' + opening + '\n') +
			'          ' +
			closing +
			'\n',
		windowsFileRetentionProblems
	);

// Source compilation belongs only to the checkout-install rows. A broader or
// omitted condition could run package acquisition for an archive-only subject.
for (const condition of [
	'',
	'false',
	'always()',
	"env.INSTALL_KIND == 'first'",
	"env.INSTALL_KIND == 'deb'"
]) {
	const head = '      - name: Verify source compiler and checkout\n';
	mustCatch(
		'source compiler condition ' + condition,
		LINUX_BOX,
		head + "        if: env.INSTALL_KIND == 'install'\n",
		head + (condition ? '        if: ' + condition + '\n' : ''),
		stepProblems
	);
}
mustCatch(
	'missing source compiler preparation',
	LINUX_BOX,
	'      - name: Verify source compiler and checkout\n',
	'      - name: Omitted source compiler preparation\n',
	stepProblems
);

// Raw failure logs are diagnostics, separate from success-only distro evidence.
for (const condition of [
	'',
	'false',
	'success()',
	'matrix.distro',
	'always()',
	'always() && matrix.distro',
	'${{ !cancelled() && matrix.group }}'
]) {
	const head = '      - name: Upload the native distro unit log\n';
	mustCatch(
		'distro native unit raw log condition ' + condition,
		LINUX_BOX,
		head +
			"        if: ${{ !cancelled() && matrix.distro && steps.unit-scope.outputs.run == 'true' }}\n",
		head + (condition ? '        if: ' + condition + '\n' : ''),
		stepProblems
	);
}
mustCatch(
	'missing native distro unit raw log upload',
	LINUX_BOX,
	'      - name: Upload the native distro unit log\n',
	'      - name: Omitted native distro unit raw log upload\n',
	stepProblems
);
// The assertion annotation belongs only to the original failed unit run.
// A skipped or renamed diagnostic must be observed by the normal wiring gate.
for (const condition of ['', 'success()', 'failure()', 'always()', 'false']) {
	const head = '      - name: Emit failed unit assertions from the unit log\n';
	mustCatch(
		'failed unit assertions condition ' + condition,
		LINUX_BOX,
		head +
			"        if: ${{ failure() && !cancelled() && steps.linux_unit.outcome == 'failure' }}\n",
		head + (condition ? '        if: ' + condition + '\n' : ''),
		stepProblems
	);
}
mustCatch(
	'missing failed unit assertions diagnostic',
	LINUX_BOX,
	'      - name: Emit failed unit assertions from the unit log\n',
	'      - name: Omitted failed unit assertions diagnostic\n',
	stepProblems
);
// Passive diagnostics never authorize a receiving gate or forgive its failure.
{
	const name = 'Retain passive security service logs after native receiving failure';
	const condition = macRole.condition(
		'managed-ollama-native',
		"${{ !cancelled() && failure() && (steps.managed-ollama-pac-receiving.outcome == 'failure' || steps.native_http_clock.outcome == 'failure' || steps.managed-ollama-model-receiving.outcome == 'failure') }}"
	);
	assert.equal(CONDITIONS.get(conditionKey(MACOS_BOX, 'e2e-hs', name)), condition);
	const realStep = pipeline.step(pipeline.job('e2e-hs'), name);
	const head = realStep.slice(0, realStep.indexOf('        if:'));
	const changedConditions = [
		'',
		'always()',
		'failure()',
		'success()',
		'false',
		condition.replace('!cancelled() && ', ''),
		condition.replace('failure() && ', '')
	];
	for (const identifier of [
		'managed-ollama-pac-receiving',
		'native_http_clock',
		'managed-ollama-model-receiving'
	]) {
		const clause = `steps.${identifier}.outcome == 'failure'`;
		changedConditions.push(condition.replace(clause, clause.replace("'failure'", "'success'")));
		changedConditions.push(condition.replace(clause, 'false'));
	}
	for (const changed of changedConditions)
		mustCatch(
			'passive Security observation condition ' + (changed || '(none)'),
			MACOS_BOX,
			head + `        if: ${condition}\n`,
			head + (changed ? `        if: ${changed}\n` : ''),
			stepProblems
		);
	mustCatch(
		'passive Security observation missing exact step',
		MACOS_BOX,
		head,
		'      - name: Unknown passive Security observation\n',
		stepProblems
	);
	for (const [rel, job] of [
		[MACOS_BOX, 'package-macos'],
		[MACOS_BOX, 'test-hs'],
		[WINDOWS_BOX, 'test-ahk'],
		[LINUX_BOX, 'test-linux']
	])
		assert.equal(CONDITIONS.has(conditionKey(rel, job, name)), false);
}

// Each new native evidence condition is exact, scoped to its job and source-owned step.
for (const [rel, job, name, condition] of MACOS_NATIVE_STEP_CONDITIONS) {
	const realStep = pipeline.step(pipeline.job(job), name);
	const head = realStep.slice(0, realStep.indexOf('        if:'));
	const from = head + `        if: ${condition}\n`;
	for (const changed of ['', 'false', 'success()']) {
		mustCatch(
			`${job} ${name}: replaced native evidence condition ${changed || '(none)'}`,
			rel,
			from,
			head + (changed ? `        if: ${changed}\n` : ''),
			stepProblems
		);
	}
	const scopedAcquisition =
		rel === MACOS_BOX &&
		job === 'e2e-ollama-build' &&
		name === 'Acquire and verify genuine pinned upstream inputs';
	mustCatch(
		`${job} ${name}: missing native evidence step`,
		rel,
		scopedAcquisition ? from : head,
		`      - name: Omitted ${name}\n` + (scopedAcquisition ? `        if: ${condition}\n` : ''),
		stepProblems
	);
}
// A narrowly admitted SDK condition must never migrate to another job or selector.
{
	const name = 'Observe the actual no-prompt SDK permission API independently';
	const key = conditionKey(MACOS_BOX, 'e2e-hs', name);
	assert.equal(CONDITIONS.get(key), macRole.condition('item36-native', '${{ !cancelled() }}'));
	for (const [rel, job, changed] of [
		[MACOS_BOX, 'package-macos', name],
		[MACOS_BOX, 'managed-ollama-native', name],
		[MACOS_BOX, 'item36-unknown', name],
		[WINDOWS_BOX, 'item36-native', name],
		[MACOS_BOX, 'item36-native', 'Unknown SDK observation']
	])
		assert.equal(CONDITIONS.has(conditionKey(rel, job, changed)), false);
	const head = `      - name: ${name}\n`;
	for (const changed of ['always()', 'failure()', '${{ !cancelled() && false }}'])
		mustCatch(
			`SDK observation replaced condition ${changed}`,
			MACOS_BOX,
			macConditionalPrefix(head),
			head + `        if: ${changed}\n`,
			stepProblems
		);
	mustCatch(
		'unknown SDK observation name',
		MACOS_BOX,
		head,
		'      - name: Unknown SDK observation\n',
		stepProblems
	);
	const filter =
		"--filter 'OwnedAutomationQueryWorkerTests.testActualNoPromptPermissionAPIOnlyPublishesRetiredMetadata'";
	for (const changed of [
		"--filter 'OwnedAutomationQueryWorkerTests'",
		"--filter '.*'",
		"--filter 'OwnedAutomationQueryWorkerTests.testConstructedPacket'",
		'--skip-build ' + filter
	])
		mustCatch(
			`SDK observation broadened or substituted selector ${changed}`,
			MACOS_BOX,
			filter,
			changed,
			stepProblems
		);
	const mac = pipeline.file(MACOS_BOX);
	const start = mac.indexOf(head);
	const end = mac.indexOf('      - name: Retain scoped item 36 native diagnostics\n', start);
	assert.ok(start > 0 && end > start);
	const step = mac.slice(start, end);
	const moved = mac
		.replace(step, '')
		.replace(
			'  e2e-hs:\n',
			'  unknown-sdk-job:\n    runs-on: macos-latest\n    steps:\n' + step + '\n  e2e-hs:\n'
		);
	const problems = stepProblems(
		pipeline
			.files()
			.map((entry) => (entry.rel === MACOS_BOX ? { rel: entry.rel, text: moved } : entry))
	);
	assert.ok(
		problems.some((problem) => problem.includes('unknown-sdk-job') && problem.includes(name))
	);
	assert.ok(problems.some((problem) => problem.includes('STEP_CONDITIONS lists ' + key)));
}

// Upload only closed receipts: the owned script corpus contains newline names,
// and recursively uploading its private fixture tree also exposes unnecessary data.
const NATIVE_INVENTORY_ARTIFACT = 'Retain native Hammerspoon provider inventory';
const NATIVE_INVENTORY_PATHS = [
	'${{ runner.temp }}/native-hs-program-providers/summary.json',
	'${{ runner.temp }}/native-hs-program-providers/*/receipt.json',
	'${{ runner.temp }}/native-hs-program-providers/*/physical-group.json',
	'${{ runner.temp }}/native-hs-program-providers/*/diagnostic-facts.json'
];

/** Rejects missing failure receipts and recursive private-fixture uploads. */
function nativeInventoryArtifactProblems(files) {
	const found = files
		.filter((entry) => entry.rel === MACOS_BOX)
		.flatMap((entry) => pipeline.jobsOfText(entry.text, entry.rel))
		.filter((job) => job.id === 'e2e-hs')
		.flatMap((job) => pipeline.steps(job.body))
		.filter((step) => step.name === NATIVE_INVENTORY_ARTIFACT);
	if (found.length !== 1) return ['native inventory artifact step must exist exactly once'];
	const body = found[0].body;
	const lines = body.split('\n');
	const pathAt = lines.indexOf('          path: |');
	const paths = [];
	if (pathAt >= 0) {
		for (const line of lines.slice(pathAt + 1)) {
			if (line.trim() === '') continue;
			if (!/^ {12}\S/.test(line)) break;
			paths.push(line.trim());
		}
	}
	const problems = [];
	if (JSON.stringify(paths) !== JSON.stringify(NATIVE_INVENTORY_PATHS))
		problems.push(
			'native inventory artifact must whitelist only summary and per-scenario closed receipts'
		);
	if (
		pipeline.stepField(body, 'if') !== macRole.condition('launcher-native', '${{ always() }}') ||
		pipeline.stepField(body, 'uses') !== 'actions/upload-artifact@v4' ||
		!/^ {10}if-no-files-found: error$/m.test(body)
	)
		problems.push(
			'native inventory failure evidence must upload with always() and fail on missing files'
		);
	return problems;
}

errors.push(...nativeInventoryArtifactProblems(pipeline.files()));
const nativeInventoryPathBlock =
	'          path: |\n' + NATIVE_INVENTORY_PATHS.map((item) => `            ${item}\n`).join('');
for (const replacement of [
	'          path: ${{ runner.temp }}/native-hs-program-providers\n',
	'          path: ${{ runner.temp }}/native-hs-program-providers/**\n',
	nativeInventoryPathBlock +
		'            ${{ runner.temp }}/native-hs-program-providers/*/configuration/**\n',
	...NATIVE_INVENTORY_PATHS.map((item) =>
		nativeInventoryPathBlock.replace(`            ${item}\n`, '')
	)
]) {
	mustCatch(
		'native inventory closed evidence whitelist',
		MACOS_BOX,
		nativeInventoryPathBlock,
		replacement,
		nativeInventoryArtifactProblems
	);
}
for (const replacement of ['', '          if-no-files-found: warn\n']) {
	mustCatch(
		'native inventory missing-file refusal',
		MACOS_BOX,
		nativeInventoryPathBlock + '          if-no-files-found: error\n',
		nativeInventoryPathBlock + replacement,
		nativeInventoryArtifactProblems
	);
}

const NATIVE_ACTION_PROBES = [
	{
		run: 'Observe native notification constructors',
		retain: 'Retain native notification constructor observations',
		folder: 'native-notification-constructors',
		commands: [
			'python3 -m unittest discover -s tools/diagnostics/native_notification_constructors -p test_receipt.py -v',
			'python3 tools/diagnostics/native_notification_constructors/run_native.py',
			'--source-root "$GITHUB_WORKSPACE"',
			'--source-sha "$GITHUB_SHA"',
			'--output "$RUNNER_TEMP/native-notification-constructors"',
			'--download'
		],
		files: [
			'receipt.json',
			'physical-group.json',
			'summary.json',
			'failure.json',
			'pending-retirement.json'
		]
	},
	{
		run: 'Observe native global application switcher',
		retain: 'Retain native global application switcher observations',
		folder: 'native-global-switcher',
		commands: [
			"python3 -m unittest discover -s tools/diagnostics/native_global_switcher -p 'test_*.py' -v",
			'brew install lua@5.4',
			'test -x "$global_switcher_lua54"',
			'python3 tools/diagnostics/native_global_switcher/run_owner_controls.py --lua "$global_switcher_lua54"',
			'python3 tools/diagnostics/native_global_switcher/run_ci_probe.py',
			'--source-root "$GITHUB_WORKSPACE"',
			'--output "$RUNNER_TEMP/native-global-switcher"',
			'2>&1 | env -u ERGOPTI_NATIVE_HS_METADATA_TOKEN tee "$RUNNER_TEMP/native-global-switcher-ci.log"'
		],
		files: ['report.json', 'native-result.json'],
		extraPaths: ['${{ runner.temp }}/native-global-switcher-ci.log']
	}
];

/** Keeps native action probes mandatory and their artifacts limited to receipts. */
function nativeActionProbeProblems(files) {
	const steps = files
		.filter((entry) => entry.rel === MACOS_BOX)
		.flatMap((entry) => pipeline.jobsOfText(entry.text, entry.rel))
		.filter((job) => job.id === 'e2e-hs')
		.flatMap((job) => pipeline.steps(job.body));
	const problems = [];
	for (const spec of NATIVE_ACTION_PROBES) {
		const runs = steps.filter((step) => step.name === spec.run);
		const artifacts = steps.filter((step) => step.name === spec.retain);
		if (runs.length !== 1 || artifacts.length !== 1) {
			problems.push(`${spec.run} needs exactly one execution and evidence step`);
			continue;
		}
		const body = runs[0].body;
		if (
			pipeline.stepField(body, 'if') !== macRole.condition('launcher-native', '${{ always() }}') ||
			pipeline.stepField(body, 'timeout-minutes') !== '5' ||
			!spec.commands.every((command) => (pipeline.runOf(body) ?? []).join('\n').includes(command))
		)
			problems.push(`${spec.run} must run its controls and exact native command independently`);
		const artifact = artifacts[0].body;
		const lines = artifact.split('\n');
		const at = lines.indexOf('          path: |');
		const paths = [];
		if (at >= 0) {
			for (const line of lines.slice(at + 1)) {
				if (!line.trim()) continue;
				if (!/^ {12}\S/.test(line)) break;
				paths.push(line.trim());
			}
		}
		const expected = spec.files.map((file) => '${{ runner.temp }}/' + spec.folder + '/' + file);
		expected.push(...(spec.extraPaths ?? []));
		if (
			JSON.stringify(paths) !== JSON.stringify(expected) ||
			pipeline.stepField(artifact, 'if') !==
				macRole.condition('launcher-native', '${{ always() }}') ||
			pipeline.stepField(artifact, 'uses') !== 'actions/upload-artifact@v4' ||
			!/^ {10}if-no-files-found: error$/m.test(artifact)
		)
			problems.push(`${spec.retain} must retain only closed receipts and refuse absent evidence`);
	}
	return problems;
}

errors.push(...nativeActionProbeProblems(pipeline.files()));
for (const spec of NATIVE_ACTION_PROBES) {
	const steps = pipeline
		.jobsOfText(pipeline.file(MACOS_BOX), MACOS_BOX)
		.filter((job) => job.id === 'e2e-hs')
		.flatMap((job) => pipeline.steps(job.body));
	const run = steps.find((step) => step.name === spec.run);
	const artifact = steps.find((step) => step.name === spec.retain);
	if (!run || !artifact) continue;
	for (const command of spec.commands) {
		mustCatch(
			`omitted native action command ${command}`,
			MACOS_BOX,
			run.body,
			run.body.replace(command, '# omitted native command'),
			nativeActionProbeProblems
		);
	}
	for (const file of spec.files) {
		const path = '            ${{ runner.temp }}/' + spec.folder + '/' + file + '\n';
		mustCatch(
			`omitted native action receipt ${file}`,
			MACOS_BOX,
			artifact.body,
			artifact.body.replace(path, ''),
			nativeActionProbeProblems
		);
	}
	mustCatch(
		'recursive native action fixture upload',
		MACOS_BOX,
		artifact.body,
		artifact.body.replace(
			'          path: |\n',
			'          path: |\n            ${{ runner.temp }}/' + spec.folder + '/**\n'
		),
		nativeActionProbeProblems
	);
	mustCatch(
		'native action missing-file refusal',
		MACOS_BOX,
		artifact.body,
		artifact.body.replace('if-no-files-found: error', 'if-no-files-found: warn'),
		nativeActionProbeProblems
	);
}

mustCatch(
	'global switcher log receiver must exclude the metadata credential',
	MACOS_BOX,
	'2>&1 | env -u ERGOPTI_NATIVE_HS_METADATA_TOKEN tee "$RUNNER_TEMP/native-global-switcher-ci.log"',
	'2>&1 | tee "$RUNNER_TEMP/native-global-switcher-ci.log"',
	nativeActionProbeProblems
);

for (const condition of ['', 'false', 'success()']) {
	const head =
		'      - name: Retain native captures, source, provisioning and retirement receipts\n';
	mustCatch(
		'canvas retained evidence condition ' + condition,
		MACOS_BOX,
		macConditionalPrefix(head),
		head + (condition ? '        if: ' + condition + '\n' : ''),
		stepProblems
	);
}
mustCatch(
	'missing mandatory native canvas evidence upload',
	MACOS_BOX,
	'      - name: Retain native captures, source, provisioning and retirement receipts\n',
	'      - name: Omitted native canvas evidence upload\n',
	stepProblems
);
mustCatch(
	'native canvas diagnostic failure swallowed after its continued command',
	MACOS_BOX,
	'          --output "$RUNNER_TEMP/tooltip-canvas-evidence"\n',
	'          --output "$RUNNER_TEMP/tooltip-canvas-evidence" || true\n',
	stepProblems
);

for (const [name, expected] of [
	['Install prerequisites for Run manual official runtime and model acceptance', MANUAL_RUNTIME_IF],
	['Run manual official runtime and model acceptance', MANUAL_RUNTIME_IF],
	['Upload manual runtime acceptance evidence', MANUAL_RUNTIME_EVIDENCE_IF]
]) {
	const head = `      - name: ${name}\n`;
	const from = head + `        if: ${expected}\n`;
	for (const changed of ['', 'false', NOT_CANCELLED, "${{ github.event_name == 'push' }}"]) {
		mustCatch(
			`manual runtime qualification condition changed: ${name}: ${changed || 'missing'}`,
			LINUX_BOX,
			from,
			head + (changed ? `        if: ${changed}\n` : ''),
			stepProblems
		);
	}
	mustCatch(
		`manual runtime qualification step omitted: ${name}`,
		LINUX_BOX,
		head,
		`      - name: Omitted ${name}\n`,
		stepProblems
	);
}
errors.push(...stepProblems(pipeline.files()));
for (const name of [
	'Run signed Hammerspoon program provider inventory',
	'Retain native Hammerspoon provider inventory',
	'Observe native notification constructors',
	'Retain native notification constructor observations',
	'Observe native global application switcher',
	'Retain native global application switcher observations',
	'Observe native Apple Shortcuts discovery',
	'Retain native Apple Shortcuts observation'
]) {
	const head = `      - name: ${name}\n`;
	for (const condition of ['', 'false', 'success()']) {
		mustCatch(
			`native provider ${name} condition ${condition}`,
			MACOS_BOX,
			macConditionalPrefix(head),
			head + (condition ? `        if: ${condition}\n` : ''),
			stepProblems
		);
	}
	mustCatch(
		`missing mandatory ${name}`,
		MACOS_BOX,
		head,
		'      - name: Omitted native provider step\n',
		stepProblems
	);
}
for (const condition of ['', 'false', 'success()']) {
	const head = '      - name: Retain archive diagnostic session\n';
	const from = macConditionalPrefix(head);
	mustCatch(
		'archive retained evidence condition ' + condition,
		MACOS_BOX,
		from,
		head + (condition ? '        if: ' + condition + '\n' : ''),
		stepProblems
	);
}
mustCatch(
	'missing mandatory archive evidence upload',
	MACOS_BOX,
	'      - name: Retain archive diagnostic session\n',
	'      - name: Omitted archive evidence upload\n',
	stepProblems
);

for (const condition of ['', 'false', 'success()']) {
	const head = '      - name: Retain closed TIS diagnostic session\n';
	const from = macConditionalPrefix(head);
	mustCatch(
		'TIS retained evidence condition ' + condition,
		MACOS_BOX,
		from,
		head + (condition ? '        if: ' + condition + '\n' : ''),
		stepProblems
	);
}
mustCatch(
	'missing mandatory TIS evidence upload',
	MACOS_BOX,
	'      - name: Retain closed TIS diagnostic session\n',
	'      - name: Omitted TIS evidence upload\n',
	stepProblems
);
for (const condition of ['false', "env.INSTALL_KIND == 'deb'"]) {
	mustCatch(
		`an AppImage launch routed through ${condition}`,
		LINUX_BOX,
		"      - name: Launch it\n        if: env.INSTALL_KIND == 'appimage'\n",
		`      - name: Launch it\n        if: ${condition}\n`,
		stepProblems
	);
}
for (const [what, rel, from, to] of [
	[
		'if: false on the Swift XCTest step',
		MACOS_BOX,
		'      - name: Run Swift launcher tests on macOS 26\n',
		'      - name: Run Swift launcher tests on macOS 26\n        if: false\n'
	],
	[
		'a `- if: false` step head on the Hammerspoon suite',
		MACOS_BOX,
		'      - name: Run unit + meta tests\n',
		'      - if: false\n        name: Run unit + meta tests\n'
	],
	[
		'if: false on the Windows exe smoke',
		WINDOWS_BOX,
		'      - name: Smoke test compiled Ergoptia.exe (crash-on-launch guard)\n',
		'      - name: Smoke test compiled Ergoptia.exe (crash-on-launch guard)\n        if: false\n'
	],
	[
		'a harness condition outside test-linux',
		LINUX_BOX,
		'      - name: Build the Flatpak\n',
		`      - name: Build the Flatpak\n        if: ${NOT_CANCELLED}\n`
	],
	[
		'if: false on a test-linux harness',
		LINUX_BOX,
		`      - name: Round-trip real events through the kernel\n        if: ${linuxRow('Round-trip real events through the kernel', NOT_CANCELLED)}\n`,
		'      - name: Round-trip real events through the kernel\n        if: false\n'
	],
	[
		'a Linux harness moved to every matrix row',
		LINUX_BOX,
		`      - name: Round-trip real events through the kernel\n        if: ${linuxRow('Round-trip real events through the kernel', NOT_CANCELLED)}\n`,
		`      - name: Round-trip real events through the kernel\n        if: ${NOT_CANCELLED}\n`
	],
	[
		'a Linux harness moved to another matrix row',
		LINUX_BOX,
		`      - name: Round-trip real events through the kernel\n        if: ${linuxRow('Round-trip real events through the kernel', NOT_CANCELLED)}\n`,
		"      - name: Round-trip real events through the kernel\n        if: ${{ !cancelled() && matrix.shard == 'updater' }}\n"
	],
	[
		'if: false on the Linux evidence verdict',
		LINUX_BOX,
		'      - name: Assert all mandatory subjects ran and passed\n',
		'      - name: Assert all mandatory subjects ran and passed\n        if: false\n'
	],
	[
		'`|| true` after the Hammerspoon harness',
		MACOS_BOX,
		'run: lua5.4 tests/e2e/run_e2e.lua\n',
		'run: lua5.4 tests/e2e/run_e2e.lua || true\n'
	],
	[
		'`|| true` after the Linux unit suite',
		LINUX_BOX,
		'-- luajit tests/run.lua --module="$LINUX_UNIT_GROUP" 2>&1 | tee',
		'-- luajit tests/run.lua --module="$LINUX_UNIT_GROUP" || true 2>&1 | tee'
	],
	[
		'`|| true` after the continued evidence verdict',
		LINUX_BOX,
		'              --sha "$GITHUB_SHA"\n          echo "Linux mandatory evidence verified;',
		'              --sha "$GITHUB_SHA" || true\n          echo "Linux mandatory evidence verified;'
	],
	[
		'a `| tee` left without pipefail',
		LINUX_BOX,
		'          set -euo pipefail\n          luajit tests/e2e/run_e2e.lua | tee',
		'          luajit tests/e2e/run_e2e.lua | tee'
	]
]) {
	mustCatch(what, rel, from, to, stepProblems);
}

// =========================================
// =========================================
// ======= 7/ The Release Job ==============
// =========================================
// =========================================

const releaseSteps = pipeline.steps(pipeline.job('release'));
const indexOf = (name) => releaseSteps.findIndex((candidate) => candidate.name === name);
const releaseOrder = RELEASE_ORDER.map(indexOf);
if (releaseOrder.some((at, index) => at < 0 || (index > 0 && at <= releaseOrder[index - 1]))) {
	errors.push(
		`release must run ${RELEASE_ORDER.join(' < ')}; got: ${releaseSteps.map((candidate) => candidate.name).join(' | ')}`
	);
}
const preflightAt = indexOf(PREFLIGHT);
const firstEffectAt = releaseSteps.findIndex((candidate) =>
	SIDE_EFFECT.test(codeOf(candidate.body))
);
if (firstEffectAt < 0 || releaseSteps[firstEffectAt].name !== 'Create git tag') {
	errors.push(
		'the first release step that writes to GitHub must be "Create git tag"; re-derive the side-effect scan'
	);
} else if (!(preflightAt >= 0 && preflightAt < firstEffectAt)) {
	errors.push(
		`"${PREFLIGHT}" must run before "${releaseSteps[firstEffectAt].name}", the first side effect`
	);
}
if (preflightAt >= 0) {
	const preflight = releaseSteps[preflightAt].body;
	for (const key of ['if', 'continue-on-error']) {
		if (pipeline.stepField(preflight, key) !== null)
			errors.push(`"${PREFLIGHT}" must not set ${key}`);
	}
	for (const token of [
		'set -euo pipefail',
		'_Ergoptia.app.zip.sig',
		'"appcast-${CHANNEL}.xml"',
		'taken=$(git ls-remote --tags origin "refs/tags/$TAG" "refs/tags/$TAG^{}")',
		'if [ "$tagged" = "$RELEASE_SHA" ]; then'
	]) {
		if (!preflight.includes(token)) errors.push(`"${PREFLIGHT}" is missing ${token}`);
	}
	if (/ls-remote[^\n]*\|/.test(codeOf(preflight))) {
		errors.push(
			`"${PREFLIGHT}" must capture ls-remote before testing it: piped, a network error reads as "tag free"`
		);
	}
}

// N5: under pipefail, `git ls-remote ... | grep -q` read a failing ls-remote as
// "tag free" and planned a release; the listing is captured first.
const planMeta = attempt(() => pipeline.step(plan, 'Compute tag and version'));
if (planMeta !== null) {
	if (
		!planMeta.includes('taken=$(git ls-remote --tags origin "refs/tags/$tag")') ||
		!planMeta.includes('if [ -n "$taken" ]; then')
	) {
		errors.push(
			'plan must capture `git ls-remote --tags origin "refs/tags/$tag"` into taken and test it'
		);
	}
	if (/ls-remote[^\n]*\|/.test(codeOf(planMeta))) {
		errors.push('plan must not pipe ls-remote: under pipefail a network error reads as "tag free"');
	}
}

// Each assets-* upload fails when a file is missing, and keeps what release
// publishes long enough for a re-run.
const retained = new Map();
for (const entry of pipeline.files()) {
	for (const candidate of pipeline.jobs(entry.rel)) {
		for (const found of pipeline.steps(candidate.body)) {
			if (!/^actions\/upload-artifact@/.test(pipeline.stepField(found.body, 'uses') ?? ''))
				continue;
			const name = /^ {10}name: (assets-\S+)$/m.exec(found.body)?.[1];
			if (!name) continue;
			if (isRetainedQualification(entry, candidate, found)) continue;
			retained.set(name, /^ {10}retention-days: (.+)$/m.exec(found.body)?.[1] ?? null);
			if (!/^ {10}if-no-files-found: error$/m.test(found.body)) {
				errors.push(
					`the ${name} upload must set if-no-files-found: error, so a missing file fails its box`
				);
			}
		}
	}
}
for (const [name, days] of ASSET_RETENTION) {
	if (retained.get(name) !== days) {
		errors.push(`the ${name} upload must keep retention-days: ${days}, got: ${retained.get(name)}`);
	}
}
// release attaches every file under release-assets: all assets-* artifacts,
// merged into that one folder, where the preflight looks for each file.
const download = releaseSteps.find(
	(candidate) => candidate.name === 'Download all build artifacts'
);
for (const line of [
	'          pattern: assets-*',
	'          path: release-assets',
	'          merge-multiple: true'
]) {
	if (!download || !download.body.split('\n').includes(line)) {
		errors.push(`"Download all build artifacts" must set ${line.trim()}`);
	}
}

/** Exercise the real workflow fields; unknown source reads must never inherit admission. */
function assertLotTransportControls() {
	let count = 0;
	for (const [rel, producer, consumer, matrix, metadata] of [
		[COMMON_BOX, null, 'shared-validation', 'matrix', 'metadata'],
		[COMMON_BOX, null, 'common-integration', 'integration_matrix', 'metadata'],
		[COMMON_BOX, 'common-e2e', 'common-build', 'site_matrix', 'site_metadata'],
		[COMMON_BOX, 'common-build', 'common-site-a11y', 'site_a11y_matrix', 'site_metadata'],
		[COMMON_BOX, 'common-build', 'common-testbuild', 'site_matrix', 'site_metadata'],
		[MACOS_BOX, 'integration-hs', 'e2e-hs', 'e2e_matrix', 'e2e_metadata'],
		[MACOS_BOX, 'package-macos', 'launch', 'testbuild_matrix', 'testbuild_metadata'],
		[LINUX_BOX, 'package-linux', 'install-linux', 'install_matrix', 'install_metadata']
	]) {
		const source = pipeline.file(rel);
		const job = pipeline.jobsOfText(source, rel).find((item) => item.id === consumer);
		assert.ok(job, 'Actual human-lot consumer exists');
		const matrixLine =
			producer === null
				? '      matrix: ${{ fromJSON(inputs.common_plan).' + matrix + ' }}\n'
				: '      matrix: ${{ fromJSON(needs.' + producer + '.outputs.' + matrix + ') }}\n';
		const metadataRef =
			producer === null ? 'inputs.common_plan' : 'needs.' + producer + '.outputs.' + metadata;
		const metadataLine = job.body.split('\n').find((line) => line.includes(metadataRef));
		assert.ok(metadataLine, 'Actual metadata owner read exists');
		const [stepsLine] = /^ {4}steps:[^\n]*\n/m.exec(job.body);
		for (const [label, before, after] of [
			['missing matrix', matrixLine, ''],
			[
				'foreign matrix producer',
				matrixLine,
				producer === null
					? matrixLine.replace('inputs.common_plan', 'inputs.foreign')
					: matrixLine.replace(producer, 'foreign')
			],
			[
				'foreign matrix key',
				matrixLine,
				producer === null
					? matrixLine.replace(').' + matrix, ').foreign')
					: matrixLine.replace('.outputs.' + matrix, '.outputs.foreign')
			],
			[
				'foreign metadata producer',
				metadataLine,
				metadataLine.replace(metadataRef, 'needs.foreign.outputs.' + metadata)
			],
			[
				'foreign metadata key',
				metadataLine,
				metadataLine.replace(metadataRef, 'needs.' + producer + '.outputs.foreign')
			],
			[
				'unknown lot selector',
				metadataLine,
				metadataLine.includes('[matrix.lot]')
					? metadataLine.replace('[matrix.lot]', '[matrix.foreign]')
					: metadataLine.replace(metadataRef, metadataRef + '-foreign')
			],
			[
				'extra script reader',
				stepsLine,
				stepsLine +
					'      - name: Foreign metadata reader\n        run: echo "${{ ' +
					metadataRef +
					' }}"\n'
			]
		]) {
			assert.equal(job.body.split(before).length, 2, label + ' has exactly one real consumer seam');
			const altered = source.replace(job.body, job.body.replace(before, after));
			assert.notEqual(altered, source);
			const files = pipeline
				.files()
				.map((entry) => (entry.rel === rel ? { ...entry, text: altered } : entry));
			assert.ok(planReferenceProblems(files).length > 0, consumer + ': ' + label);
			count++;
		}
	}
	const common = pipeline.file(COMMON_BOX);
	const formatter = pipeline.step(pipeline.job('shared-validation'), COMMON_FORMAT_CHECKS[0][0]);
	for (const [label, changed] of [
		['missing mandatory TOML', ''],
		['duplicate mandatory TOML', formatter + '\n' + formatter],
		[
			'forgiven mandatory TOML',
			formatter.replace('        if:', '        continue-on-error: true\n        if:')
		],
		['JS-only TOML row', formatter.replace("'hotstrings-format'", "'js'")]
	]) {
		const files = pipeline
			.files()
			.map((entry) =>
				entry.rel === COMMON_BOX ? { ...entry, text: common.replace(formatter, changed) } : entry
			);
		assert.ok(rootProblems(files).length > 0, label);
		count++;
	}
	for (const owner of LUA_TIMING_RETENTION) {
		const source = pipeline.file(owner.file);
		const uploader = pipeline.step(pipeline.job(owner.job), owner.step);
		for (const changed of [
			uploader.replace(owner.path, '${{ runner.temp }}/foreign.json'),
			uploader.replace('if: ' + owner.condition, 'if: always()')
		]) {
			assert.notEqual(changed, uploader);
			const files = pipeline
				.files()
				.map((entry) =>
					entry.rel === owner.file ? { ...entry, text: source.replace(uploader, changed) } : entry
				);
			assert.ok(
				namingProblems(files).some((problem) => problem.includes(owner.step)),
				'Timing names cannot authorize altered evidence'
			);
			count++;
		}
	}
	assert.equal(count, 64, 'Closed human-lot and mandatory-format source refusal census');
	return count;
}
assertLotTransportControls();

/** Returns the one name a lane job may carry, or null when it may carry none. */
function laneJobName(candidate) {
	const owner = LANE_JOB_NAMES[candidate.id];
	if (!owner) return null;
	const [stage, subject] = owner;
	const matrix = /^ {6}matrix:/m.test(candidate.body);
	if (matrix !== (subject === null)) return null;
	return subject === null ? STAGE_NAMES[stage] : `${STAGE_NAMES[stage]} (${subject})`;
}

/** Checks the names GitHub renders after flattening all four workflows. */
function namingProblems(files) {
	const problems = [];
	const admittedTiming = luaTimingRetentionProblems(files).length === 0;
	for (const entry of files) {
		for (const candidate of pipeline.jobsOfText(entry.text, entry.rel)) {
			const name = (pipeline.field(candidate.body, 'name') ?? '').replace(/^(['"])(.*)\1$/, '$2');
			const caller = pipeline.field(candidate.body, 'uses') !== null;
			const valid =
				entry.rel === ENTRY && isBeside(candidate.id)
					? BESIDE[candidate.id].name === name
					: entry.rel === ENTRY
						? caller
							? {
									core: 'Common',
									macos: 'macOS',
									windows: 'Windows',
									linux: 'Linux',
									[PUBLICATION]: 'Release'
								}[candidate.id] === name
							: {
									'prepare-common': 'Check formatting and plan shared tests',
									'windows-load': 'Load the Windows driver (Wine)',
									validate: 'Release plan'
								}[candidate.id] === name
						: entry.rel === RELEASE_BOX
							? releaseJobsContract.RELEASE_JOB_NAMES[candidate.id] === name
							: entry.rel === UPDATE_PROOF_BOX
								? releaseJobsContract.UPDATE_PROOF_JOB_NAMES[candidate.id] === name
								: !name.includes('${{') && !name.includes(' / ') && laneJobName(candidate) === name;
			if (!valid)
				problems.push(`${entry.rel} job ${candidate.id} has an invalid display name: ${name}`);
			for (const found of pipeline.steps(candidate.body)) {
				if (found.name && !/^[A-Z]/.test(found.name)) {
					problems.push(`${entry.rel} job ${candidate.id} has a lowercase step: ${found.name}`);
				}
				if (
					entry.rel !== ENTRY &&
					entry.rel !== RELEASE_BOX &&
					// A macOS version ("macOS 26") states the cell's OS release, not the lane zone.
					/\b(?:macOS(?! \d)|Linux|Windows(?! Defender))\b/.test(found.name) &&
					!isRetainedQualification(entry, candidate, found) &&
					!(
						admittedTiming &&
						LUA_TIMING_RETENTION.some(
							(owner) =>
								owner.file === entry.rel && owner.job === candidate.id && owner.step === found.name
						)
					)
				) {
					problems.push(
						`${entry.rel} job ${candidate.id} repeats its zone in a step: ${found.name}`
					);
				}
			}
		}
	}
	return problems;
}

for (const owner of scoped.contract.retained_steps) {
	const entry = { rel: owner.file },
		candidate = { id: owner.job };
	assert.equal(
		isRetainedQualification(entry, candidate, { name: owner.name, body: owner.body }),
		true
	);
	for (const [before, after] of [
		['uses: actions/upload-artifact@v4', 'uses: unrelated/uploader@v4'],
		['path:', 'unrelated_path:'],
		['if-no-files-found:', 'continue-on-error: true\n          if-no-files-found:']
	]) {
		const body = owner.body.replace(before, after);
		assert.notEqual(body, owner.body);
		assert.throws(() => isRetainedQualification(entry, candidate, { name: owner.name, body }));
	}
	assert.equal(
		isRetainedQualification(entry, candidate, { name: owner.name + ' unknown', body: owner.body }),
		false
	);
}
for (const [before, after] of [
	['--publication-select', '--unknown-select'],
	['ERGOPTI_DEV_RELEASE_TAG: ${{ steps.meta.outputs.tag }}', 'ERGOPTI_DEV_RELEASE_TAG: fixed'],
	[
		'ERGOPTI_DEV_RELEASE_VERSION: ${{ steps.meta.outputs.version }}',
		'ERGOPTI_DEV_RELEASE_VERSION: fixed'
	]
])
	mustCatch('qualification owner ' + before, ENTRY, before, after, rootProblems);
errors.push(...namingProblems(pipeline.files()));
for (const [what, rel, from, to] of [
	['an incorrect Common caller name', ENTRY, "name: 'Common'", "name: 'Linux'"],
	[
		'an incorrect Common matrix name',
		COMMON_BOX,
		"name: 'Unit tests'",
		"name: '${{ matrix.unknown }}'"
	],
	[
		'a matrix display name on an unknown Common job',
		COMMON_BOX,
		'  shared-validation:\n',
		'  unknown-validation:\n'
	],
	['an unqualified root name', ENTRY, "name: 'Release plan'", "name: 'Validate'"],
	['a doubled Release prefix', RELEASE_BOX, "name: 'Publish'", "name: 'Release / Publish'"],
	['an incorrect Release caller name', ENTRY, "name: 'Release'", "name: 'Publish'"],
	['a lowercase lane job', WINDOWS_BOX, "name: 'Unit tests'", "name: 'unit tests'"],
	[
		'a repeated lane prefix',
		MACOS_BOX,
		'  package-macos:\n    name: Build (Ergoptia.app, macOS 26)\n',
		"  package-macos:\n    name: 'macOS / Build (Ergoptia.app, macOS 26)'\n"
	],
	[
		'a matrix job named by an expression, shown as its raw id in the graph',
		LINUX_BOX,
		"  test-linux:\n    name: 'Unit tests'\n",
		"  test-linux:\n    name: 'Unit tests ${{ matrix.group }}'\n"
	],
	[
		'a matrix row named for its lot alone',
		MACOS_BOX,
		'  test-hs:\n    name: Unit tests\n',
		"  test-hs:\n    name: '${{ matrix.lot }}'\n"
	],
	[
		'a single job that names only its stage',
		WINDOWS_BOX,
		"    name: 'E2E tests (Engine E2E corpus)'\n",
		"    name: 'E2E tests'\n"
	],
	[
		'a single job with a third name level',
		LINUX_BOX,
		"    name: 'Verdict (All mandatory results)'\n",
		"    name: 'Verdict / All mandatory results'\n"
	],
	[
		'a matrix job that names a subject GitHub would repeat',
		COMMON_BOX,
		"    name: 'Build'\n",
		"    name: 'Build (Production site)'\n"
	],
	['a lowercase step', WINDOWS_BOX, 'name: Run AHK test suite', 'name: run AHK test suite'],
	['an extra root separator', ENTRY, "name: 'Release plan'", "name: 'Validate / Checks / Plan'"],
	[
		'a repeated step zone',
		LINUX_BOX,
		'name: Run the driver unit test suite',
		'name: Run Linux driver unit test suite'
	]
]) {
	mustCatch(what, rel, from, to, namingProblems);
}

/** Keeps the approved root group as the pipeline's only concurrency owner. */
function concurrencyProblems(files) {
	const problems = [];
	const expected =
		"group: ci-${{ github.ref }}-${{ github.event_name == 'workflow_dispatch' && github.run_id || github.ref == 'refs/heads/dev' && github.run_attempt > 1 && format('rerun-{0}', github.run_id) || 'automatic' }}\n" +
		"  cancel-in-progress: ${{ github.event_name != 'push' || (github.ref != 'refs/heads/dev' && github.ref != 'refs/heads/main') }}";
	for (const entry of files) {
		const text = codeOf(entry.text);
		// Top-level keys and job fields have fixed columns. Text inside run: |
		// remains more deeply indented and must never acquire YAML ownership.
		const roots = [...text.matchAll(/^(?:concurrency|'concurrency'|"concurrency")[ \t]*:/gm)];
		if (entry.rel === ENTRY) {
			const header = text.split('\njobs:')[0];
			const blocks = [...header.matchAll(/^concurrency:\n((?: {2}[^\n]*\n|[ \t]*\n)*)/gm)];
			if (roots.length !== 1 || blocks.length !== 1 || blocks[0][1].trim() !== expected)
				problems.push(
					'manual CI must have one unique run group; dev and main pushes must finish while other automatic runs supersede'
				);
		} else if (roots.length !== 0) {
			problems.push(`${entry.rel}: a called workflow must not add its own concurrency group`);
		}
		for (const job of pipeline.jobsOfText(entry.text, entry.rel)) {
			if (/^ {4}(?:concurrency|'concurrency'|"concurrency")[ \t]*:/m.test(codeOf(job.body)))
				problems.push(
					`${entry.rel} job ${job.id}: a job must not add a concurrency group that cancels an independent manual run`
				);
		}
	}
	return problems;
}

// A caller or called lane can otherwise cancel one OS of an independent run.
for (const [what, rel, from, to] of [
	[
		'Windows caller concurrency collision',
		ENTRY,
		"  windows:\n    name: 'Windows'",
		"  windows:\n    concurrency:\n      group: ci-windows-${{ github.ref }}\n      cancel-in-progress: true\n    name: 'Windows'"
	],
	[
		'called macOS workflow concurrency collision',
		MACOS_BOX,
		'jobs:\n',
		'concurrency:\n  group: ci-macos-${{ github.ref }}\n  cancel-in-progress: true\n\njobs:\n'
	],
	[
		'called Linux job concurrency collision',
		LINUX_BOX,
		'  linux-ok:\n',
		'  linux-ok:\n    concurrency:\n      group: ci-linux-${{ github.ref }}\n      cancel-in-progress: true\n'
	],
	[
		'quoted caller concurrency collision',
		ENTRY,
		"  windows:\n    name: 'Windows'",
		"  windows:\n    'concurrency':\n      group: ci-windows-${{ github.ref }}\n      cancel-in-progress: true\n    name: 'Windows'"
	]
]) {
	mustCatch(what, rel, from, to, concurrencyProblems);
}

const rootConcurrencyBlock = pipeline
	.file(ENTRY)
	.match(/^concurrency:\n(?: {2}[^\n]*\n|[ \t]*\n)*/m)?.[0];
if (rootConcurrencyBlock === undefined) {
	errors.push(
		'the approved root concurrency block is missing; self-check fixtures have no source owner'
	);
} else {
	mustCatch('missing root concurrency', ENTRY, rootConcurrencyBlock, '', concurrencyProblems);
	mustCatch(
		'duplicate root concurrency',
		ENTRY,
		rootConcurrencyBlock,
		rootConcurrencyBlock + rootConcurrencyBlock,
		concurrencyProblems
	);
}

// A shell body may legitimately print or write this text. Scan YAML fields,
// rather than interpreting a script's embedded content as another group.
const concurrencyScriptAnchor = '      - name: Install Lua 5.4 + luarocks\n        run: |\n';
const concurrencyScriptSource = pipeline.file(MACOS_BOX);
// The unit cells own the anchor; the Integration cell installs the same runtime.
const concurrencyScriptJob = pipeline
	.jobsOfText(concurrencyScriptSource, MACOS_BOX)
	.find((job) => job.id === 'test-hs').body;
if (concurrencyScriptJob.split(concurrencyScriptAnchor).length - 1 !== 1) {
	errors.push('the actual macOS run block must uniquely own the script-text concurrency fixture');
} else {
	const scriptFixture = pipeline.files().map((entry) =>
		entry.rel === MACOS_BOX
			? {
					rel: entry.rel,
					text: entry.text.replace(concurrencyScriptJob, () =>
						concurrencyScriptJob.replace(
							concurrencyScriptAnchor,
							concurrencyScriptAnchor +
								'          concurrency:\n            group: literal-script-content\n            cancel-in-progress: true\n'
						)
					)
				}
			: entry
	);
	if (concurrencyProblems(scriptFixture).length !== 0)
		errors.push('a run block containing concurrency text must not be scanned as a YAML group');
}

errors.push(...concurrencyProblems(pipeline.files()));
for (const [what, from, to] of [
	[
		'manual branch collision',
		"-${{ github.event_name == 'workflow_dispatch' && github.run_id || github.ref == 'refs/heads/dev' && github.run_attempt > 1 && format('rerun-{0}', github.run_id) || 'automatic' }}",
		''
	],
	['manual duplicate-SHA collision', '&& github.run_id', '&& github.sha'],
	['automatic runs never supersede', "|| 'automatic'", '|| github.run_id'],
	[
		'dev release starvation restored',
		"cancel-in-progress: ${{ github.event_name != 'push' || (github.ref != 'refs/heads/dev' && github.ref != 'refs/heads/main') }}",
		'cancel-in-progress: true'
	],
	[
		'main release cancellation restored',
		"(github.ref != 'refs/heads/dev' && github.ref != 'refs/heads/main')",
		"github.ref != 'refs/heads/dev'"
	],
	[
		'other automatic cancellation disabled',
		"cancel-in-progress: ${{ github.event_name != 'push' || (github.ref != 'refs/heads/dev' && github.ref != 'refs/heads/main') }}",
		'cancel-in-progress: false'
	]
]) {
	mustCatch(what, ENTRY, from, to, concurrencyProblems);
}

// Evaluate the real GitHub expression, rather than trusting the pinned spelling.
const cancellationLine = rootConcurrencyBlock?.match(/^ {2}cancel-in-progress: (.+)$/m)?.[1];
function cancellationFor(value, github) {
	if (value === 'true' || value === 'false') return value === 'true';
	const expression = /^\$\{\{\s*(.*?)\s*\}\}$/.exec(value ?? '')?.[1];
	if (expression === undefined) throw new Error('The cancellation expression is unavailable.');
	// The bound only stops a runaway expression: 100 ms failed 1 + 1 on a loaded host.
	const result = require('node:vm').runInNewContext(expression, { github }, BOUND);
	if (typeof result !== 'boolean') throw new Error('Cancellation must be a Boolean.');
	return result;
}
for (const [ref, event_name, expected] of [
	['refs/heads/dev', 'push', false],
	['refs/heads/main', 'push', false],
	['refs/heads/feature', 'push', true],
	['refs/pull/18/merge', 'pull_request', true],
	['refs/heads/dev', 'pull_request', true],
	['refs/heads/dev', 'workflow_dispatch', true],
	['refs/heads/main', 'workflow_dispatch', true]
]) {
	if (cancellationFor(cancellationLine, { ref, event_name }) !== expected) {
		errors.push(`the actual cancellation policy is wrong for ${ref} ${event_name}`);
	}
}
if (cancellationFor('true', { ref: 'refs/heads/dev', event_name: 'push' }) === false) {
	errors.push('the original unconditional cancellation must fail the dev-release control');
}

// The screen reader walks take over an hour and used more machine time than any
// other workflow beside every push (2026-12-24): a complete run makes them, whole.
{
	const readers = YAML.parse(
		fs.readFileSync(path.join(__dirname, '../../.github/workflows/accessibility.yml'), 'utf8'),
		{ uniqueKeys: true }
	);
	if (Object.keys(readers.on).join() !== 'workflow_call,workflow_dispatch')
		errors.push('a screen reader walk must start from a complete run or by hand only');
	for (const id of ['dry', 'nvda', 'voiceover', 'orca'])
		if (!readers.jobs[id] || readers.jobs[id].if !== undefined)
			errors.push(`the ${id} screen reader walk must run in every complete run`);
	const complete = YAML.parse(
		fs.readFileSync(path.join(__dirname, '../../.github/workflows/ci-complete.yml'), 'utf8')
	).jobs;
	if (complete.readers?.uses !== './.github/workflows/accessibility.yml' || complete.readers.if)
		errors.push('a complete run must walk every page with the real screen readers');
}

/** Requires real reporter subprocess regressions on each native host before product units. */
function reporterLifecycleProblems(files) {
	const problems = [];
	for (const [rel, id, host, product, shell] of [
		[WINDOWS_BOX, 'test-ahk', 'windows-', 'Run AHK test suite', 'pwsh'],
		[MACOS_BOX, 'e2e-hs', 'macos-', 'Run Swift launcher tests on macOS 26', null]
	]) {
		const entry = files.find((candidate) => candidate.rel === rel);
		const job =
			entry && pipeline.jobsOfText(entry.text, rel).find((candidate) => candidate.id === id);
		// The Mac reporter runs in the launcher cell, whose host the stage plan owns.
		const runner =
			rel === MACOS_BOX
				? MAC_REPORTER_CELLS.length === 1 && MAC_REPORTER_CELLS[0].runner
				: job && pipeline.field(job.body, 'runs-on');
		if (!job || !(runner || '').startsWith(host)) {
			problems.push(`${rel} ${id} must qualify the reporter on its actual native host`);
			continue;
		}
		// The shared admission and the launcher role; every other E2E role keeps its own steps.
		const steps = pipeline.steps(job.body).filter((step) => {
			const predicate = pipeline.stepField(step.body, 'if') ?? '';
			return (
				rel !== MACOS_BOX ||
				!predicate.includes('env.MACOS_STAGE_ROLE ==') ||
				predicate.includes(MAC_REPORTER_ROLE)
			);
		});
		const matches = steps.filter((candidate) => candidate.name === REPORTER_STEP);
		const nodes = steps.filter(
			(candidate) => pipeline.stepField(candidate.body, 'uses') === 'actions/setup-node@v4'
		);
		const node = nodes[0];
		const unit = steps.findIndex((candidate) => candidate.name === product);
		const report = steps.findIndex((candidate) => candidate.name === REPORTER_STEP);
		if (
			matches.length !== 1 ||
			nodes.length !== 1 ||
			unit < 0 ||
			report <= steps.indexOf(node) ||
			report >= unit
		) {
			problems.push(
				`${rel} ${id} must run exactly one reporter self-test after Node and before product units`
			);
			continue;
		}
		const condition = rel === MACOS_BOX ? macRole.condition('launcher-native') : null;
		if (rel === MACOS_BOX) {
			const admissions = steps.filter(
				(step) => pipeline.stepField(step.body, 'id') === 'stage-admission'
			);
			const downloads = steps.filter((step) => step.name === 'Download exact prior stage receipts');
			const admission = admissions[0],
				download = downloads[0];
			const admissionAt = steps.indexOf(admission),
				downloadAt = steps.indexOf(download);
			if (
				JSON.stringify(pipeline.needsOf(job.body)) !==
					JSON.stringify(['integration-hs', 'e2e-ollama-build']) ||
				pipeline.field(job.body, 'if') !== macRole.E2E_CONDITION ||
				pipeline.field(job.body, 'continue-on-error') !== null ||
				admissions.length !== 1 ||
				steps.filter((step) => step.name === 'Admit complete successful predecessor stage')
					.length !== 1 ||
				downloads.length !== 1 ||
				!(downloadAt >= 0 && downloadAt < admissionAt && admissionAt < steps.indexOf(node))
			) {
				problems.push(
					rel +
						' ' +
						id +
						' must admit its exact adjacent predecessor before Node, reporter and product'
				);
				continue;
			}
			if (
				admission.name !== 'Admit complete successful predecessor stage' ||
				(pipeline.runOf(admission.body) ?? []).join('\n').trim() !==
					'node tools/ci/macos-stage-roles.cjs admit e2e "$RUNNER_TEMP/macos-stage-inputs" "$RUNNER_TEMP/macos-stage-prior.json"' ||
				!/^        env:\n          MACOS_STAGE_NEEDS: \$\{\{ toJSON\(needs\) \}\}\n        run:/m.test(
					admission.body
				) ||
				['if', 'continue-on-error', 'shell', 'working-directory'].some(
					(key) => pipeline.stepField(admission.body, key) !== null
				) ||
				pipeline.stepField(download.body, 'uses') !== 'actions/download-artifact@v4' ||
				['if', 'continue-on-error'].some(
					(key) => pipeline.stepField(download.body, key) !== null
				) ||
				!/^          pattern: macos-stage-integration-\*-\$\{\{ github\.run_id \}\}$/m.test(
					download.body
				) ||
				!/^          path: \$\{\{ runner\.temp \}\}\/macos-stage-inputs$/m.test(download.body) ||
				pipeline.stepField(steps[unit].body, 'if') !== condition ||
				pipeline.stepField(steps[unit].body, 'continue-on-error') !== null
			)
				problems.push(
					rel +
						' ' +
						id +
						' reporter admission must retain the exact unconditional receipt gate and guarded product'
				);
		}
		if (
			!node.body.includes("          node-version-file: '.node-version'") ||
			pipeline.stepField(node.body, 'if') !== condition ||
			pipeline.stepField(node.body, 'continue-on-error') !== null
		) {
			problems.push(
				`${rel} ${id} must prepare the repository Node runtime under its exact native-stage condition`
			);
		}
		const test = matches[0];
		if (
			(pipeline.runOf(test.body) ?? []).join('\n').trim() !== REPORTER_COMMAND ||
			pipeline.stepField(test.body, 'if') !== condition ||
			pipeline.stepField(test.body, 'continue-on-error') !== null ||
			pipeline.stepField(test.body, 'shell') !== shell ||
			pipeline.stepField(test.body, 'working-directory') !== null
		) {
			problems.push(
				`${rel} ${id} reporter self-tests must run the exact command and propagate failure on every profile`
			);
		}
	}
	return problems;
}

const REPORTER_STEP = 'Run reporter lifecycle self-tests';
const REPORTER_COMMAND = 'node tools/test/test-report.cjs';
// The macOS reporter self-test belongs to the launcher cell on the build host.
const MAC_REPORTER_ROLE = "env.MACOS_STAGE_ROLE == 'launcher-native'";
const MAC_REPORTER_CELLS = require('../ci/macos-stage-roles.cjs')
	.applePlan('e2e', {
		source_sha: 'a'.repeat(40),
		run_id: '1',
		event_name: 'push',
		release: false,
		scenarios: ['clean']
	})
	.filter((cell) => cell.role === 'launcher-native');
errors.push(...reporterLifecycleProblems(pipeline.files()));
for (const [rel, shell] of [
	[WINDOWS_BOX, '        shell: pwsh\n'],
	[MACOS_BOX, '']
]) {
	const condition =
		rel === MACOS_BOX ? '        if: ' + macRole.condition('launcher-native') + '\n' : '';
	const block = `      - name: ${REPORTER_STEP}\n${shell}${condition}        run: ${REPORTER_COMMAND}\n`;
	for (const [what, replacement] of [
		['missing native reporter self-test', ''],
		[
			'manual-only native reporter self-test',
			block.replace(
				`${shell}${condition}        run:`,
				`${shell}        if: github.event_name == 'workflow_dispatch'\n        run:`
			)
		],
		[
			'forgiven native reporter self-test',
			block.replace('        run:', '        continue-on-error: true\n        run:')
		],
		[
			'swallowed native reporter exit',
			block.replace(REPORTER_COMMAND, REPORTER_COMMAND + ' || true')
		],
		['duplicate native reporter self-test', block + '\n' + block],
		[
			'renamed native reporter command',
			block.replace(REPORTER_COMMAND, 'node tools/test/report.cjs --help')
		]
	]) {
		mustCatch(what, rel, block, replacement, reporterLifecycleProblems);
	}
	const steps = pipeline.steps(
		pipeline
			.jobsOfText(pipeline.files().find((candidate) => candidate.rel === rel).text, rel)
			.find((candidate) => candidate.id === (rel === WINDOWS_BOX ? 'test-ahk' : 'e2e-hs')).body
	);
	const node = steps.find(
		(candidate) =>
			pipeline.stepField(candidate.body, 'uses') === 'actions/setup-node@v4' &&
			(rel === WINDOWS_BOX ||
				(pipeline.stepField(candidate.body, 'if') ?? '').includes(MAC_REPORTER_ROLE))
	).body;
	mustCatch(
		'reporter before Node setup',
		rel,
		node + '\n\n' + block,
		block + '\n' + node + '\n',
		reporterLifecycleProblems
	);
}

// Mac reporter predicates are valid only behind the actual adjacent-stage receipt gate.
{
	const job = pipeline
		.jobsOfText(pipeline.file(MACOS_BOX), MACOS_BOX)
		.find((entry) => entry.id === 'e2e-hs');
	const admission = pipeline.step(job.body, 'Admit complete successful predecessor stage');
	const download = pipeline.step(job.body, 'Download exact prior stage receipts');
	const node = pipeline.step(
		job.body,
		'Prepare Node for native policy fixtures and XCTest evidence'
	);
	const product = pipeline.step(job.body, 'Run Swift launcher tests on macOS 26');
	const condition = '        if: ' + macRole.condition('launcher-native') + '\n';
	for (const [what, mutate] of [
		['missing reporter admission', (body) => body.replace(admission, '')],
		[
			'duplicate reporter admission',
			(body) => body.replace(admission, admission + '\n' + admission)
		],
		[
			'duplicate reporter admission with foreign id',
			(body) =>
				body.replace(
					admission,
					admission + '\n' + admission.replace('id: stage-admission', 'id: foreign-admission')
				)
		],
		[
			'unknown reporter admission command',
			(body) => body.replace(admission, admission.replace(' admit e2e ', ' admit build '))
		],
		[
			'manual-only reporter admission',
			(body) =>
				body.replace(
					admission,
					admission.replace(
						'        id:',
						"        if: github.event_name == 'workflow_dispatch'\n        id:"
					)
				)
		],
		[
			'forgiven reporter admission',
			(body) =>
				body.replace(
					admission,
					admission.replace('        id:', '        continue-on-error: true\n        id:')
				)
		],
		[
			'foreign reporter admission id',
			(body) =>
				body.replace(admission, admission.replace('id: stage-admission', 'id: foreign-admission'))
		],
		[
			'wrong reporter predecessor',
			(body) => body.replace('    needs:\n      - integration-hs', '    needs:\n      - test-hs')
		],
		[
			'transitive reporter predecessor',
			(body) =>
				body.replace(
					'    needs:\n      - integration-hs',
					'    needs:\n      - test-hs\n      - integration-hs'
				)
		],
		[
			'missing reporter predecessor metadata',
			(body) => body.replace(admission, admission.replace('toJSON(needs)', 'toJSON(matrix)'))
		],
		['missing reporter receipt download', (body) => body.replace(download, '')],
		[
			'foreign reporter receipt download',
			(body) =>
				body.replace(download, download.replace('macos-stage-integration-*', 'macos-stage-unit-*'))
		],
		[
			'forgiven reporter receipt download',
			(body) =>
				body.replace(
					download,
					download.replace('        uses:', '        continue-on-error: true\n        uses:')
				)
		],
		[
			'reporter admission after Node',
			(body) => body.replace(admission, '').replace(node, node + '\n' + admission)
		],
		['unconditional Mac reporter Node', (body) => body.replace(node, node.replace(condition, ''))],
		[
			'unknown Mac reporter Node predicate',
			(body) => body.replace(node, node.replace(condition, '        if: always()\n'))
		],
		[
			'unconditional Mac reporter product',
			(body) => body.replace(product, product.replace(condition, ''))
		],
		[
			'forgiven Mac reporter product',
			(body) =>
				body.replace(
					product,
					product.replace(condition, condition + '        continue-on-error: true\n')
				)
		],
		[
			'unknown Mac reporter product predicate',
			(body) => body.replace(product, product.replace(condition, '        if: always()\n'))
		],
		[
			'manual-only Mac reporter job',
			(body) => "    if: github.event_name == 'workflow_dispatch'\n" + body
		],
		['forgiven Mac reporter job', (body) => '    continue-on-error: true\n' + body]
	]) {
		const changed = mutate(job.body);
		assert.notEqual(changed, job.body, 'reporter admission inverse must alter its real owner');
		mustCatch(what, MACOS_BOX, job.body, changed, reporterLifecycleProblems);
	}
}

// Diagnostic timing JSON is retained separately from all qualification and role receipts.

/** Binds each timing upload to its actual reporter file without granting qualification. */
function luaTimingRetentionProblems(files) {
	const problems = [];
	for (const owner of LUA_TIMING_RETENTION) {
		try {
			const entries = files.filter((entry) => entry.rel === owner.file);
			assert.equal(entries.length, 1, 'One timing source workflow.');
			const workflow = YAML.parse(entries[0].text, { uniqueKeys: true });
			const jobs = Object.entries(workflow.jobs);
			const uploads = jobs.flatMap(([id, job]) =>
				(job.steps ?? []).filter((step) => step.name === owner.step).map((step) => ({ id, step }))
			);
			assert.equal(uploads.length, 1, 'One timing diagnostic uploader.');
			assert.equal(uploads[0].id, owner.job, 'Timing bytes stay on their producer host.');
			const steps = workflow.jobs[owner.job].steps;
			const producers = steps.filter((step) => step.name === owner.producer);
			assert.equal(producers.length, 1, 'One actual Lua timing producer.');
			assert.equal(producers[0]['working-directory'], owner.directory);
			assert.equal(
				producers[0].run.split('\n').filter((line) => line.trim() === owner.command).length,
				1,
				'The real reporter writes the exact retained JSON.'
			);
			const preceding = steps.filter((step) => step.name === owner.after);
			assert.equal(preceding.length, 1, 'One exact diagnostic placement anchor.');
			assert.ok(steps.indexOf(preceding[0]) >= steps.indexOf(producers[0]));
			assert.equal(steps.indexOf(uploads[0].step), steps.indexOf(preceding[0]) + 1);
			assert.deepEqual(uploads[0].step, {
				name: owner.step,
				if: owner.condition,
				uses: 'actions/upload-artifact@v4',
				with: {
					name: owner.artifact,
					path: owner.path,
					'if-no-files-found': 'warn',
					'retention-days': 7
				}
			});
		} catch (error) {
			problems.push(owner.file + ' Lua timing retention refused: ' + error.message);
		}
	}
	return problems;
}
errors.push(...luaTimingRetentionProblems(pipeline.files()));
for (const owner of LUA_TIMING_RETENTION) {
	const source = pipeline.file(owner.file);
	const job = pipeline.jobsOfText(source, owner.file).find((entry) => entry.id === owner.job);
	const upload = pipeline.step(job.body, owner.step);
	const producer = pipeline.step(job.body, owner.producer);
	for (const [what, mutate] of [
		['missing upload', (text) => text.replace(upload, '')],
		[
			'cancelled-run upload',
			(text) => text.replace(upload, upload.replace('if: ' + owner.condition, 'if: always()'))
		],
		[
			'foreign predicate',
			(text) =>
				text.replace(
					upload,
					upload.replace('if: ' + owner.condition, 'if: ${{ !cancelled() && env.FOREIGN }}')
				)
		],
		[
			'reporterless-row upload',
			(text) =>
				text.replace(
					upload,
					upload.replace('if: ' + owner.condition, 'if: ${{ !cancelled() && matrix.distro }}')
				)
		],
		['duplicate upload', (text) => text.replace(upload, upload + '\n' + upload)],
		[
			'success-only upload',
			(text) => text.replace(upload, upload.replace('if: ' + owner.condition, 'if: success()'))
		],
		[
			'failure-only upload',
			(text) => text.replace(upload, upload.replace('if: ' + owner.condition, 'if: failure()'))
		],
		[
			'manual-only upload',
			(text) =>
				text.replace(
					upload,
					upload.replace('if: ' + owner.condition, "if: github.event_name == 'workflow_dispatch'")
				)
		],
		[
			'default-success upload',
			(text) => text.replace(upload, upload.replace('        if: ' + owner.condition + '\n', ''))
		],
		[
			'forgiven upload',
			(text) =>
				text.replace(
					upload,
					upload.replace('        uses:', '        continue-on-error: true\n        uses:')
				)
		],
		[
			'wrong uploader',
			(text) => text.replace(upload, upload.replace('upload-artifact@v4', 'download-artifact@v4'))
		],
		[
			'broad path',
			(text) => text.replace(upload, upload.replace(owner.path, '${{ runner.temp }}/*.json'))
		],
		[
			'extra member',
			(text) =>
				text.replace(
					upload,
					upload.replace(
						'path: ' + owner.path,
						'path: |\n            ' + owner.path + '\n            ${{ runner.temp }}/foreign.json'
					)
				)
		],
		[
			'role receipt directory',
			(text) =>
				text.replace(
					upload,
					upload.replace(owner.path, '${{ runner.temp }}/macos-stage-output/receipt.json')
				)
		],
		[
			'mandatory evidence directory',
			(text) =>
				text.replace(
					upload,
					upload.replace(owner.path, '${{ runner.temp }}/linux-ci-evidence/test-linux.json')
				)
		],
		[
			'qualification artifact namespace',
			(text) => text.replace(upload, upload.replace(owner.artifact, 'assets-qualification-lua'))
		],
		[
			'missing source identity',
			(text) => text.replace(upload, upload.replace('-${{ github.sha }}', ''))
		],
		[
			'missing run identity',
			(text) => text.replace(upload, upload.replace('-${{ github.run_id }}', ''))
		],
		[
			'missing attempt identity',
			(text) => text.replace(upload, upload.replace('-${{ github.run_attempt }}', ''))
		],
		[
			'silent missing files',
			(text) =>
				text.replace(upload, upload.replace('if-no-files-found: warn', 'if-no-files-found: ignore'))
		],
		[
			'missing member promoted to requirement',
			(text) =>
				text.replace(upload, upload.replace('if-no-files-found: warn', 'if-no-files-found: error'))
		],
		[
			'missing retention',
			(text) => text.replace(upload, upload.replace('          retention-days: 7', ''))
		],
		[
			'upload before producer',
			(text) => text.replace(upload, '').replace(producer, upload + '\n' + producer)
		],
		[
			'wrong producer path',
			(text) =>
				text.replace(producer, producer.replace(owner.path, '${{ runner.temp }}/foreign.json'))
		],
		[
			'comment-only producer',
			(text) => text.replace(producer, producer.replace(owner.command, '# ' + owner.command))
		],
		['missing producer', (text) => text.replace(producer, '')],
		['duplicate producer', (text) => text.replace(producer, producer + '\n' + producer)],
		['wrong owner', (text) => text.replace('  ' + owner.job + ':\n', '  foreign-lua-owner:\n')]
	]) {
		const changed = mutate(source);
		assert.ok(changed !== source, 'Timing retention inverse must change actual source: ' + what);
		mustCatch(
			owner.job + ' timing ' + what,
			owner.file,
			source,
			changed,
			luaTimingRetentionProblems
		);
	}
}

/** Pins the real workflow ports of the callable manual selector. */
function manualLaneProblems(files) {
	const problems = [];
	const text = files.find((entry) => entry.rel === ENTRY).text;
	const jobs = pipeline.jobsOfText(text, ENTRY);
	const root = jobs.find((job) => job.id === ROOT);
	const caller = jobs.find((job) => job.id === PUBLICATION);
	const releaseEntry = files.find((entry) => entry.rel === RELEASE_BOX);
	const verdict = releaseEntry
		? pipeline
				.jobsOfText(releaseEntry.text, RELEASE_BOX)
				.find((job) => job.id === 'publication-plan')
		: undefined;
	const expectedInput = `  workflow_dispatch:
    inputs:
      os_lanes:
        description: Native OS lanes to validate (shared checks always run)
        type: choice
        required: true
        default: all
        options:
          - all
          - windows
          - macos
          - linux
          - windows+macos
          - windows+linux
          - macos+linux
`;
	if (text.split(expectedInput).length !== 2)
		problems.push('manual CI must expose exactly seven validated choices with default all');
	const selects = root
		? pipeline.steps(root.body).filter((step) => step.name === 'Select native OS lanes')
		: [];
	if (
		selects.length !== 1 ||
		pipeline.stepField(selects[0].body, 'id') !== 'lanes' ||
		pipeline.stepField(selects[0].body, 'run') !==
			'node tools/ci/manual-ci-lanes.cjs select >> "$GITHUB_OUTPUT"' ||
		pipeline.stepField(selects[0].body, 'env') !==
			'CI_EVENT: ${{ github.event_name }} CI_OS_SELECTION: ${{ inputs.os_lanes }}'
	) {
		problems.push('the plan must call the actual selector with event and manual choice');
	}
	const steps = root ? pipeline.steps(root.body) : [];
	const selectedAt = steps.findIndex((step) => step.name === 'Select native OS lanes');
	const preparedAt = steps.findIndex((step) => step.name === VALIDATE_SETUP);
	const checkedAt = steps.findIndex((step) => step.name === DEEPEN_STEP);
	if (!(preparedAt >= 0 && selectedAt === preparedAt + 1 && checkedAt === selectedAt + 1)) {
		problems.push(
			'selection must run after the checked-out Node setup and before the existing checks'
		);
	}
	// The change impact planner narrows the selection of a dev push or a pull
	// request to the lanes its changes affect, once the release plan is known,
	// and owns the forwarded lanes.
	const scopes = steps.filter((step) => pipeline.stepField(step.body, 'id') === 'scope');
	const scopeEnv = [
		'GH_TOKEN: ${{ github.token }}',
		'CI_EVENT: ${{ github.event_name }}',
		'CI_REF: ${{ github.ref }}',
		'CI_RELEASE: ${{ steps.meta.outputs.release }}',
		'CI_PR_BASE: ${{ github.event.pull_request.base.sha }}',
		...['windows', 'macos', 'linux'].map(
			(os) => `CI_LANE_${os.toUpperCase()}: \${{ steps.lanes.outputs.lane_${os} }}`
		)
	].join(' ');
	const scopeAt = steps.findIndex((step) => pipeline.stepField(step.body, 'id') === 'scope');
	const metaAt = steps.findIndex((step) => pipeline.stepField(step.body, 'id') === 'meta');
	if (
		scopes.length !== 1 ||
		pipeline.stepField(scopes[0].body, 'run') !==
			'node tools/ci/change-impact.cjs ci >> "$GITHUB_OUTPUT"' ||
		pipeline.stepField(scopes[0].body, 'env') !== scopeEnv ||
		pipeline.stepField(scopes[0].body, 'if') !== null ||
		!(metaAt >= 0 && scopeAt > metaAt)
	)
		problems.push(
			'the plan must narrow the selection through the change impact planner after the release plan'
		);
	for (const os of ['windows', 'macos', 'linux']) {
		if (
			!root ||
			!root.body.includes('      lane_' + os + ': ${{ steps.scope.outputs.lane_' + os + ' }}\n')
		) {
			problems.push(`the plan must forward the actual ${os} selection output`);
		}
		const lane = jobs.find((job) => job.id === os);
		if (!lane || pipeline.field(lane.body, 'if') !== LANE_IF(os))
			problems.push(`the ${os} caller must consume its exact selection`);
	}
	const check =
		verdict &&
		pipeline
			.steps(verdict.body)
			.filter((step) => step.name === 'Assert every required lane and the original plan');
	if (
		!check ||
		check.length !== 1 ||
		pipeline.stepField(check[0].body, 'run') !==
			'node tools/ci/publication-plan.cjs receive publication-plan/ci-publication-plan.json' ||
		pipeline.stepField(check[0].body, 'env') !==
			'CI_OS_SELECTION: ${{ inputs.os_lanes }} CI_JOB_RESULTS: ${{ inputs.lane_results }}'
	) {
		problems.push(
			'the manual verdict must pass the actual complete needs receipt to the same selector owner'
		);
	}
	if (
		!caller ||
		!caller.body.includes("      os_lanes: ${{ inputs.os_lanes || 'all' }}\n") ||
		!caller.body.includes('      lane_results: ${{ toJSON(needs) }}\n')
	)
		problems.push(
			'the Release caller must forward the actual selection and complete needs receipt'
		);
	if (!caller || pipeline.field(caller.body, 'if') !== MANUAL_VERDICT_IF)
		problems.push('manual verdict must run after failed or skipped dependencies only on dispatch');
	return problems;
}

errors.push(...manualLaneProblems(pipeline.files()));
for (const [from, to] of [
	['        default: all\n', '        default: linux\n'],
	['          - windows+linux\n', '          - windows+macos+linux\n'],
	['node tools/ci/manual-ci-lanes.cjs select', 'echo lane_windows=true'],
	['node tools/ci/change-impact.cjs ci >> "$GITHUB_OUTPUT"', 'echo lane_windows=false'],
	['CI_PR_BASE: ${{ github.event.pull_request.base.sha }}', 'CI_PR_BASE: HEAD~1'],
	['CI_RELEASE: ${{ steps.meta.outputs.release }}', "CI_RELEASE: 'false'"],
	[
		'      lane_linux: ${{ steps.scope.outputs.lane_linux }}\n',
		'      lane_linux: ${{ steps.lanes.outputs.lane_linux }}\n'
	],
	['CI_EVENT: ${{ github.event_name }}', 'CI_EVENT: workflow_dispatch'],
	['lane_results: ${{ toJSON(needs) }}', 'lane_results: {}'],
	[`    if: ${MANUAL_VERDICT_IF}\n`, '    if: always()\n'],
	[
		"    needs: [validate, prepare-common, windows-load]\n    if: needs.validate.outputs.lane_windows == 'true'\n",
		'    needs: [validate, prepare-common, windows-load]\n'
	],
	[
		"    if: needs.validate.outputs.lane_macos == 'true'\n",
		"    if: needs.validate.outputs.lane_linux == 'true'\n"
	]
]) {
	// The event binding belongs to two ports; mutate just the plan occurrence.
	const source = pipeline.file(ENTRY);
	const mutated = pipeline
		.files()
		.map((entry) =>
			entry.rel === ENTRY ? { ...entry, text: source.replace(from, () => to) } : entry
		);
	assert.ok(source.includes(from), 'the actual workflow owns each manual selection mutation');
	assert.ok(manualLaneProblems(mutated).length > 0, 'manual selection mutation must refuse');
}

// Expected masks are independently declared; no expected status is derived from the resolver.
const choices = [
	['all', [true, true, true]],
	['windows', [true, false, false]],
	['macos', [false, true, false]],
	['linux', [false, false, true]],
	['windows+macos', [true, true, false]],
	['windows+linux', [true, false, true]],
	['macos+linux', [false, true, true]]
];
const nativeKeys = ['windows', 'macos', 'linux'];
for (const [choice, mask] of choices) {
	assert.deepEqual(Object.values(manual.selectLanes('workflow_dispatch', choice)), mask);
	const jobs = {
		validate: { result: 'success', outputs: {} },
		core: { result: 'success' }
	};
	for (const [index, os] of nativeKeys.entries()) {
		jobs[os] = { result: mask[index] ? 'success' : 'skipped' };
		jobs.validate.outputs[`lane_${os}`] = String(mask[index]);
	}
	assert.equal(manual.verifyManualJobs('workflow_dispatch', choice, jobs), true);
	for (const job of ['validate', 'core', ...nativeKeys]) {
		for (const result of ['failure', 'cancelled', 'skipped', 'success', '', null, true, 0, {}]) {
			if (result === jobs[job].result) continue;
			const altered = structuredClone(jobs);
			altered[job].result = result;
			assert.throws(() => manual.verifyManualJobs('workflow_dispatch', choice, altered));
		}
		const missing = structuredClone(jobs);
		delete missing[job];
		assert.throws(() => manual.verifyManualJobs('workflow_dispatch', choice, missing));
	}
	for (const os of nativeKeys) {
		for (const value of [undefined, true, false, '', 'unknown', 'TRUE', 'false', 'true']) {
			if (value === jobs.validate.outputs[`lane_${os}`]) continue;
			const altered = structuredClone(jobs);
			altered.validate.outputs[`lane_${os}`] = value;
			assert.throws(() => manual.verifyManualJobs('workflow_dispatch', choice, altered));
		}
	}
	const extra = structuredClone(jobs);
	extra.validate.outputs.lane_other = 'false';
	assert.throws(() => manual.verifyManualJobs('workflow_dispatch', choice, extra));
	const env = {
		...process.env,
		CI_EVENT: 'workflow_dispatch',
		CI_OS_SELECTION: choice,
		CI_JOB_RESULTS: JSON.stringify(jobs)
	};
	const selected = spawnSync(
		process.execPath,
		[require.resolve('../ci/manual-ci-lanes.cjs'), 'select'],
		{ env, encoding: 'utf8', ...BOUND }
	);
	assert.equal(selected.error, undefined);
	assert.equal(selected.signal, null);
	assert.equal(selected.status, 0);
	assert.equal(selected.stderr, '');
	assert.equal(
		selected.stdout,
		nativeKeys.map((os, index) => `lane_${os}=${mask[index]}\n`).join('')
	);
	const verified = spawnSync(
		process.execPath,
		[require.resolve('../ci/manual-ci-lanes.cjs'), 'verdict'],
		{ env, encoding: 'utf8', ...BOUND }
	);
	assert.equal(verified.error, undefined);
	assert.equal(verified.signal, null);
	assert.equal(verified.status, 0);
	assert.equal(verified.stderr, '');
	assert.equal(verified.stdout, '[OK] Shared checks and selected native OS lanes passed.\n');
}
assert.deepEqual(manual.selectLanes('workflow_dispatch'), {
	windows: true,
	macos: true,
	linux: true
});
for (const invalid of [
	'',
	'ALL',
	'windows,linux',
	'macos+windows',
	'all+linux',
	' windows',
	'linux\n',
	null,
	false,
	[],
	{},
	'__proto__'
]) {
	assert.throws(() => manual.selectLanes('workflow_dispatch', invalid));
	for (const event of ['push', 'pull_request']) {
		assert.deepEqual(manual.selectLanes(event, invalid), {
			windows: true,
			macos: true,
			linux: true
		});
	}
}
for (const event of ['push', 'pull_request'])
	assert.throws(() => manual.verifyManualJobs(event, 'all', {}));
for (const input of ['{', 'null', '[]', '{}']) {
	const result = spawnSync(
		process.execPath,
		[require.resolve('../ci/manual-ci-lanes.cjs'), 'verdict'],
		{
			env: {
				...process.env,
				CI_EVENT: 'workflow_dispatch',
				CI_OS_SELECTION: 'windows',
				CI_JOB_RESULTS: input
			},
			encoding: 'utf8',
			...BOUND
		}
	);
	assert.equal(result.error, undefined);
	assert.equal(result.signal, null);
	assert.equal(result.status, 1);
	assert.equal(result.stdout, '');
}

const SPARKLE_FIXTURE_TOOL = 'Install the Sparkle tool for the native archive fixture';
/** Requires native signing tools before XCTest without release-key access. */
function sparkleToolProblems(files) {
	const problems = [];
	const mac = files.find((entry) => entry.rel === MACOS_BOX);
	const job =
		mac && pipeline.jobsOfText(mac.text, MACOS_BOX).find((entry) => entry.id === 'e2e-hs');
	const steps = job ? pipeline.steps(job.body) : [];
	const tools = steps.filter((step) => step.name === SPARKLE_FIXTURE_TOOL);
	const toolAt = steps.findIndex((step) => step.name === SPARKLE_FIXTURE_TOOL);
	const nativeAt = steps.findIndex((step) => step.name === 'Run Swift launcher tests on macOS 26');
	if (tools.length !== 1 || toolAt < 0 || nativeAt <= toolAt) {
		problems.push('the actual pinned Sparkle tool installer must precede native XCTest');
	} else if (
		pipeline.stepField(tools[0].body, 'if') !== macRole.condition('launcher-native') ||
		pipeline.stepField(tools[0].body, 'continue-on-error') !== null ||
		/\bsecrets\.|SPARKLE_ED_PRIVATE_KEY/.test(codeOf(tools[0].body))
	) {
		problems.push(
			'native fixture tool installation must be unconditional and cannot receive release secrets'
		);
	}
	// Build signs only a release, so it installs the signer only for a release.
	const build =
		mac && pipeline.jobsOfText(mac.text, MACOS_BOX).find((entry) => entry.id === 'package-macos');
	const signers = build
		? pipeline.steps(build.body).filter((step) => step.name === 'Install Sparkle signing tool')
		: [];
	if (
		signers.length !== 1 ||
		// Inside the shared build-macos action, whose call is admitted.
		pipeline.stepField(signers[0].body, 'if') !== "${{ inputs.release == 'true' }}" ||
		pipeline.stepField(signers[0].body, 'continue-on-error') !== null ||
		/\bsecrets\.|SPARKLE_ED_PRIVATE_KEY/.test(codeOf(signers[0].body))
	)
		problems.push('Build installs the Sparkle signer for a release only, without release secrets');
	return problems;
}
errors.push(...sparkleToolProblems(pipeline.files()));
const sparkleToolBody = pipeline.step(pipeline.job('e2e-hs'), SPARKLE_FIXTURE_TOOL);
const sparkleNativeBody = pipeline.step(
	pipeline.job('e2e-hs'),
	'Run Swift launcher tests on macOS 26'
);
const sparkleBuildBody = pipeline.step(
	pipeline.job('package-macos'),
	'Install Sparkle signing tool'
);
for (const [what, from, to] of [
	['missing native Sparkle tools', sparkleToolBody, ''],
	[
		'release-only native Sparkle tools',
		sparkleToolBody,
		sparkleToolBody.replace(
			'        shell: bash',
			'        if: inputs.release\n        shell: bash'
		)
	],
	[
		'forgiven native Sparkle tools',
		sparkleToolBody,
		sparkleToolBody.replace(
			'        shell: bash',
			'        continue-on-error: true\n        shell: bash'
		)
	],
	[
		'release secret handed to native Sparkle tools',
		sparkleToolBody,
		sparkleToolBody.replace(
			"          SPARKLE_VERSION: '2.9.5'",
			"          SPARKLE_VERSION: '2.9.5'\n          SPARKLE_ED_PRIVATE_KEY: ${{ secrets.SPARKLE_ED_PRIVATE_KEY }}"
		)
	],
	[
		'Build signer outside a release',
		sparkleBuildBody,
		sparkleBuildBody.replace("${{ inputs.release == 'true' }}", '${{ true }}')
	],
	['missing Build signer', sparkleBuildBody, ''],
	[
		'release secret handed to the Build signer',
		sparkleBuildBody,
		sparkleBuildBody.replace(
			"          SPARKLE_VERSION: '2.9.5'",
			"          SPARKLE_VERSION: '2.9.5'\n          SPARKLE_ED_PRIVATE_KEY: ${{ secrets.SPARKLE_ED_PRIVATE_KEY }}"
		)
	]
]) {
	mustCatch(what, MACOS_BOX, from, to, sparkleToolProblems);
}
const swappedSparkleSteps = pipeline.files().map((entry) =>
	entry.rel === MACOS_BOX
		? {
				...entry,
				text: entry.text
					.replace(sparkleToolBody, '__OWNED_SPARKLE_TOOL_STEP__')
					.replace(sparkleNativeBody, sparkleToolBody)
					.replace('__OWNED_SPARKLE_TOOL_STEP__', sparkleNativeBody)
			}
		: entry
);
assert.ok(
	sparkleToolProblems(swappedSparkleSteps).length > 0,
	'native XCTest before Sparkle tool installation must refuse'
);

// The distribution rows of the Unit and Integration stages start a container
// of the archive lot's image and preparation (run-linux-distro-unit.sh), where
// the helper creates the ordinary user, copies the checkout and runs one suite
// of module groups: every group but integration in the Unit stage, the
// integration group alone in the Integration stage. One diagnostic,
// linux_distro_suite_diagnostic.py, reads both rows' logs.
const DISTRO_SUITE_ROWS = Object.freeze([
	Object.freeze({
		job: 'test-linux',
		step: "The unit suite on this distribution's LuaJIT",
		id: 'distro_unit',
		distro: '$LINUX_UNIT_DISTRO',
		condition: "matrix.distro && steps.unit-scope.outputs.run == 'true'",
		suite: 'unit',
		logs: 'linux-distro-unit-logs'
	}),
	Object.freeze({
		job: 'integration-linux',
		step: "The integration group on this distribution's LuaJIT",
		id: 'distro_integration',
		distro: '$LINUX_INTEGRATION_DISTRO',
		condition: 'matrix.distro',
		suite: 'integration',
		logs: 'linux-distro-integration-logs'
	})
]);
/** The one runner call of a distribution row. */
const distroSuiteCommand = (row) =>
	'bash "$GITHUB_WORKSPACE/tools/test/run-linux-distro-unit.sh" "' + row.distro + '" ' + row.suite;
const DISTRO_UNIT_COMMAND = distroSuiteCommand(DISTRO_SUITE_ROWS[0]);
const DISTRO_INTEGRATION_COMMAND = distroSuiteCommand(DISTRO_SUITE_ROWS[1]);
const DISTRO_UNIT_HELPER = fs.readFileSync(
	path.join(__dirname, 'prepare-linux-distro-unit.sh'),
	'utf8'
);
const DISTRO_UNIT_RUNNER = fs.readFileSync(
	path.join(__dirname, 'run-linux-distro-unit.sh'),
	'utf8'
);
const DISTRO_DIAGNOSTIC_PATH = path.join(__dirname, 'linux_distro_suite_diagnostic.py');
const DISTRO_DIAGNOSTIC = fs.readFileSync(DISTRO_DIAGNOSTIC_PATH, 'utf8');
// The reviewed diagnostic bytes. Its behavior is executed below against
// handwritten logs; any edit must be reviewed against those controls.
const DISTRO_DIAGNOSTIC_SHA256 = '5c4e19319333c99646443578a8f413193766eaf1f2958dbf08229099727e59b3';
// The runner's whole executable body: the authored map is the only source of
// the image and preparation, the suite is checked before any container, the
// checkout is mounted read-only, and the helper receives that mount and suite.
const DISTRO_UNIT_RUNNER_CODE = [
	'set -euo pipefail',
	'distro="${1:?usage: run-linux-distro-unit.sh <distribution> <unit|integration>}"',
	'suite="${2:?usage: run-linux-distro-unit.sh <distribution> <unit|integration>}"',
	'case "$suite" in',
	'\tunit|integration) ;;',
	"\t*) echo 'Unknown distribution suite: unit or integration.' >&2; exit 64 ;;",
	'esac',
	'repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"',
	'image="$(node "$repo_root/tools/ci/linux-install-matrix.cjs" distro "$distro" image)"',
	'prep="$(node "$repo_root/tools/ci/linux-install-matrix.cjs" distro "$distro" prep)"',
	'exec docker run --rm --network host \\',
	'\t-v "$repo_root:/src:ro" \\',
	'\t${ERGOPTI_UNIT_DOCKER_ARGS:-} \\',
	'\t-e ERGOPTI_UNIT_PREP="$prep" \\',
	'\t"$image" sh -c \'set -e',
	'\t\teval "$ERGOPTI_UNIT_PREP"',
	'\t\texec bash /src/tools/test/prepare-linux-distro-unit.sh "$1" /src "$2"\' distro-unit "$distro" "$suite"'
];
// Every module group of the suite runs at once under the ordinary user, each in
// its own TMPDIR and HOME: with a shared HOME one group's writes reached another
// group's fixture. openSUSE's pam_env exports XDG_*_HOME from the account home,
// which outranks HOME.
const DISTRO_UNIT_SUITE =
	'\tsudo -H -u ergopti-ci env -u SUDO_UID -u SUDO_GID -u SUDO_USER \\\n' +
	'\t\t-u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_CACHE_HOME -u XDG_STATE_HOME \\\n' +
	'\t\tLUA_CPATH="$native_root/modules/?.so;;" TMPDIR="$group_tmp" HOME="$group_home" "$interpreter" tests/run.lua --module="$unit_group" \\\n' +
	'\t\t>"$unit_logs/$unit_group.log" 2>&1 &\n';
// A group's exit, its order and its header reach the workflow diagnostic.
const DISTRO_UNIT_GROUP_TAIL = [
	'wait "${unit_pids[$index]}" || group_status=$?',
	'if [ "$unit_status" -eq 0 ]; then unit_status="$group_status"; fi',
	'printf \'distro-unit-group %s\\n\' "${unit_groups[$index]}"',
	'cat "$unit_logs/${unit_groups[$index]}.log"',
	'exit "$unit_status"'
];
// The helper refuses an unknown suite before installing anything, then keeps
// the integration group out of the unit suite and alone in the integration one.
const DISTRO_SUITE_SELECTION = [
	'suite="${3:?suite is required: unit or integration}"',
	'case "$suite" in',
	'unit|integration) ;;',
	"*) echo 'Unsupported distribution suite.' >&2; exit 1 ;;",
	'esac',
	'unit_groups=()',
	'for unit_group in "${all_groups[@]}"; do',
	'case "$suite/$unit_group" in',
	'unit/integration) ;;',
	'unit/*|integration/integration) unit_groups+=("$unit_group") ;;',
	'esac',
	'done',
	'test "${#unit_groups[@]}" -gt 0'
];

// The supervised form adds the diagnostic around the same one actual helper
// call. Pin its shell ownership envelope per row; a comment, unreachable call
// or extra helper cannot satisfy this contract.
const distroDiagnosticCommand = (row) =>
	'python3 "$GITHUB_WORKSPACE/tools/test/linux_distro_suite_diagnostic.py" "$suite_log" "$GITHUB_WORKSPACE/apps/ergoptia/src/linux/tests/run.lua" "' +
	row.distro +
	'" "$native_status" ' +
	row.suite;
const distroLoggedEnvelope = (row) => [
	'set -euo pipefail',
	'suite_log_dir="$RUNNER_TEMP/' + row.logs + '"',
	'mkdir -p "$suite_log_dir"',
	'suite_log="$suite_log_dir/' + row.distro + '.log"',
	'set +e',
	distroSuiteCommand(row) + ' 2>&1 | tee "$suite_log"',
	'suite_pipeline_status=("${PIPESTATUS[@]}")',
	'set -e',
	'native_status="${suite_pipeline_status[0]}"',
	'set +e',
	distroDiagnosticCommand(row),
	'diagnostic_status=$?',
	'set -e',
	'if [[ "$native_status" -ne 0 ]]; then exit "$native_status"; fi',
	'if [[ "${suite_pipeline_status[1]}" -ne 0 ]]; then exit "${suite_pipeline_status[1]}"; fi',
	'exit "$diagnostic_status"'
];
const DISTRO_LOGGED_ENVELOPE = distroLoggedEnvelope(DISTRO_SUITE_ROWS[0]);

/** Admits only the actual source-owned logged wrapper of one row, whose diagnostic writes the evidence count. */
function distroUnitInvocationFits(body, row = DISTRO_SUITE_ROWS[0]) {
	const normalized = logicalLines(body)
		.filter((line) => line !== '')
		.map((line) => line.replace(/[ \t]+/g, ' ').trim());
	return JSON.stringify(normalized) === JSON.stringify(distroLoggedEnvelope(row));
}

/** Rejects native distro suites whose wrapper omits their real prerequisites. */
function distroUnitProblems(
	files,
	helper = DISTRO_UNIT_HELPER,
	runner = DISTRO_UNIT_RUNNER,
	diagnostic = DISTRO_DIAGNOSTIC
) {
	const linux = files.find((entry) => entry.rel === LINUX_BOX);
	const jobs = linux ? pipeline.jobsOfText(linux.text, LINUX_BOX) : [];
	const problems = [];
	for (const row of DISTRO_SUITE_ROWS) {
		const found = jobs.flatMap((job) =>
			pipeline
				.steps(job.body)
				.filter((step) => step.name === row.step)
				.map((step) => ({ job: job.id, ...step }))
		);
		if (
			found.length !== 1 ||
			found[0].job !== row.job ||
			pipeline.stepField(found[0].body, 'if') !== row.condition ||
			pipeline.stepField(found[0].body, 'id') !== row.id ||
			pipeline.stepField(found[0].body, 'shell') !== 'bash' ||
			pipeline.stepField(found[0].body, 'working-directory') !== null ||
			!distroUnitInvocationFits(found[0].body, row)
		) {
			problems.push(
				'one distribution row step of ' +
					row.job +
					' must execute its fail-closed native prerequisite wrapper for the ' +
					row.suite +
					' suite'
			);
		}
	}
	if (
		require('node:crypto').createHash('sha256').update(diagnostic).digest('hex') !==
		DISTRO_DIAGNOSTIC_SHA256
	) {
		problems.push('the distribution suite diagnostic must keep its reviewed bytes');
	}
	const runnerCode = runner.split('\n').filter((line) => line.trim() !== '' && !/^\s*#/.test(line));
	if (JSON.stringify(runnerCode) !== JSON.stringify(DISTRO_UNIT_RUNNER_CODE)) {
		problems.push(
			'the distro runner must start the authored image and preparation with a read-only checkout'
		);
	}
	const code = helper
		.split('\n')
		.filter((line) => !/^\s*(?:#|--)/.test(line))
		.join('\n');
	// The helper owns the ordinary user and its private copy of the mounted checkout.
	for (const line of [
		'source_root="${2:?source checkout is required}"',
		'useradd -m -d /tmp/ergopti-home -s /bin/bash ergopti-ci',
		'adduser -D -h /tmp/ergopti-home -s /bin/bash ergopti-ci',
		'test "$(id -u ergopti-ci)" -ge 1000',
		'unit_root="$(mktemp -d /tmp/ergopti-distro-source.XXXXXXXX)"',
		'cp -a "$source_root/." "$unit_root/"',
		'cd "$unit_root/apps/ergoptia/src/linux"'
	]) {
		if (code.split('\n').filter((row) => row.trim() === line).length !== 1)
			problems.push('the distro helper must give the ordinary user a private copy: ' + line);
	}
	if (
		code.indexOf('cd "$unit_root/') > code.indexOf('unit_driver="$(pwd -P)"') ||
		code.indexOf('test "$(id -u ergopti-ci)" -ge 1000') >
			code.indexOf('chown -R ergopti-ci:ergopti-ci "$unit_root"')
	) {
		problems.push('the suite must run from the private copy of the ordinary user');
	}
	if (
		(code.match(/^\s*sudo -H -u ergopti-ci env -u SUDO_UID -u SUDO_GID -u SUDO_USER \\$/gm) || [])
			.length !== 4
	) {
		problems.push(
			'the two original native preflights, added write preflight and unchanged suite must use the ordinary installation user'
		);
	}
	if (!code.includes(DISTRO_UNIT_SUITE)) {
		problems.push('the unchanged distro suite must inherit the exact admitted native modules');
	}
	for (const line of DISTRO_UNIT_GROUP_TAIL) {
		if (!code.split('\n').some((row) => row.trim() === line))
			problems.push('every parallel distro group must keep its exit, order and header: ' + line);
	}
	const trimmed = code.split('\n').map((row) => row.trim());
	for (const line of DISTRO_SUITE_SELECTION)
		if (!trimmed.includes(line))
			problems.push('the helper must select exactly its suite of module groups: ' + line);
	const lua = code.match(/"\$interpreter" -e '\n([\s\S]*?)\n'/)?.[1] || '';
	for (const statement of [
		'assert(ffi.C.getuid() ~= 0)',
		'assert(jit.os == "Linux" and _VERSION == "Lua 5.1")',
		'local uv, lfs = require("luv"), require("lfs")',
		'assert(debug.getinfo(uv.fs_stat, "S").what == "C")',
		'assert(debug.getinfo(lfs.attributes, "S").what == "C")'
	]) {
		if (!lua.split('\n').includes(statement))
			problems.push('native distro admission omits ' + statement);
	}
	if (!code.includes("/usr/bin/python3 -c 'import os; assert(os.geteuid() != 0)'")) {
		problems.push('the actual Python filesystem fixture requires an ordinary-user preflight');
	}
	for (const distro of ['debian', 'fedora', 'arch', 'alpine', 'opensuse']) {
		const packages = code.match(new RegExp('^\\t' + distro + '\\) ([^\\n]+)$', 'm'))?.[1] || '';
		if (!packages.split(/\s+/).includes('curl')) {
			problems.push(distro + ' must install the actual curl executable for native timer fixtures');
		}
		if (distro === 'debian' && !packages.split(/\s+/).includes('libc6-dev')) {
			problems.push(
				'Debian native builds require libc startup objects without recommended packages'
			);
		}
	}
	const ownership = 'chown ergopti-ci "$unit_driver" "$unit_driver/tests"';
	const chowns = code.match(/^chown .+$/gm) || [];
	if (
		!code.includes('unit_driver="$(pwd -P)"') ||
		!code.includes('test -f "$unit_driver/tests/run.lua"') ||
		JSON.stringify(chowns) !==
			JSON.stringify([
				'chown -R ergopti-ci:ergopti-ci "$unit_root"',
				'chown ergopti-ci "$unit_tmp"',
				ownership
			]) ||
		code.indexOf(ownership) >= code.indexOf('sudo -H -u ergopti-ci env')
	) {
		problems.push(
			'only the actual driver and tests directories must become writable before admission'
		);
	}
	const python =
		code.match(
			/^sudo -H -u ergopti-ci env -u SUDO_UID -u SUDO_GID -u SUDO_USER \\\n\t\/usr\/bin\/python3 -c '\n([\s\S]*?)\n'/m
		)?.[1] || '';
	const expectedPython = [
		'import os',
		'from pathlib import Path',
		'import tempfile',
		'assert(os.geteuid() != 0)',
		'working = Path.cwd()',
		'for directory in (working, working / "tests"):',
		'    assert(directory.stat().st_uid == os.geteuid())',
		'    with tempfile.TemporaryFile(dir=directory) as receipt:',
		'        assert(receipt.write(b"ordinary fixture write") == 22)',
		'        receipt.seek(0)',
		'        assert(receipt.read() == b"ordinary fixture write")',
		'assert(Path.cwd() == working)',
		'print("Native ordinary-user fixture writes: 2 directories admitted")'
	].join('\n');
	if (python !== expectedPython) {
		problems.push('the added native directory write preflight must execute its exact closed body');
	}
	const pythonLines = python.split('\n').map((line) => line.trim());
	for (const statement of [
		'assert(os.geteuid() != 0)',
		'working = Path.cwd()',
		'for directory in (working, working / "tests"):',
		'assert(directory.stat().st_uid == os.geteuid())',
		'with tempfile.TemporaryFile(dir=directory) as receipt:',
		'assert(receipt.write(b"ordinary fixture write") == 22)',
		'receipt.seek(0)',
		'assert(receipt.read() == b"ordinary fixture write")',
		'assert(Path.cwd() == working)'
	]) {
		if (!pythonLines.includes(statement))
			problems.push('native Python fixture admission omits ' + statement);
	}
	if (!/^set -euo pipefail$/m.test(code) || /^\s*set \+e\b/m.test(code) || SWALLOWED.test(code)) {
		problems.push('native distro preparation and suite failures may not be swallowed');
	}
	return problems;
}
errors.push(...distroUnitProblems(pipeline.files()));
const distroUnitBody = pipeline.step(
	pipeline.job('test-linux'),
	"The unit suite on this distribution's LuaJIT"
);
const distroIntegrationBody = pipeline.step(
	pipeline.job('integration-linux'),
	"The integration group on this distribution's LuaJIT"
);
for (const [what, changed] of [
	['missing native distro wrapper', ''],
	[
		'interpreter-only native distro setup',
		distroUnitBody.replace(DISTRO_UNIT_COMMAND, 'luajit tests/run.lua')
	]
]) {
	mustCatch(what, LINUX_BOX, distroUnitBody, changed, distroUnitProblems);
}
mustCatch(
	'swallowed native distro wrapper',
	LINUX_BOX,
	distroUnitBody,
	distroUnitBody.replace(DISTRO_UNIT_COMMAND, DISTRO_UNIT_COMMAND + ' || true'),
	stepProblems
);
for (const [what, from, to] of [
	[
		'root suite execution',
		DISTRO_UNIT_SUITE,
		DISTRO_UNIT_SUITE.replace('sudo -H -u ergopti-ci ', '')
	],
	['root Lua admission', 'sudo -H -u ergopti-ci env', 'env'],
	['missing ordinary UID admission', 'assert(ffi.C.getuid() ~= 0)', ''],
	['missing Linux LuaJIT admission', 'assert(jit.os == "Linux" and _VERSION == "Lua 5.1")', ''],
	['missing native modules', 'local uv, lfs = require("luv"), require("lfs")', ''],
	['missing luv C entry point', 'assert(debug.getinfo(uv.fs_stat, "S").what == "C")', ''],
	['missing lfs C entry point', 'assert(debug.getinfo(lfs.attributes, "S").what == "C")', ''],
	['missing Python preflight', "/usr/bin/python3 -c 'import os; assert(os.geteuid() != 0)'", ''],
	[
		'swallowed unchanged unit suite',
		'"$interpreter" tests/run.lua',
		'"$interpreter" tests/run.lua || true'
	],
	['swallowed group exit', 'group_status=$?', 'group_status=0'],
	[
		'later group exit wins',
		'if [ "$unit_status" -eq 0 ]; then unit_status="$group_status"; fi',
		'unit_status=0'
	],
	['missing group header', "printf 'distro-unit-group %s\\n'", "printf 'group %s\\n'"],
	['helper exits green', 'exit "$unit_status"', 'exit 0'],
	['root private-copy admission', '\ntest "$(id -u ergopti-ci)" -ge 1000\n', '\n'],
	['missing private source copy', 'cp -a "$source_root/." "$unit_root/"', 'true'],
	[
		'suite runs in the mounted checkout',
		'cd "$unit_root/apps/ergoptia/src/linux"',
		'cd "$source_root/apps/ergoptia/src/linux"'
	],
	['missing ordinary user', 'useradd -m -d /tmp/ergopti-home -s /bin/bash ergopti-ci', 'true'],
	['missing musl ordinary user', 'adduser -D -h /tmp/ergopti-home -s /bin/bash ergopti-ci', 'true'],
	['missing source argument', 'source_root="${2:?source checkout is required}"', 'source_root=/']
]) {
	const changed = DISTRO_UNIT_HELPER.replace(from, to);
	assert.notEqual(changed, DISTRO_UNIT_HELPER, what + ' must actually mutate the native wrapper');
	assert.ok(distroUnitProblems(pipeline.files(), changed).length > 0, what + ' must refuse');
}

for (const [what, from, to] of [
	[
		'missing added filesystem preflight',
		"/usr/bin/python3 -c '\n",
		"/usr/bin/python3 -c 'omitted\n"
	],
	['missing added ordinary UID acknowledgement', '\nassert(os.geteuid() != 0)\n', '\n'],
	['missing driver fixture admission', 'test -f "$unit_driver/tests/run.lua"', ''],
	['missing Debian C startup objects', 'gcc libc6-dev make', 'gcc make'],
	['missing actual driver path', 'unit_driver="$(pwd -P)"', 'unit_driver="/tmp"'],
	[
		'missing driver write ownership',
		'chown ergopti-ci "$unit_driver" "$unit_driver/tests"',
		'chown ergopti-ci "$unit_driver/tests"'
	],
	[
		'missing tests write ownership',
		'chown ergopti-ci "$unit_driver" "$unit_driver/tests"',
		'chown ergopti-ci "$unit_driver"'
	],
	[
		'recursive source ownership',
		'chown ergopti-ci "$unit_driver" "$unit_driver/tests"',
		'chown -R ergopti-ci "$unit_driver" "$unit_driver/tests"'
	],
	[
		'missing native ownership acknowledgement',
		'assert(directory.stat().st_uid == os.geteuid())',
		''
	],
	[
		'missing actual native directory writes',
		'assert(receipt.write(b"ordinary fixture write") == 22)',
		''
	],
	['missing actual native readback', 'assert(receipt.read() == b"ordinary fixture write")', ''],
	['missing unchanged CWD acknowledgement', 'assert(Path.cwd() == working)', '']
]) {
	const changed = DISTRO_UNIT_HELPER.replace(from, to);
	assert.notEqual(changed, DISTRO_UNIT_HELPER, what + ' must actually mutate the native wrapper');
	assert.ok(distroUnitProblems(pipeline.files(), changed).length > 0, what + ' must refuse');
}
for (const distro of ['debian', 'fedora', 'arch', 'alpine', 'opensuse']) {
	const changed = DISTRO_UNIT_HELPER.replace(
		new RegExp('^(\\t' + distro + '\\) [^\\n]*?) curl( ;;)$', 'm'),
		'$1$2'
	);
	assert.notEqual(changed, DISTRO_UNIT_HELPER, distro + ' must actually lose its curl executable');
	assert.ok(
		distroUnitProblems(pipeline.files(), changed).length > 0,
		distro + ' without curl must refuse'
	);
}

const activeWriteLoop =
	'for directory in (working, working / "tests"):\n    assert(directory.stat().st_uid == os.geteuid())\n    with tempfile.TemporaryFile(dir=directory) as receipt:\n        assert(receipt.write(b"ordinary fixture write") == 22)\n        receipt.seek(0)\n        assert(receipt.read() == b"ordinary fixture write")';
const skippedWriteLoop =
	'if False:\n' +
	activeWriteLoop
		.split('\n')
		.map((line) => '    ' + line)
		.join('\n');
const skippedWriteHelper = DISTRO_UNIT_HELPER.replace(activeWriteLoop, skippedWriteLoop);
assert.notEqual(
	skippedWriteHelper,
	DISTRO_UNIT_HELPER,
	'the skipped-write control must actually change the native wrapper'
);
assert.ok(
	distroUnitProblems(pipeline.files(), skippedWriteHelper).length > 0,
	'disabled native directory writes must refuse'
);

// The bare command without its diagnostic leaves the evidence count unwritten.
const directDistroUnitStep =
	"      - name: The unit suite on this distribution's LuaJIT\n" +
	'        if: matrix.distro\n' +
	'        id: distro_unit\n' +
	'        shell: bash\n        run: |\n          ' +
	DISTRO_UNIT_COMMAND +
	'\n';
const directDistroFiles = pipeline.files().map((entry) =>
	entry.rel === LINUX_BOX
		? {
				...entry,
				text: entry.text.replace(distroUnitBody, directDistroUnitStep)
			}
		: entry
);
assert.ok(
	distroUnitProblems(directDistroFiles).length > 0,
	'the one-command form records no executed count and is refused'
);
assert.equal(
	distroUnitInvocationFits(distroUnitBody),
	true,
	'the actual supervised form remains admitted'
);
assert.equal(
	distroUnitInvocationFits(distroIntegrationBody, DISTRO_SUITE_ROWS[1]),
	true,
	'the actual supervised Integration form remains admitted'
);
// A row fits only its own suite and distribution variable.
assert.equal(distroUnitInvocationFits(distroIntegrationBody, DISTRO_SUITE_ROWS[0]), false);
assert.equal(distroUnitInvocationFits(distroUnitBody, DISTRO_SUITE_ROWS[1]), false);
for (const [what, from, to] of [
	['writable checkout mount', '"$repo_root:/src:ro"', '"$repo_root:/src"'],
	['foreign image', '"$image" sh -c', 'ubuntu:latest sh -c'],
	['unprepared container', '\t\teval "$ERGOPTI_UNIT_PREP"\n', ''],
	['prep from another field', 'distro "$distro" prep)"', 'distro "$distro" image)"'],
	[
		'helper without the mount',
		'prepare-linux-distro-unit.sh "$1" /src',
		'prepare-linux-distro-unit.sh "$1" /tmp'
	],
	[
		'helper for another distribution',
		'"$1" /src "$2"\' distro-unit "$distro"',
		'debian /src "$2"\' distro-unit "$distro"'
	],
	['helper for another suite', '/src "$2"\'', "/src unit'"],
	['suite never handed over', ' distro-unit "$distro" "$suite"', ' distro-unit "$distro"'],
	['suite accepted unchecked', '\tunit|integration) ;;\n', '\tunit|integration|*) ;;\n'],
	['unknown suite tolerated', 'exit 64 ;;', 'exit 0 ;;'],
	['kept container', 'docker run --rm --network host', 'docker run --network host'],
	[
		'swallowed preparation',
		'\t\teval "$ERGOPTI_UNIT_PREP"\n',
		'\t\teval "$ERGOPTI_UNIT_PREP" || true\n'
	]
]) {
	const changed = DISTRO_UNIT_RUNNER.replace(from, to);
	assert.notEqual(changed, DISTRO_UNIT_RUNNER, what + ' must actually mutate the distro runner');
	assert.ok(
		distroUnitProblems(pipeline.files(), DISTRO_UNIT_HELPER, changed).length > 0,
		what + ' must refuse'
	);
}
for (const [what, from, to] of [
	['comment-only helper', DISTRO_UNIT_COMMAND, '# ' + DISTRO_UNIT_COMMAND],
	['unreachable helper', DISTRO_UNIT_COMMAND, 'if false; then ' + DISTRO_UNIT_COMMAND + '; fi'],
	['duplicated helper', DISTRO_UNIT_COMMAND, DISTRO_UNIT_COMMAND + '; ' + DISTRO_UNIT_COMMAND],
	[
		'helper redirected to a copy',
		DISTRO_UNIT_COMMAND,
		DISTRO_UNIT_COMMAND.replace('$GITHUB_WORKSPACE', '$unit_root')
	],
	['host-row distro suite', DISTRO_UNIT_IF, '        if: matrix.group\n'],
	['every-row distro suite', DISTRO_UNIT_IF, ''],
	['renamed evidence source', '        id: distro_unit\n', '        id: distro_suite\n'],
	['foreign distribution', '"$LINUX_UNIT_DISTRO" unit 2>&1 | tee', 'debian unit 2>&1 | tee'],
	[
		'unit row running integration',
		'"$LINUX_UNIT_DISTRO" unit 2>&1',
		'"$LINUX_UNIT_DISTRO" integration 2>&1'
	],
	['unit row without its suite', '"$LINUX_UNIT_DISTRO" unit 2>&1', '"$LINUX_UNIT_DISTRO" 2>&1'],
	['diagnostic of another suite', '"$native_status" unit\n', '"$native_status" integration\n'],
	['diagnostic of another row', '"$LINUX_UNIT_DISTRO" "$native_status"', 'debian "$native_status"'],
	['missing raw log capture', '2>&1 | tee "$suite_log"', '2>&1'],
	[
		'late pipeline status capture',
		'suite_pipeline_status=("${PIPESTATUS[@]}")',
		'echo ignored\n          suite_pipeline_status=("${PIPESTATUS[@]}")'
	],
	[
		'tee mistaken for native exit',
		'native_status="${suite_pipeline_status[0]}"',
		'native_status="${suite_pipeline_status[1]}"'
	],
	[
		'native exit fabricated green',
		'native_status="${suite_pipeline_status[0]}"',
		'native_status=0'
	],
	['diagnostic exit fabricated green', 'diagnostic_status=$?', 'diagnostic_status=0'],
	[
		'native failure swallowed',
		'if [[ "$native_status" -ne 0 ]]; then exit "$native_status"; fi',
		'if [[ "$native_status" -ne 0 ]]; then exit 0; fi'
	],
	[
		'tee failure swallowed',
		'if [[ "${suite_pipeline_status[1]}" -ne 0 ]]; then exit "${suite_pipeline_status[1]}"; fi',
		'true'
	],
	['diagnostic failure swallowed', 'exit "$diagnostic_status"', 'exit 0']
]) {
	const changed = distroUnitBody.replace(from, to);
	assert.notEqual(changed, distroUnitBody, what + ' must actually mutate the supervised source');
	mustCatch(what, LINUX_BOX, distroUnitBody, changed, distroUnitProblems);
}
// The Integration row keeps the same supervised form for its own suite and row.
for (const [what, from, to] of [
	['missing native Integration wrapper', DISTRO_INTEGRATION_COMMAND, 'luajit tests/run.lua'],
	[
		'Integration row running the unit suite',
		'"$LINUX_INTEGRATION_DISTRO" integration 2>&1',
		'"$LINUX_INTEGRATION_DISTRO" unit 2>&1'
	],
	[
		'foreign Integration distribution',
		'"$LINUX_INTEGRATION_DISTRO" integration 2>&1',
		'alpine integration 2>&1'
	],
	[
		'Integration diagnostic of the unit suite',
		'"$native_status" integration\n',
		'"$native_status" unit\n'
	],
	[
		'host-row Integration distro suite',
		'        if: matrix.distro\n',
		'        if: matrix.group\n'
	],
	[
		'renamed Integration evidence source',
		'        id: distro_integration\n',
		'        id: distro_unit\n'
	],
	['Integration tee failure swallowed', 'exit "$diagnostic_status"', 'exit 0']
]) {
	const changed = distroIntegrationBody.replace(from, to);
	assert.notEqual(
		changed,
		distroIntegrationBody,
		what + ' must actually mutate the Integration source'
	);
	mustCatch(what, LINUX_BOX, distroIntegrationBody, changed, distroUnitProblems);
}
mustCatch(
	'swallowed native Integration wrapper',
	LINUX_BOX,
	distroIntegrationBody,
	distroIntegrationBody.replace(
		DISTRO_INTEGRATION_COMMAND,
		DISTRO_INTEGRATION_COMMAND + ' || true'
	),
	stepProblems
);
// The diagnostic both rows share keeps its reviewed bytes.
for (const [what, from, to] of [
	['zero tests accepted', 'passed + failed <= 0', 'passed + failed < 0'],
	['duplicate summaries accepted', 'len(frames) != 1', 'len(frames) < 1'],
	['contradictory native summary accepted', '(native_status == "0" and failed != 0)', 'False'],
	['ambiguous interpreter accepted', 'len(interpreters) != 1', 'len(interpreters) < 1'],
	['evidence count without a green run', 'if native_status == "0":', 'if True:'],
	[
		'evidence count from one group',
		'output.write("passed=" + str(totals[1])',
		'output.write("passed=" + str(passed)'
	],
	[
		'integration group back in the unit suite',
		'return groups[1:] if suite',
		'return groups if suite'
	],
	['unknown suite admitted', 'if suite not in SUITES:', 'if False:']
]) {
	const changed = DISTRO_DIAGNOSTIC.replace(from, to);
	assert.notEqual(changed, DISTRO_DIAGNOSTIC, what + ' must actually mutate the diagnostic');
	assert.ok(
		distroUnitProblems(pipeline.files(), DISTRO_UNIT_HELPER, DISTRO_UNIT_RUNNER, changed).length >
			0,
		what + ' must refuse'
	);
}
// The suite selection of the helper, executed: unit keeps every group but
// integration, integration keeps that group alone, each in declared order.
{
	const lines = DISTRO_UNIT_HELPER.split('\n');
	const start = lines.indexOf('unit_groups=()');
	const end = lines.indexOf('test "${#unit_groups[@]}" -gt 0');
	assert.ok(start > 0 && end > start, 'the helper selects the suite groups in one block');
	const select = (helper, suite) => {
		const body = helper.split('\n');
		const from = body.indexOf('unit_groups=()');
		const to = body.indexOf('test "${#unit_groups[@]}" -gt 0');
		const result = spawnSync(
			bashExecutable(),
			[
				'-c',
				'set -euo pipefail\nsuite="$1"\nall_groups=(integration meta core ui)\n' +
					body.slice(from, to + 1).join('\n') +
					'\nprintf "%s\\n" "${unit_groups[@]}"',
				'distro-suite-selection',
				suite
			],
			{ encoding: 'utf8', ...BOUND }
		);
		return result.status === 0 ? result.stdout : 'refused ' + result.status;
	};
	assert.equal(select(DISTRO_UNIT_HELPER, 'unit'), 'meta\ncore\nui\n');
	assert.equal(select(DISTRO_UNIT_HELPER, 'integration'), 'integration\n');
	for (const [what, from, to] of [
		['integration kept in the unit suite', '\t\tunit/integration) ;;\n', ''],
		['unit groups in the integration suite', 'integration/integration)', 'integration/*)']
	]) {
		const changed = DISTRO_UNIT_HELPER.replace(from, to);
		assert.notEqual(changed, DISTRO_UNIT_HELPER, what + ' must actually mutate the helper');
		assert.ok(
			select(changed, 'unit') !== 'meta\ncore\nui\n' ||
				select(changed, 'integration') !== 'integration\n',
			what + ' must change the executed selection'
		);
		assert.ok(distroUnitProblems(pipeline.files(), changed).length > 0, what + ' must refuse');
	}
}

// Execute the actual diagnostic and Bash exit tail with handwritten status/log
// controls. These certify this transport, not a distro suite or native modules.
const distroControlBash = bashExecutable();
const distroControlPython = process.platform === 'win32' ? 'python' : 'python3';
const distroControlWorkspace = path.resolve(__dirname, '../..').replaceAll('\\', '/');
const distroControlRoot = fs.mkdtempSync(
	path.join(require('node:os').tmpdir(), 'ergopti-distro wrapper-')
);
try {
	const log = path.join(distroControlRoot, 'unit.log');
	const runner = path.resolve(__dirname, '../../apps/ergoptia/src/linux/tests/run.lua');
	const footer = (pipeline.runOf(distroUnitBody) ?? []).slice(-3).join('\n');
	assert.equal(
		footer,
		DISTRO_LOGGED_ENVELOPE.slice(-3).join('\n'),
		'execute the actual native/tee/diagnostic exit tail'
	);
	const frame = (modules, passed, failed) =>
		'='.repeat(40) +
		'\nOVERALL RESULTS:\n' +
		'Total modules: ' +
		modules +
		'\nPassed tests:  ' +
		passed +
		'\nFailed tests:  ' +
		failed +
		'\n' +
		'='.repeat(40) +
		'\n';
	// One log per module group of the suite, under the header the parallel
	// helper prints: the unit suite is every declared group but the first,
	// integration, which the integration suite runs alone.
	const declared = [
		...fs
			.readFileSync(path.join(path.dirname(runner), 'support', 'module_groups.lua'), 'utf8')
			.matchAll(/\{ name = "([a-z_]+)"/g)
	].map((match) => match[1]);
	assert.equal(declared[0], 'integration', 'the integration group is declared first');
	const groups = declared.slice(1);
	assert(groups.length > 1, 'the controls cover more than one module group');
	// The helper prints the admitted interpreter once, before the first group header.
	const admitted = 'LuaJIT 2.1.1761786044\n';
	const grouped = (last, order = groups, prologue = admitted) =>
		prologue +
		order
			.map(
				(name, index) =>
					'distro-unit-group ' + name + '\n' + (index === order.length - 1 ? last : frame(1, 7, 0))
			)
			.join('');
	const outputFile = path.join(distroControlRoot, 'github-output');
	const greenOutput = 'passed=' + 7 * groups.length + '\ninterpreter=LuaJIT 2.1.1761786044\n';
	for (const [what, text, native, expected, output = '', suite = 'unit'] of [
		['complete successful native log', grouped(frame(1, 7, 0)), '0', 0, greenOutput],
		['complete refused native log', grouped(frame(1, 6, 1)), '17', 0],
		['missing native summary', 'no terminal frame\n', '0', 2],
		['ungrouped native summary', frame(1, 7, 0), '0', 2],
		['duplicate native summaries', grouped(frame(1, 7, 0) + frame(1, 7, 0)), '0', 2],
		['missing native group', grouped(frame(1, 7, 0), groups.slice(0, -1)), '0', 2],
		['reordered native groups', grouped(frame(1, 7, 0), [...groups].reverse()), '0', 2],
		['zero native modules', grouped(frame(0, 7, 0)), '0', 2],
		['zero native cases', grouped(frame(1, 0, 0)), '0', 2],
		['green native exit with failed cases', grouped(frame(1, 6, 1)), '0', 2],
		['partial native frame', grouped(frame(1, 7, 0).slice(0, -42)), '0', 2],
		['unadmitted interpreter', grouped(frame(1, 7, 0), groups, ''), '0', 2],
		['two admitted interpreters', grouped(frame(1, 7, 0), groups, admitted + admitted), '0', 2],
		['PUC Lua interpreter', grouped(frame(1, 7, 0), groups, 'Lua 5.1\n'), '0', 2],
		[
			'prerelease interpreter',
			grouped(frame(1, 7, 0), groups, 'LuaJIT 2.1.0-beta3\n'),
			'0',
			0,
			'passed=' + 7 * groups.length + '\ninterpreter=LuaJIT 2.1.0-beta3\n'
		],
		// The unit rows never run the integration group; the Integration rows run it alone.
		['integration group in a unit log', grouped(frame(1, 7, 0), declared), '0', 2],
		[
			'integration suite log',
			grouped(frame(1, 9, 0), ['integration']),
			'0',
			0,
			'passed=9\ninterpreter=LuaJIT 2.1.1761786044\n',
			'integration'
		],
		[
			'unit group in an integration log',
			grouped(frame(1, 9, 0), ['integration', groups[0]]),
			'0',
			2,
			'',
			'integration'
		],
		['unit log for the integration suite', grouped(frame(1, 7, 0)), '0', 2, '', 'integration'],
		['unknown suite', grouped(frame(1, 7, 0)), '0', 2, '', 'e2e']
	]) {
		fs.writeFileSync(log, text);
		fs.writeFileSync(outputFile, '');
		const result = spawnSync(
			distroControlPython,
			[DISTRO_DIAGNOSTIC_PATH, log, runner, 'debian', native, suite],
			{
				encoding: 'utf8',
				...BOUND,
				env: { ...process.env, GITHUB_OUTPUT: outputFile }
			}
		);
		assert.equal(result.error, undefined, what);
		assert.equal(result.signal, null, what);
		assert.equal(result.status, expected, what);
		assert.equal(result.stderr, '', what);
		// Only a green, complete run hands the evidence step a count and an interpreter.
		assert.equal(fs.readFileSync(outputFile, 'utf8'), output, what + ': evidence outputs');
		const propagated = spawnSync(
			distroControlBash,
			[
				'-c',
				'set -euo pipefail\nnative_status="$1"\nsuite_pipeline_status=("$1" 0)\ndiagnostic_status="$2"\n' +
					footer,
				'distro-diagnostic-transport',
				native,
				String(result.status)
			],
			{ encoding: 'utf8', ...BOUND }
		);
		assert.equal(propagated.error, undefined, what);
		assert.equal(propagated.signal, null, what);
		assert.equal(
			propagated.status,
			native === '0' ? expected : 17,
			what + ': the actual Python outcome propagates through the real Bash tail'
		);
	}
	for (const [native, tee, diagnosticStatus, expected] of [
		[0, 0, 0, 0],
		[17, 23, 31, 17],
		[0, 23, 31, 23],
		[0, 0, 31, 31],
		[0, 23, 0, 23]
	]) {
		const result = spawnSync(
			distroControlBash,
			[
				'-c',
				'set -euo pipefail\nnative_status="$1"\nsuite_pipeline_status=("$1" "$2")\ndiagnostic_status="$3"\n' +
					footer,
				'distro-transport',
				String(native),
				String(tee),
				String(diagnosticStatus)
			],
			{ encoding: 'utf8', ...BOUND }
		);
		assert.equal(result.error, undefined);
		assert.equal(result.signal, null);
		assert.equal(
			result.status,
			expected,
			'actual Bash tail preserves native/tee/diagnostic failure precedence'
		);
	}
	// The genuine helper's unsupported-distro branch refuses before installs or
	// native module builds. Trace proves one real call through the actual pipe;
	// no fake helper or successful native-suite certificate is substituted.
	const lines = pipeline.runOf(distroUnitBody) ?? [];
	const start = lines.findIndex((line) => line === 'set +e');
	const end = lines.findIndex(
		(line, index) => index > start && line === 'native_status="${suite_pipeline_status[0]}"'
	);
	assert(start >= 0 && end > start, 'the actual supervised pipeline must be present');
	const pipe = lines.slice(start, end + 1).join('\n');
	const quote = (value) => "'" + value.replaceAll("'", "'\"'\"'") + "'";
	const script =
		'set -euo pipefail\nsuite_log=' +
		quote(log.replaceAll('\\', '/')) +
		'\n' +
		'unset BASH_XTRACEFD\nPS4="+ "\nset -x\n: "$GITHUB_WORKSPACE/tools/test/run-linux-distro-unit.sh"\n' +
		pipe +
		'\ndiagnostic_status=0\n' +
		footer;
	const result = spawnSync(distroControlBash, ['-c', script], {
		encoding: 'utf8',
		...BOUND,
		env: {
			...process.env,
			GITHUB_WORKSPACE: distroControlWorkspace,
			LINUX_UNIT_DISTRO: '__guard_unsupported__'
		},
		stdio: ['pipe', 'pipe', 'pipe']
	});
	assert.equal(result.error, undefined, 'the genuine distro runner refuses promptly');
	assert.equal(result.signal, null);
	assert.equal(
		result.status,
		1,
		'the real runner refusal propagates through tee and the actual native exit tail'
	);
	// The authored map refuses a distribution it has no archive lot for, before any container.
	assert.match(
		fs.readFileSync(log, 'utf8'),
		/Unknown Linux archive distribution: __guard_unsupported__/
	);
	// Inside a container the helper refuses an unknown distribution before installing anything.
	const helperRefusal = spawnSync(
		distroControlBash,
		[
			path.join(__dirname, 'prepare-linux-distro-unit.sh').replaceAll('\\', '/'),
			'__guard_unsupported__',
			distroControlWorkspace,
			'unit'
		],
		{ encoding: 'utf8', ...BOUND }
	);
	assert.equal(helperRefusal.status, 1, 'the genuine helper refuses an unknown distribution');
	assert.match(helperRefusal.stderr, /^Unsupported mandatory unit distribution\.$/m);
	// An unknown suite is refused by the helper before any installation and by
	// the runner before any container; a missing one cannot default.
	for (const args of [
		['debian', distroControlWorkspace, 'e2e'],
		['debian', distroControlWorkspace]
	]) {
		const refusal = spawnSync(
			distroControlBash,
			[path.join(__dirname, 'prepare-linux-distro-unit.sh').replaceAll('\\', '/'), ...args],
			{ encoding: 'utf8', ...BOUND }
		);
		assert.equal(refusal.status, 1, 'the genuine helper refuses suite ' + args[2]);
		assert.match(refusal.stderr, /Unsupported distribution suite\.|suite is required/);
	}
	const runnerRefusal = spawnSync(
		distroControlBash,
		[path.join(__dirname, 'run-linux-distro-unit.sh').replaceAll('\\', '/'), 'debian', 'e2e'],
		{ encoding: 'utf8', ...BOUND, env: { ...process.env, PATH: '/nonexistent' } }
	);
	assert.equal(
		runnerRefusal.status,
		64,
		'the runner refuses an unknown suite before node or docker'
	);
	assert.match(runnerRefusal.stderr, /^Unknown distribution suite: unit or integration\.$/m);
	// The real Bash renderer quotes this independently supplied exact path. Use
	// that primitive's spelling to handle spaces and apostrophes without admitting
	// a different helper, a guessed quote grammar, or an arbitrary helper suffix.
	// Bash 3.2 has no BASH_XTRACEFD. Ordinary stderr carries the outer trace;
	// the genuine pipeline's 2>&1 carries its helper trace into the raw log.
	// Do not also include stdout: tee copies the same raw log there.
	const traceLines = (result.stderr + fs.readFileSync(log, 'utf8')).split('\n');
	const helperPathRenderings = traceLines.filter((line) => line.startsWith('+ : '));
	assert.equal(helperPathRenderings.length, 1, 'the exact helper path has one Bash rendering');
	const helperPathRendering = helperPathRenderings[0].slice('+ : '.length);
	const calls = traceLines.filter(
		(line) =>
			line.replace(/^\++ /, '') === 'bash ' + helperPathRendering + ' __guard_unsupported__ unit'
	);
	assert.equal(calls.length, 1, 'the actual wrapped prerequisite helper executes exactly once');

	// Qualify a real tee write refusal independently of native-suite execution.
	// A controlled printf child supplies transport bytes; it is not a fake helper.
	const refusedLog = path.join(distroControlRoot, 'refused-log');
	fs.mkdirSync(refusedLog);
	const teePipe = pipe.replace(DISTRO_UNIT_COMMAND, 'printf "%s\\n" "controlled transport"');
	assert.notEqual(teePipe, pipe, 'the transport-only producer replacement must be exact');
	const teeScript =
		'set -euo pipefail\nsuite_log=' +
		quote(refusedLog.replaceAll('\\', '/')) +
		'\n' +
		'unset BASH_XTRACEFD\nPS4="+ "\nset -x\n' +
		teePipe +
		'\ndiagnostic_status=0\n' +
		footer;
	const refusedTee = spawnSync(distroControlBash, ['-c', teeScript], {
		encoding: 'utf8',
		...BOUND,
		stdio: ['pipe', 'pipe', 'pipe']
	});
	assert.equal(refusedTee.error, undefined);
	assert.equal(refusedTee.signal, null);
	assert.equal(
		refusedTee.status,
		1,
		'a real tee filesystem refusal cannot turn a successful producer green'
	);
	assert.match(
		refusedTee.stderr,
		/^\+ native_status=0$/m,
		'the actual PIPESTATUS source is successful'
	);
	assert.match(
		refusedTee.stderr,
		/^\+ exit 1$/m,
		'the genuine tee refusal reaches the actual Bash exit tail'
	);
} finally {
	fs.rmSync(distroControlRoot, { recursive: true, force: true });
}

// Package downloads have a separate clock from the unchanged native audio gate.
const LINUX_AUDIO_SETUP = 'Install native virtual audio locale prerequisites';
const LINUX_AUDIO_NATIVE = 'Parse native virtual audio state independently of user locale';
const LINUX_AUDIO_INSTALL =
	'sudo python3 "$GITHUB_WORKSPACE/tools/ci/ubuntu_apt.py" -y --no-install-recommends pulseaudio pulseaudio-utils locales language-pack-fr language-pack-de';
const LINUX_AUDIO_LOCALES = 'sudo locale-gen fr_FR.UTF-8 de_DE.UTF-8';
const LINUX_AUDIO_COMMANDS = [
	'python3 tests/hardware/core/run_system_audio_locale_receipts.py',
	'ERGOPTI_SYSTEM_TEST_LUA=lua5.4 python3 tests/hardware/core/run_system_audio_locale_receipts.py'
];

/** Keeps exact locale prerequisites outside the unchanged two-minute native budget. */
function linuxAudioPrerequisiteProblems(files) {
	const steps = files
		.filter((entry) => entry.rel === LINUX_BOX)
		.flatMap((entry) => pipeline.jobsOfText(entry.text, entry.rel))
		.filter((job) => job.id === 'e2e-linux')
		.flatMap((job) => pipeline.steps(job.body));
	const setup = steps.filter((step) => step.name === LINUX_AUDIO_SETUP);
	const native = steps.filter((step) => step.name === LINUX_AUDIO_NATIVE);
	const setupAt = steps.findIndex((step) => step.name === LINUX_AUDIO_SETUP);
	const nativeAt = steps.findIndex((step) => step.name === LINUX_AUDIO_NATIVE);
	if (setup.length !== 1 || native.length !== 1 || setupAt + 1 !== nativeAt) {
		return ['native audio needs one prerequisite step immediately before its native gate'];
	}
	const problems = [];
	for (const step of [setup[0], native[0]]) {
		if (
			pipeline.stepField(step.body, 'if') !== linuxRow(step.name, NOT_CANCELLED) ||
			pipeline.stepField(step.body, 'working-directory') !== 'apps/ergoptia/src/linux' ||
			pipeline.stepField(step.body, 'continue-on-error') !== null
		) {
			problems.push(`${step.name} must remain an unforgiven Linux harness under !cancelled()`);
		}
	}
	if (
		pipeline.stepField(setup[0].body, 'timeout-minutes') !== '20' ||
		JSON.stringify(logicalLines(setup[0].body)) !==
			JSON.stringify([LINUX_AUDIO_INSTALL, LINUX_AUDIO_LOCALES])
	) {
		problems.push(
			'native audio setup must install the exact packages/locales with its separate budget'
		);
	}
	if (
		pipeline.stepField(native[0].body, 'timeout-minutes') !== '2' ||
		JSON.stringify(logicalLines(native[0].body)) !== JSON.stringify(LINUX_AUDIO_COMMANDS)
	) {
		problems.push(
			'native audio must retain both exact interpreter invocations and its two-minute budget'
		);
	}
	return problems;
}

errors.push(...linuxAudioPrerequisiteProblems(pipeline.files()));
const linuxAudioSetupBody = pipeline.step(pipeline.job('e2e-linux'), LINUX_AUDIO_SETUP);
const linuxAudioNativeBody = pipeline.step(pipeline.job('e2e-linux'), LINUX_AUDIO_NATIVE);
for (const [what, from, to] of [
	['missing audio prerequisites', linuxAudioSetupBody, ''],
	...['pulseaudio', 'pulseaudio-utils', 'locales', 'language-pack-fr', 'language-pack-de'].map(
		(name) => [
			`missing native audio package ${name}`,
			LINUX_AUDIO_INSTALL,
			LINUX_AUDIO_INSTALL.split(' ')
				.filter((word) => word !== name)
				.join(' ')
		]
	),
	['missing native audio locale generation', LINUX_AUDIO_LOCALES, 'true'],
	...LINUX_AUDIO_COMMANDS.map((command) => [
		`missing native audio interpreter ${command}`,
		linuxAudioNativeBody,
		linuxAudioNativeBody.replace(`          ${command}\n`, '')
	]),
	[
		'changed native audio budget',
		linuxAudioNativeBody,
		linuxAudioNativeBody.replace('timeout-minutes: 2', 'timeout-minutes: 10')
	],
	[
		'shared audio setup/native clock',
		linuxAudioSetupBody,
		linuxAudioSetupBody.replace('timeout-minutes: 20', 'timeout-minutes: 2')
	],
	[
		'APT returned to native audio clock',
		linuxAudioNativeBody,
		linuxAudioNativeBody.replace(
			'        run: |\n',
			`        run: |\n          ${LINUX_AUDIO_INSTALL}\n`
		)
	],
	[
		'disabled audio setup',
		linuxAudioSetupBody,
		linuxAudioSetupBody.replace(linuxRow(LINUX_AUDIO_SETUP, NOT_CANCELLED), 'false')
	],
	[
		'forgiven audio setup',
		linuxAudioSetupBody,
		linuxAudioSetupBody + '\n        continue-on-error: true'
	],
	[
		'audio prerequisites after native execution',
		linuxAudioSetupBody + '\n\n' + linuxAudioNativeBody,
		linuxAudioNativeBody + '\n\n' + linuxAudioSetupBody
	]
]) {
	mustCatch(what, LINUX_BOX, from, to, linuxAudioPrerequisiteProblems);
}

// A disjoint mandatory cohort; literal ownership is narrower than a generic Swift filter.
const PAC_SOURCE_STEP = retainedManagedStep(
	'      - name: Qualify actual native PAC source ownership XCTest controls\n        if: ${{ !cancelled() && matrix.scenario != \'runtime\' }}\n        shell: bash\n        run: |\n          set -euo pipefail\n          test -n "$ERGOPTI_NATIVE_HTTP_PYTHON"\n          test -x "$ERGOPTI_NATIVE_HTTP_PYTHON"\n          test -z "${ERGOPTI_DEV_QUALIFICATION_PROFILE:-}"\n          transcript="$ERGOPTI_OLLAMA_BUILD_ROOT/native-pac-source-xctest.log"\n          source_receipt="$ERGOPTI_OLLAMA_BUILD_ROOT/native-pac-source-inputs.json"\n          node tools/diagnostics/native_pac_source_evidence.cjs begin "$GITHUB_SHA" "$GITHUB_RUN_ID" "$GITHUB_RUN_ATTEMPT" "$ERGOPTI_OLLAMA_EXPECTED_ARCHITECTURE" "$source_receipt"\n          set +e\n          swift test --package-path apps/ergoptia/src/macos/launcher \\\n            --scratch-path "$ERGOPTI_OLLAMA_BUILD_ROOT/swift" \\\n            --filter \'(^|[.])ManagedPACSourceTests([/.]|$)\' 2>&1 | tee "$transcript"\n          source_statuses=("${PIPESTATUS[@]}")\n          set -e\n          test "${#source_statuses[@]}" -eq 2\n          node tools/diagnostics/native_pac_source_evidence.cjs judge "$transcript" "${source_statuses[0]}" "${source_statuses[1]}" "$GITHUB_SHA" "$GITHUB_RUN_ID" "$GITHUB_RUN_ATTEMPT" "$ERGOPTI_OLLAMA_EXPECTED_ARCHITECTURE" "$source_receipt" "$ERGOPTI_OLLAMA_BUILD_ROOT/native-pac-source-verdict.json"\n        timeout-minutes: 10\n'
);
function nativePacSourceProblems(files) {
	const mac = files.find((file) => file.rel === MACOS_BOX)?.text ?? '';
	const jobs = [[macRole.body(mac, 'managed-ollama-native')]];
	const problems = [];
	if (jobs.length !== 1) return ['native-source-job'];
	const job = jobs[0][0];
	if (mac.split(PAC_SOURCE_STEP).length !== 2 || job.split(PAC_SOURCE_STEP).length !== 2)
		problems.push('native-source-exact-step');
	const sdk = job.indexOf(
		'      - name: Qualify actual SDK accepted-owner and deadline XCTest controls\n'
	);
	const source = job.indexOf(PAC_SOURCE_STEP);
	const pac = job.indexOf('      - name: Qualify actual native PAC and WPAD XCTest controls\n');
	if (sdk < 0 || source <= sdk || pac <= source) problems.push('native-source-order');
	for (const name of [
		'native-pac-source-xctest.log',
		'native-pac-source-inputs.json',
		'native-pac-source-verdict.json'
	]) {
		const line = `            \${{ env.ERGOPTI_OLLAMA_BUILD_ROOT }}/${name}`;
		if (job.split('\n').filter((actual) => actual === line).length !== 1)
			problems.push('native-source-retained-' + name);
	}
	return problems;
}
errors.push(...nativePacSourceProblems(pipeline.files()));
// The actual raw Source10 condition remains mandatory after the retired fast route.
const rawSourceFiles = require('./ci-pipeline.cjs').files();
const rawSourceStep = PAC_SOURCE_STEP;
assert.doesNotThrow(() => pipeline.validateRaw(rawSourceFiles));
for (const [replacement, error] of [
	[
		'',
		/\[ci-pipeline\] no step named 'Qualify actual native PAC source ownership XCTest controls'/
	],
	[
		rawSourceStep + rawSourceStep,
		/\[ci-pipeline\] step 'Qualify actual native PAC source ownership XCTest controls' appears 2 times in one job/
	],
	[
		rawSourceStep.replace(
			'if: ' +
				macRole.condition(
					'managed-ollama-native',
					"${{ !cancelled() && matrix.scenario != 'runtime' }}"
				),
			'if: false'
		),
		/\[ci-full-default\].*full step condition/
	],
	[
		rawSourceStep.replace(
			'if: ' +
				macRole.condition(
					'managed-ollama-native',
					"${{ !cancelled() && matrix.scenario != 'runtime' }}"
				),
			'if: ${{ success() }}'
		),
		/\[ci-full-default\].*full step condition/
	]
]) {
	const changed = rawSourceFiles.map((file) =>
		file.rel === MACOS_BOX ? { ...file, text: file.text.replace(rawSourceStep, replacement) } : file
	);
	assert.notDeepEqual(changed, rawSourceFiles);
	assert.throws(() => pipeline.fromFiles(changed), error);
}
console.log('PASS: exact Source10 raw condition controls=5; native execution unqualified.');
for (const [name, changed] of [
	['missing source step', ''],
	['duplicate source step', PAC_SOURCE_STEP + PAC_SOURCE_STEP],
	[
		'skipped source step',
		PAC_SOURCE_STEP.replace(
			'if: ' +
				macRole.condition(
					'managed-ollama-native',
					"${{ !cancelled() && matrix.scenario != 'runtime' }}"
				),
			'if: false'
		)
	],
	['ignored source child status', PAC_SOURCE_STEP.replace('"${source_statuses[0]}"', '"0"')],
	['ignored source capture status', PAC_SOURCE_STEP.replace('"${source_statuses[1]}"', '"0"')],
	['foreign source run', PAC_SOURCE_STEP.replace('"$GITHUB_RUN_ID"', '"foreign"')],
	['foreign source attempt', PAC_SOURCE_STEP.replace('"$GITHUB_RUN_ATTEMPT"', '"1"')],
	[
		'source verdict before capture closure',
		PAC_SOURCE_STEP.replace('source_statuses=("${PIPESTATUS[@]}")', 'source_statuses=(0 0)')
	]
])
	mustCatch(name, MACOS_BOX, PAC_SOURCE_STEP, changed, nativePacSourceProblems);
for (const name of [
	'native-pac-source-xctest.log',
	'native-pac-source-inputs.json',
	'native-pac-source-verdict.json'
]) {
	const line = `            \${{ env.ERGOPTI_OLLAMA_BUILD_ROOT }}/${name}\n`;
	mustCatch('missing retained ' + name, MACOS_BOX, line, '', nativePacSourceProblems);
}

// Actual begin/judge over a private tracked checkout. These are constructed
// XCTest frames, not an execution or a qualification of native Swift controls.
function checkNativePacSourceReceipts() {
	const os = require('node:os');
	const reader = require('../diagnostics/native_pac_source_evidence.cjs');
	const repository = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-source-receipt-'));
	const root = path.resolve(__dirname, '../..');
	const git = (args) => {
		const result = spawnSync('git', args, { cwd: repository, encoding: 'utf8' });
		assert.equal(result.status, 0, result.stderr);
		return result.stdout.trim();
	};
	const write = (relative, bytes) => {
		const file = path.join(repository, relative);
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, bytes);
	};
	const methods = [
		'testStrictUTF8AndBOMAdmission',
		'testStrictUTF16RejectsMalformedSurrogatesAndNUL',
		'testAuthorityScopeIncludesCanonicalSchemeHostEffectivePort',
		'testBindingEscapesRequestDataAndRefusesInvalidSource',
		'testRealPACSourceDecodersRetireEverySession',
		'testRealPACSourceStatusSizeAndEncodingRefusalsRetire',
		'testRealPACSourceRedirectsHaveFreshCredentialFreeOwners',
		'testRealPACSourceTrustAnchorsPreserveHostnameAndDowngradeRefusal',
		'testRealPACSourceDeadlineRefusesAndRetiresBeforeReplacement',
		'testOriginalLookupBudgetIncludesSettingsPreparation'
	];
	let count = 0;
	try {
		const tests = 'apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/';
		for (const suite of [
			'ManagedPACSourceTests',
			'ReleaseArchiveStagingTests',
			'SparkleArchiveUpdateAcceptanceTests',
			'HomebrewArchiveAcceptanceTests'
		]) {
			const relative = tests + suite + '.swift';
			write(relative, fs.readFileSync(path.join(root, relative)));
		}
		for (const relative of [
			'apps/ergoptia/src/_shared/core/network/data/proxy_policy.json',
			'apps/ergoptia/src/macos/tests/support/core/native_pac_source_fixture.py',
			'tools/diagnostics/native_pac_source_evidence.cjs',
			'tools/diagnostics/swift_xctest_evidence.cjs'
		])
			write(relative, fs.readFileSync(path.join(root, relative)));
		git(['init', '-q']);
		git(['add', '--', '.']);
		git([
			'-c',
			'user.name=Source receipt control',
			'-c',
			'user.email=source-control@example.invalid',
			'commit',
			'-qm',
			'Private source-receipt control'
		]);
		const candidate = git(['rev-parse', 'HEAD']);
		const epoch = [candidate, '123', '2', 'arm64'];
		const before = path.join(repository, 'before.json'),
			capture = path.join(repository, 'capture.log');
		assert.equal(reader.main(['begin', ...epoch, before], repository), 0);
		count++;
		const lines = [
			"Test Suite 'Selected tests' started at 2026-10-09",
			"Test Suite 'ErgoptiPlusPackageTests.xctest' started at 2026-10-09",
			"Test Suite 'ManagedPACSourceTests' started at 2026-10-09"
		];
		for (const method of methods) {
			lines.push(
				`Test Case '-[ErgoptiPlusTests.ManagedPACSourceTests ${method}]' started.`,
				`Test Case '-[ErgoptiPlusTests.ManagedPACSourceTests ${method}]' passed (0.1 seconds).`
			);
		}
		for (const suite of [
			'ManagedPACSourceTests',
			'ErgoptiPlusPackageTests.xctest',
			'Selected tests'
		])
			lines.push(
				`Test Suite '${suite}' passed at 2026-10-09`,
				'Executed 10 tests, with 0 failures (0 unexpected) in 1 seconds'
			);
		const transcript = lines.join('\n') + '\n';
		write('capture.log', transcript);
		let serial = 0;
		const judge = (fields = epoch, statuses = ['0', '0']) =>
			reader.main(
				[
					'judge',
					capture,
					...statuses,
					...fields,
					before,
					path.join(repository, `verdict-${serial++}.json`)
				],
				repository
			);
		assert.equal(judge(), 0);
		count++;
		for (const [index, value] of [
			[0, '0'.repeat(40)],
			[1, '124'],
			[2, '3'],
			[3, 'amd64']
		]) {
			const changed = [...epoch];
			changed[index] = value;
			assert.notEqual(judge(changed), 0);
			count++;
		}
		for (const statuses of [
			['1', '0'],
			['0', '1']
		]) {
			assert.notEqual(judge(epoch, statuses), 0);
			count++;
		}
		for (const method of methods) {
			write('capture.log', transcript.replace(` ${method}]' passed`, ` ${method}]' skipped`));
			assert.notEqual(judge(), 0);
			count++;
		}
		write('capture.log', transcript);
		const policy = 'apps/ergoptia/src/_shared/core/network/data/proxy_policy.json';
		const original = fs.readFileSync(path.join(repository, policy));
		write(policy, Buffer.concat([original, Buffer.from('\n')]));
		assert.notEqual(judge(), 0);
		count++;
		write(policy, original);
		const unbound = 'apps/ergoptia/src/macos/launcher/Sources/ErgoptiPlus/Unbound.swift';
		write(unbound, '// unbound\n');
		assert.notEqual(judge(), 0);
		count++;
		fs.unlinkSync(path.join(repository, unbound));
		fs.unlinkSync(capture);
		const symlinkCaseRuns = canRunSymlinkCase(
			'native PAC source receipt refuses a symlinked capture'
		);
		if (symlinkCaseRuns) {
			fs.symlinkSync(before, capture);
			assert.notEqual(judge(), 0);
			count++;
			fs.unlinkSync(capture);
		}
		write('capture.log', Buffer.from([0xff]));
		assert.notEqual(judge(), 0);
		count++;
		const expected = symlinkCaseRuns ? 22 : 21;
		assert.equal(count, expected);
		console.log(
			`PASS: native PAC source receipt controls=${expected}; constructed transcripts/native execution unqualified.`
		);
	} finally {
		fs.rmSync(repository, { recursive: true, force: true });
	}
}
checkNativePacSourceReceipts();

// Saved simultaneous actions must follow both unchanged kernel prerequisites.
const LINUX_SIMULTANEOUS_HARNESS = 'apps/ergoptia/src/linux/tests/hardware/run_daemon_live.sh';
const LINUX_SIMULTANEOUS_COMMAND =
	'python3 tests/hardware/core/run_native_subreaper.py luajit tests/hardware/run_simultaneous_configuration_real.lua';
const LINUX_SIMULTANEOUS_ENVELOPE = [
	'luajit tests/hardware/run_modifier_custody.lua',
	'CUSTODY=$?',
	'if [ "${CUSTODY}" = "0" ]; then',
	'python3 tests/hardware/core/run_native_subreaper.py luajit tests/hardware/core/run_input_owner_real.lua',
	'CUSTODY=$?',
	'fi',
	'if [ "${CUSTODY}" = "0" ]; then',
	'if [ "${GITHUB_ACTIONS:-}" = true ]; then',
	'mode=full',
	'if [ -z "${RUNNER_TEMP:-}" ]; then CUSTODY=2; fi',
	'receipt="${RUNNER_TEMP:-}/stable-linux-simultaneous-native.json"',
	'if [ "$CUSTODY" = "0" ]; then',
	'node ../../../../tools/ci/dev-release-qualification.cjs --scope linux-simultaneous-native --receipt "$receipt" || CUSTODY=$?',
	'fi',
	'if [ "$CUSTODY" = "0" ]; then',
	'mode="$(node ../../../../tools/ci/dev-release-qualification.cjs --scope linux-simultaneous-native --validate-scope-receipt "$receipt")" || CUSTODY=$?',
	'fi',
	'else',
	'mode=full',
	'fi',
	'if [ "$CUSTODY" != "0" ]; then',
	': # The existing owned-host failure enclosure below performs cleanup.',
	'elif [ "$mode" = deferred ]; then',
	"echo '[DEFERRED] linux-simultaneous-native: qualified=false; saved-configuration supplement not executed.'",
	'elif [ "$mode" = full ]; then',
	LINUX_SIMULTANEOUS_COMMAND,
	'CUSTODY=$?',
	'else',
	'CUSTODY=2',
	'fi',
	'fi',
	'if [ "${CUSTODY}" != "0" ]; then',
	'kill ${PIDS} 2>/dev/null',
	'exit "${CUSTODY}"',
	'fi'
];

const LINUX_SIMULTANEOUS_STEP = 'The whole daemon, live — a trigger typed, a tray shown';
const LINUX_SIMULTANEOUS_ENV = [
	'GITHUB_ACTIONS',
	'GITHUB_REPOSITORY',
	'GITHUB_EVENT_NAME',
	'GITHUB_REF',
	'GITHUB_SHA',
	'RUNNER_TEMP',
	'ERGOPTI_DEV_RELEASE_RELEASE',
	'ERGOPTI_DEV_RELEASE_PRERELEASE',
	'ERGOPTI_DEV_RELEASE_CHANNEL',
	'ERGOPTI_DEV_RELEASE_TAG',
	'ERGOPTI_DEV_RELEASE_VERSION'
];
const LINUX_SIMULTANEOUS_SOURCE_ENTRY =
	'sudo env \\\n' +
	LINUX_SIMULTANEOUS_ENV.map((key) => '            ' + key + '="$' + key + '" \\\n').join('') +
	`            bash ${LINUX_SIMULTANEOUS_HARNESS}`;
const LINUX_SIMULTANEOUS_ENTRY = `bash ${LINUX_SIMULTANEOUS_HARNESS}`;
// The packages install in their own step just before, under the install budget.
const LINUX_SIMULTANEOUS_INSTALL_STEP = `Install prerequisites for ${LINUX_SIMULTANEOUS_STEP}`;
const LINUX_SIMULTANEOUS_INSTALL_WORKFLOW = [
	'sudo python3 "$GITHUB_WORKSPACE/tools/ci/ubuntu_apt.py" -y --no-install-recommends at-spi2-core openbox python3-gi gir1.2-gtk-3.0 \\',
	'  dbus-x11 xvfb x11-xkb-utils libayatana-appindicator3-1 lua-luv lua-lgi xclip'
];
const LINUX_SIMULTANEOUS_NATIVE_WORKFLOW = [
	'sudo modprobe uinput',
	'sudo env \\',
	'  GITHUB_ACTIONS="$GITHUB_ACTIONS" \\',
	'  GITHUB_REPOSITORY="$GITHUB_REPOSITORY" \\',
	'  GITHUB_EVENT_NAME="$GITHUB_EVENT_NAME" \\',
	'  GITHUB_REF="$GITHUB_REF" \\',
	'  GITHUB_SHA="$GITHUB_SHA" \\',
	'  RUNNER_TEMP="$RUNNER_TEMP" \\',
	'  ERGOPTI_DEV_RELEASE_RELEASE="$ERGOPTI_DEV_RELEASE_RELEASE" \\',
	'  ERGOPTI_DEV_RELEASE_PRERELEASE="$ERGOPTI_DEV_RELEASE_PRERELEASE" \\',
	'  ERGOPTI_DEV_RELEASE_CHANNEL="$ERGOPTI_DEV_RELEASE_CHANNEL" \\',
	'  ERGOPTI_DEV_RELEASE_TAG="$ERGOPTI_DEV_RELEASE_TAG" \\',
	'  ERGOPTI_DEV_RELEASE_VERSION="$ERGOPTI_DEV_RELEASE_VERSION" \\',
	`  ${LINUX_SIMULTANEOUS_ENTRY}`
];

/** Binds the inspected harness to its mandatory existing native workflow call. */
function linuxSimultaneousWorkflowProblems(files) {
	try {
		pipeline.fromFiles(files);
	} catch {
		return ['Linux raw workflow admission refused'];
	}
	const all = files
		.filter((entry) => entry.rel === LINUX_BOX)
		.flatMap((entry) => pipeline.jobsOfText(entry.text, entry.rel))
		.filter((job) => job.id === 'e2e-linux')
		.flatMap((job) => pipeline.steps(job.body));
	const at = all.findIndex((step) => step.name === LINUX_SIMULTANEOUS_STEP);
	const install = all.findIndex((step) => step.name === LINUX_SIMULTANEOUS_INSTALL_STEP);
	if (all.filter((step) => step.name === LINUX_SIMULTANEOUS_STEP).length !== 1)
		return ['Linux needs exactly one whole-daemon native step'];
	if (
		all.filter((step) => step.name === LINUX_SIMULTANEOUS_INSTALL_STEP).length !== 1 ||
		install !== at - 1
	)
		return ['Linux whole-daemon packages install in one step just before it'];
	/** Whether a step keeps the qualified wrapper, its row, budget and failure. */
	const fits = (step, original, budget) => {
		try {
			require('./ci-linux-qualified-run.cjs').assertLinuxQualifiedRun(
				(pipeline.runOf(step.body) ?? []).filter((line) => !line.trimStart().startsWith('#')),
				original
			);
		} catch {
			return false;
		}
		return (
			pipeline.stepField(step.body, 'if') === linuxRow(step.name, NOT_CANCELLED) &&
			pipeline.stepField(step.body, 'timeout-minutes') === budget &&
			pipeline.stepField(step.body, 'continue-on-error') === null
		);
	};
	if (
		!fits(all[install], LINUX_SIMULTANEOUS_INSTALL_WORKFLOW, '20') ||
		!fits(all[at], LINUX_SIMULTANEOUS_NATIVE_WORKFLOW, '6')
	) {
		return [
			'Linux whole-daemon enrollment must retain its prerequisites, exact call and failure budget'
		];
	}
	return [];
}

// Inspect the raw wrapper only after the strict full graph admits it.
const linuxSimultaneousRawFiles = pipeline.rawFiles();
errors.push(...linuxSimultaneousWorkflowProblems(linuxSimultaneousRawFiles));
const linuxSimultaneousRawJob = pipeline
	.jobsOfText(linuxSimultaneousRawFiles.find((file) => file.rel === LINUX_BOX).text, LINUX_BOX)
	.find((job) => job.id === 'e2e-linux');
const linuxSimultaneousStepBody = pipeline.step(
	linuxSimultaneousRawJob.body,
	LINUX_SIMULTANEOUS_STEP
);
const linuxSimultaneousInstallBody = pipeline.step(
	linuxSimultaneousRawJob.body,
	LINUX_SIMULTANEOUS_INSTALL_STEP
);
let linuxSimultaneousWorkflowRefusals = 0;
for (const [what, from, to, target] of [
	['omitted live harness', LINUX_SIMULTANEOUS_SOURCE_ENTRY, 'true'],
	[
		'redirected live harness',
		LINUX_SIMULTANEOUS_SOURCE_ENTRY,
		`${LINUX_SIMULTANEOUS_SOURCE_ENTRY} --skip`
	],
	[
		'forgiven live harness',
		LINUX_SIMULTANEOUS_SOURCE_ENTRY,
		`${LINUX_SIMULTANEOUS_SOURCE_ENTRY} || true`
	],
	['disabled live step', linuxRow(LINUX_SIMULTANEOUS_STEP, NOT_CANCELLED), '${{ false }}'],
	['every matrix row', linuxRow(LINUX_SIMULTANEOUS_STEP, NOT_CANCELLED), NOT_CANCELLED],
	['changed live budget', 'timeout-minutes: 6', 'timeout-minutes: 12'],
	[
		'forgiven live step',
		'timeout-minutes: 6',
		'timeout-minutes: 6\n        continue-on-error: true'
	],
	['missing native uinput prerequisite', 'sudo modprobe uinput', 'true'],
	[
		'missing native dependencies',
		'--no-install-recommends at-spi2-core',
		'--no-install-recommends',
		'install'
	],
	['missing X11 clipboard prerequisite', 'lua-lgi xclip', 'lua-lgi', 'install'],
	[
		'disabled install step',
		linuxRow(LINUX_SIMULTANEOUS_INSTALL_STEP, NOT_CANCELLED),
		'${{ false }}',
		'install'
	],
	['missing strict wrapper status', 'set -euo pipefail', 'set +e'],
	[
		'wrong workflow selection scope',
		'--scope linux-e2e-suite --receipt',
		'--scope linux-simultaneous-native --receipt'
	],
	[
		'fabricated workflow disposition',
		'mode="$(node tools/ci/dev-release-qualification.cjs --scope linux-e2e-suite --validate-scope-receipt "$receipt")"',
		'mode=deferred'
	],
	['false workflow native credit', 'qualified=false', 'qualified=true'],
	['workflow full branch disabled', 'elif [ "$mode" = full ]; then', 'elif false; then'],
	['unknown workflow mode forgiven', 'exit 1', 'exit 0'],
	['sudo environment omitted', 'sudo env \\', 'sudo \\'],
	['sudo current source omitted', 'GITHUB_SHA="$GITHUB_SHA"', 'GITHUB_SHA=unbound'],
	[
		'sudo policy context omitted',
		'ERGOPTI_DEV_RELEASE_VERSION="$ERGOPTI_DEV_RELEASE_VERSION"',
		'ERGOPTI_DEV_RELEASE_VERSION=unbound'
	],
	['sudo receipt root omitted', 'RUNNER_TEMP="$RUNNER_TEMP"', 'RUNNER_TEMP=/unrelated']
]) {
	const body = target === 'install' ? linuxSimultaneousInstallBody : linuxSimultaneousStepBody;
	assert.ok(body.includes(from), `${what}: causal preimage must exist`);
	assert.equal(body.split(from).length, 2, `${what}: one step-local target`);
	const changed = linuxSimultaneousRawFiles.map((entry) => ({
		...entry,
		text: entry.rel === LINUX_BOX ? entry.text.replace(body, body.replace(from, to)) : entry.text
	}));
	assert.ok(
		linuxSimultaneousWorkflowProblems(changed).length > 0,
		`${what} must refuse enrollment`
	);
	linuxSimultaneousWorkflowRefusals++;
}
assert.equal(linuxSimultaneousWorkflowRefusals, 21);

/** Retains exact ordered native calls, status admission and failing teardown. */
function linuxSimultaneousEnrollmentProblems(source) {
	const body = `        run: |\n${source
		.split('\n')
		.map((line) => `          ${line}`)
		.join('\n')}`;
	const lines = logicalLines(body).filter((line) => line !== '');
	const first = LINUX_SIMULTANEOUS_ENVELOPE[0];
	const phase = 'LLM_READY="$(mktemp -u)"';
	const at = lines.indexOf(first);
	const end = lines.indexOf(phase);
	if (
		at < 0 ||
		end <= at ||
		lines.filter((line) => line === phase).length !== 1 ||
		JSON.stringify(lines.slice(at, end)) !== JSON.stringify(LINUX_SIMULTANEOUS_ENVELOPE)
	) {
		return ['Linux simultaneous configuration needs the complete ordered native custody envelope'];
	}
	for (const command of [first, LINUX_SIMULTANEOUS_ENVELOPE[3], LINUX_SIMULTANEOUS_COMMAND]) {
		if (lines.filter((line) => line === command).length !== 1) {
			return ['each mandatory Linux native command must execute exactly once in its envelope'];
		}
	}
	// A closed prefix prevents an enclosing function, false branch or quote from
	// turning the otherwise exact sequence into unexecuted source text.
	const raw = source.split('\n');
	const start = raw.findIndex((line) => line.trim() === first);
	for (const input of [source, `${raw.slice(0, start).join('\n')}\n`]) {
		const syntax = spawnSync(bashExecutable(), ['-n'], { input, encoding: 'utf8' });
		if (syntax.error || syntax.signal || syntax.status !== 0) {
			return ['Linux native envelope needs valid shell syntax and a closed top-level prefix'];
		}
	}
	return [];
}

// This enrollment guard owns the raw saved-selection protocol. Its full
// projection is inspected separately below; projection cannot replace policy
// admission and its failure/cleanup assertions with the native command alone.
const linuxSimultaneousHarness = fs.readFileSync(
	path.resolve(__dirname, '../..', LINUX_SIMULTANEOUS_HARNESS),
	'utf8'
);
errors.push(...linuxSimultaneousEnrollmentProblems(linuxSimultaneousHarness));
const linuxSimultaneousBlock = LINUX_SIMULTANEOUS_ENVELOPE.slice(6, -4).join('\n');
const linuxSimultaneousNormalized = linuxSimultaneousHarness
	.split('\n')
	.map((line) => line.trim())
	.join('\n');
assert.equal(
	linuxSimultaneousEnrollmentProblems(
		linuxSimultaneousHarness + '\n# A separate owner may add post-native setup here.\n'
	).length,
	0,
	'additive owner work outside the executable native envelope must remain permitted'
);
let linuxSimultaneousEnvelopeRefusals = 0;
for (const [what, from, to] of [
	['old harness omits the supplement', linuxSimultaneousBlock, ''],
	[
		'duplicate supplement',
		linuxSimultaneousBlock,
		`${linuxSimultaneousBlock}\n${linuxSimultaneousBlock}`
	],
	['disabled supplement', linuxSimultaneousBlock, linuxSimultaneousBlock.replace('= "0"', '= "1"')],
	[
		'wrong native helper',
		LINUX_SIMULTANEOUS_COMMAND,
		LINUX_SIMULTANEOUS_COMMAND.replace('run_simultaneous_configuration_real', 'run_daemon_live')
	],
	['broadened native command', LINUX_SIMULTANEOUS_COMMAND, `${LINUX_SIMULTANEOUS_COMMAND} --skip`],
	['forgiven native failure', LINUX_SIMULTANEOUS_COMMAND, `${LINUX_SIMULTANEOUS_COMMAND} || true`],
	[
		'uncaptured supplement status',
		linuxSimultaneousBlock,
		linuxSimultaneousBlock.replace(
			`${LINUX_SIMULTANEOUS_COMMAND}\nCUSTODY=$?`,
			`${LINUX_SIMULTANEOUS_COMMAND}\nCUSTODY=0`
		)
	],
	['missing old input owner', LINUX_SIMULTANEOUS_ENVELOPE[3], 'true'],
	[
		'changed native deadline wrapper',
		LINUX_SIMULTANEOUS_COMMAND,
		LINUX_SIMULTANEOUS_COMMAND.replace(
			'run_native_subreaper.py',
			'run_native_subreaper.py --timeout 80'
		)
	],
	['supplement before old input owner', LINUX_SIMULTANEOUS_ENVELOPE[3], LINUX_SIMULTANEOUS_COMMAND],
	['forgiven final failure', 'exit "${CUSTODY}"', 'exit 0'],
	['missing failure cleanup', 'kill ${PIDS} 2>/dev/null', 'true'],
	[
		'hidden in a false branch',
		LINUX_SIMULTANEOUS_ENVELOPE[0],
		`if false; then\n${LINUX_SIMULTANEOUS_ENVELOPE[0]}`
	],
	['only a commented supplement', LINUX_SIMULTANEOUS_COMMAND, `# ${LINUX_SIMULTANEOUS_COMMAND}`],
	['missing CI identity gate', '${GITHUB_ACTIONS:-}', '${UNBOUND_ACTIONS:-}'],
	['missing receipt root refusal', 'if [ -z "${RUNNER_TEMP:-}" ]; then CUSTODY=2; fi', 'true'],
	[
		'wrong saved selection scope',
		'--scope linux-simultaneous-native --receipt',
		'--scope linux-e2e-suite --receipt'
	],
	[
		'forgiven saved selection failure',
		'--receipt "$receipt" || CUSTODY=$?',
		'--receipt "$receipt" || true'
	],
	[
		'fabricated saved disposition',
		'mode="$(node ../../../../tools/ci/dev-release-qualification.cjs --scope linux-simultaneous-native --validate-scope-receipt "$receipt")" || CUSTODY=$?',
		'mode=deferred'
	],
	[
		'forgiven saved receipt failure',
		'--validate-scope-receipt "$receipt")" || CUSTODY=$?',
		'--validate-scope-receipt "$receipt")" || true'
	],
	['false saved native credit', 'qualified=false', 'qualified=true'],
	['saved full branch disabled', 'elif [ "$mode" = full ]; then', 'elif false; then'],
	['unknown saved mode forgiven', 'else\nCUSTODY=2\nfi', 'else\nCUSTODY=0\nfi']
]) {
	assert.ok(linuxSimultaneousNormalized.includes(from), `${what}: causal preimage must exist`);
	assert.ok(
		linuxSimultaneousEnrollmentProblems(linuxSimultaneousNormalized.replace(from, to)).length > 0,
		`${what} must refuse native qualification`
	);
	linuxSimultaneousEnvelopeRefusals++;
}
assert.equal(linuxSimultaneousEnvelopeRefusals, 23);
console.log(
	`PASS: Linux simultaneous wiring ${linuxSimultaneousWorkflowRefusals} workflow and ${linuxSimultaneousEnvelopeRefusals} custody-envelope refusals; native execution unqualified.`
);

// The separate full projection must preserve every executable native command
// and its failing custody status after strict raw scope admission.
const linuxSimultaneousProjected =
	require('./fixtures/ci-scoped-full-branches.cjs').projectLinuxHarness(linuxSimultaneousHarness);
const LINUX_SIMULTANEOUS_FULL_ENVELOPE = [
	LINUX_SIMULTANEOUS_ENVELOPE[0],
	'CUSTODY=$?',
	'if [ "${CUSTODY}" = "0" ]; then',
	LINUX_SIMULTANEOUS_ENVELOPE[3],
	'CUSTODY=$?',
	'fi',
	'if [ "${CUSTODY}" = "0" ]; then',
	LINUX_SIMULTANEOUS_COMMAND,
	'CUSTODY=$?',
	'fi',
	'if [ "${CUSTODY}" != "0" ]; then',
	'kill ${PIDS} 2>/dev/null',
	'exit "${CUSTODY}"',
	'fi'
];
function linuxSimultaneousProjectedProblems(source) {
	const lines = logicalLines(
		`        run: |\n${source
			.split('\n')
			.map((line) => `          ${line}`)
			.join('\n')}`
	).filter((line) => line !== '');
	const at = lines.indexOf(LINUX_SIMULTANEOUS_ENVELOPE[0]);
	const end = lines.indexOf('LLM_READY="$(mktemp -u)"');
	return at >= 0 &&
		end > at &&
		JSON.stringify(lines.slice(at, end)) === JSON.stringify(LINUX_SIMULTANEOUS_FULL_ENVELOPE)
		? []
		: ['full native projection must preserve the ordered custody commands and failure cleanup'];
}
assert.equal(linuxSimultaneousProjectedProblems(linuxSimultaneousProjected).length, 0);
for (const [name, from, to] of [
	['missing full native command', LINUX_SIMULTANEOUS_COMMAND, 'true'],
	[
		'forgiven full native command',
		LINUX_SIMULTANEOUS_COMMAND,
		`${LINUX_SIMULTANEOUS_COMMAND} || true`
	],
	['forgiven full custody status', 'exit "${CUSTODY}"', 'exit 0']
]) {
	assert.ok(linuxSimultaneousProjected.includes(from), `${name}: causal preimage exists`);
	assert.ok(
		linuxSimultaneousProjectedProblems(linuxSimultaneousProjected.replace(from, to)).length > 0,
		`${name} must refuse full native qualification`
	);
}

// The temporary Mac exception still requires closed context and retained gates.
require('./test-macos-dev-qualification-deferral.cjs').run({ includeLeafControls: false });

// GitHub Pages reads the domain from the deployed root after each replacement.
const siteRoot = path.resolve(__dirname, '../..');
assert.equal(
	fs.readFileSync(path.join(siteRoot, 'apps/site/src/web/static/CNAME'), 'utf8'),
	'ergopti.fr\n'
);
const siteWorkflow = fs.readFileSync(
	path.join(siteRoot, '.github/workflows/deploy-site.yml'),
	'utf8'
);
assert.deepEqual(
	siteDeploymentProblems(siteWorkflow),
	[],
	'only tested production bytes reach Pages'
);
// actions/download-artifact v4/src/download-artifact.ts:42,162–165.
// ID selection does not set the named single-artifact flag.
for (const job of Object.values(YAML.parse(siteWorkflow).jobs)) {
	for (const step of job.steps.filter((row) => row.with?.['artifact-ids'])) {
		const inputs = { name: step.with.name, mergeMultiple: step.with['merge-multiple'] };
		const resolvedPath = step.with.path;
		const artifact = { name: 'selected-artifact' };
		const isSingleArtifactDownload = !!inputs.name;
		const destination =
			isSingleArtifactDownload || inputs.mergeMultiple
				? resolvedPath
				: path.join(resolvedPath, artifact.name);
		assert.equal(
			destination,
			resolvedPath,
			'one admitted ID must extract exactly where verify reads'
		);
		assert.notEqual(path.join(resolvedPath, artifact.name), resolvedPath);
	}
}
for (const [label, from, to] of SITE_DEPLOY_REFUSALS) {
	assert.equal(siteWorkflow.split(from).length, 2, label + ' has one real source seam');
	assert.ok(siteDeploymentProblems(siteWorkflow.replace(from, () => to)).length > 0, label);
}

// Current read-only number-row cohort is mandatory independently of full package prerequisites.
const NUMBER_ROW_NATIVE_STEP = retainedManagedStep(
	'      - name: Qualify actual selected number-row Carbon XCTest controls\n        if: ${{ !cancelled() && matrix.scenario != \'runtime\' }}\n        shell: bash\n        run: |\n          set -euo pipefail\n          evidence="$RUNNER_TEMP/number-row-source-evidence"\n          mkdir "$evidence"\n          transcript="$evidence/number-row-xctest.log"\n          source="apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/NumberRowSourceProbeTests.swift"\n          producer="apps/ergoptia/src/macos/launcher/Sources/ErgoptiPlus/NumberRowSourceProbe.swift"\n          test "$(git rev-parse HEAD)" = "$GITHUB_SHA"\n          git show "$GITHUB_SHA:$source" | cmp - "$source"\n          git show "$GITHUB_SHA:$producer" | cmp - "$producer"\n          cp "$source" "$evidence/NumberRowSourceProbeTests.swift"\n          cp "$producer" "$evidence/NumberRowSourceProbe.swift"\n          printf \'%s\\n\' "$GITHUB_SHA" > "$evidence/tested-sha.txt"\n          export ERGOPTI_TIS_EVIDENCE_DIR="$(mktemp -d "$evidence/tis-session.XXXXXX")"\n          export ERGOPTI_TIS_EVIDENCE_SESSION="$(node -e \'process.stdout.write(require("node:crypto").randomBytes(32).toString("hex"))\')"\n          # The text-input agents bracket the selecting cohort so a refused\n          # selection receipt names whether com.apple.tsm.uiserver\'s owner ran.\n          bash tools/diagnostics/macos_text_input_agents.sh "$evidence/text-input-agents.txt" before\n          set +e\n          script -q /dev/null swift test --package-path apps/ergoptia/src/macos/launcher \\\n            --scratch-path "$ERGOPTI_OLLAMA_BUILD_ROOT/swift" \\\n            --filter \'(^|[.])NumberRowSourceProbeTests([/.]|$)\' 2>&1 | tee "$transcript"\n          number_row_statuses=("${PIPESTATUS[@]}")\n          set -e\n          bash tools/diagnostics/macos_text_input_agents.sh "$evidence/text-input-agents.txt" after\n          # Names the text-input state and selection timeline of a refusal; never the verdict.\n          python3 tools/diagnostics/macos_tsm_refusal.py --log "$transcript" --agents "$evidence/text-input-agents.txt" --receipt "$evidence/tsm-refusal.json" --tis-session "$ERGOPTI_TIS_EVIDENCE_DIR"\n          test "${#number_row_statuses[@]}" -eq 2\n          set +e\n          python3 tools/diagnostics/keyboard_geometry_xctest_receipt.py \\\n            --class NumberRowSourceProbeTests --source "$evidence/NumberRowSourceProbeTests.swift" \\\n            --log "$transcript" --receipt "$evidence/number-row-verdict.json" \\\n            --test-exit "${number_row_statuses[0]}" --capture-exit "${number_row_statuses[1]}"\n          number_row_receipt_status=$?\n          node - "$evidence/number-row-verdict.json" "$ERGOPTI_TIS_EVIDENCE_DIR" "$ERGOPTI_TIS_EVIDENCE_SESSION" <<\'NODE\'\n          const fs = require(\'node:fs\');\n          const transport = require(\'./tools/diagnostics/tis_evidence_transport.cjs\');\n          const receipt = JSON.parse(fs.readFileSync(process.argv[2], \'utf8\'));\n          if (!receipt.passed || receipt.scope !== \'NumberRowSourceProbeTests\' || receipt.expected_count !== 12 || receipt.received_count !== 12) throw new Error(\'exact twelve-case number-row receiving refused\');\n          const session = transport.validate(process.argv[3], process.argv[4]);\n          const expectedSources = {\n            testActualSelectedUSPlainAndShiftUseUnchangedIndependentExpectations: \'com.apple.keylayout.US\',\n            testActualFrenchDeadStateDoesNotLeakIntoNextPositionOrSuccessor: \'com.apple.keylayout.French\',\n            testFrozenNativeLayoutIsAlignedDetachedFromControlledMutableStorage: \'com.apple.keylayout.US\',\n            testActualUSCapsMaskChangesAnIndependentLetterExpectation: \'com.apple.keylayout.US\',\n            testActualCarbonCapsDomainsPreserveNativeModifierAndDeadStateABI: \'com.apple.keylayout.French\',\n            testActualLayoutRefusesChangedSourceTypeDataOrUnavailableFinalRead: \'com.apple.keylayout.US\',\n            testActualFrozenProbeRefusesChangedFinalBytesOnSamePrivateDataObject: \'com.apple.keylayout.US\'\n          };\n          const expected = Object.keys(expectedSources).sort();\n          const observed = session.receipts.map((row) => {\n            if (row.test.state !== \'present\' || row.omittedEvents !== 0) throw new Error(\'native diagnostic identity refused\');\n            const match = /^(?:(?:\\w+\\.)?NumberRowSourceProbeTests\\.|-\\[(?:\\w+\\.)?NumberRowSourceProbeTests )(test\\w+)(?:\\])?:(com\\.apple\\.keylayout\\.(?:US|French))$/.exec(row.test.value);\n            if (!match || !Object.hasOwn(expectedSources, match[1]) || match[2] !== expectedSources[match[1]]) throw new Error(\'foreign native method fixture\');\n            const captures = row.events.filter((event) => event.phase === \'original.capture\');\n            if (captures.length !== 1 || captures[0].original?.id?.state !== \'present\' || typeof captures[0].original.id.value !== \'string\' || captures[0].original.id.value.length === 0) throw new Error(\'captured original source unavailable\');\n            const originalID = captures[0].original.id.value;\n            for (const phase of [\'restore.inner.after\', \'restore.outer.after\']) {\n              const events = row.events.filter((event) => event.phase === phase);\n              if (events.length !== 1 || events[0].status !== 0) throw new Error(\'native source restoration refused\');\n              if (events[0].original?.id?.state !== \'present\' || events[0].original.id.value !== originalID || events[0].current?.id?.state !== \'present\' || events[0].current.id.value !== originalID) throw new Error(\'sampled selected source restoration refused\');\n            }\n            return match[1];\n          }).sort();\n          if (!session.complete || JSON.stringify(observed) !== JSON.stringify(expected)) throw new Error(\'exact seven native diagnostic closures refused\');\n          NODE\n          number_row_tis_status=$?\n          set -e\n          cmp "$source" "$evidence/NumberRowSourceProbeTests.swift"\n          cmp "$producer" "$evidence/NumberRowSourceProbe.swift"\n          test "$number_row_receipt_status" -eq 0\n          test "$number_row_tis_status" -eq 0\n        timeout-minutes: 10\n'
);
const NUMBER_ROW_NATIVE_RETENTION = retainedManagedStep(
	"      - name: Retain selected number-row Carbon XCTest diagnostics\n        if: ${{ always() && matrix.scenario != 'runtime' }}\n        uses: actions/upload-artifact@v4\n        with:\n          name: number-row-carbon-${{ env.MACOS_STAGE_ARCHITECTURE }}-${{ github.run_id }}-${{ github.run_attempt }}\n          if-no-files-found: error\n          retention-days: 7\n          path: |\n            ${{ runner.temp }}/number-row-source-evidence/number-row-xctest.log\n            ${{ runner.temp }}/number-row-source-evidence/number-row-verdict.json\n            ${{ runner.temp }}/number-row-source-evidence/tested-sha.txt\n            ${{ runner.temp }}/number-row-source-evidence/text-input-agents.txt\n            ${{ runner.temp }}/number-row-source-evidence/tsm-refusal.json\n            ${{ runner.temp }}/number-row-source-evidence/NumberRowSourceProbe.swift\n            ${{ runner.temp }}/number-row-source-evidence/NumberRowSourceProbeTests.swift\n            ${{ runner.temp }}/number-row-source-evidence/tis-session.*/start.json\n            ${{ runner.temp }}/number-row-source-evidence/tis-session.*/manifest.json\n            ${{ runner.temp }}/number-row-source-evidence/tis-session.*/record-*.dat\n            ${{ runner.temp }}/number-row-source-evidence/tis-session.*/refusal.json\n"
);
function numberRowNativeReceivingProblems(files) {
	const mac = files.find((entry) => entry.rel === MACOS_BOX)?.text ?? '';
	const jobs = [[macRole.body(mac, 'managed-ollama-native')]];
	if (jobs.length !== 1) return ['number-row native owner job missing or duplicated'];
	const job = jobs[0][0];
	const problems = [];
	for (const [label, step] of [
		['cohort', NUMBER_ROW_NATIVE_STEP],
		['retention', NUMBER_ROW_NATIVE_RETENTION]
	]) {
		if (mac.split(step).length !== 2 || job.split(step).length !== 2)
			problems.push('number-row exact mandatory ' + label);
	}
	const sdk = job.indexOf('      - name: Retain independent native SDK XCTest diagnostics\n');
	const selected = job.indexOf(NUMBER_ROW_NATIVE_STEP);
	const retained = job.indexOf(NUMBER_ROW_NATIVE_RETENTION);
	const next = job.indexOf(
		'      - name: Qualify actual native PAC source ownership XCTest controls\n'
	);
	if (sdk < 0 || selected <= sdk || retained <= selected || next <= retained)
		problems.push('number-row bounded early SDK receiving order');
	return problems;
}
errors.push(...numberRowNativeReceivingProblems(pipeline.files()));
mustCatch(
	'missing selected native cohort',
	MACOS_BOX,
	NUMBER_ROW_NATIVE_STEP,
	'',
	numberRowNativeReceivingProblems
);
for (const [label, before, after] of [
	[
		'partial or foreign selected class',
		'NumberRowSourceProbeTests([/.]|$)',
		'KeyboardSourceProbeTests([/.]|$)'
	],
	['missing actual receipt judge', 'keyboard_geometry_xctest_receipt.py', 'missing_receipt.py'],
	['captured native process status substituted', '${number_row_statuses[0]}', '0'],
	[
		'different registered source accepted',
		'--source "$evidence/NumberRowSourceProbeTests.swift"',
		'--source "$evidence/foreign.swift"'
	],
	[
		'twelve native cases weakened',
		'receipt.expected_count !== 12',
		'receipt.expected_count !== 11'
	],
	['native source restoration not checked', "['restore.inner.after', 'restore.outer.after']", '[]'],
	[
		'capture failure forgiven',
		'test "$number_row_receipt_status" -eq 0',
		': "$number_row_receipt_status"'
	]
]) {
	mustCatch(
		label,
		MACOS_BOX,
		NUMBER_ROW_NATIVE_STEP,
		NUMBER_ROW_NATIVE_STEP.replace(before, after),
		numberRowNativeReceivingProblems
	);
}
for (const [label, before, after] of [
	[
		'skipped retention',
		'if: ' +
			macRole.condition('managed-ollama-native', "${{ always() && matrix.scenario != 'runtime' }}"),
		'if: false'
	],
	[
		'missing native raw log retention',
		'            ${{ runner.temp }}/number-row-source-evidence/number-row-xctest.log\n',
		''
	]
]) {
	mustCatch(
		label,
		MACOS_BOX,
		NUMBER_ROW_NATIVE_RETENTION,
		NUMBER_ROW_NATIVE_RETENTION.replace(before, after),
		numberRowNativeReceivingProblems
	);
}

// The Darwin receiver is mandatory raw work, never a deferred qualification alias.
{
	const files = require('./ci-pipeline.cjs').files();
	const name = 'Receive selected-release shell corpus and native guardian cancellation';
	const head = `      - name: ${name}\n`;
	const body = pipeline.step(macRole.body(pipeline.file(MACOS_BOX), 'managed-ollama-native'), name);
	// Runtime receiving: the Intel XCTest cell skips it.
	const runtimeOnly = macRole.condition(
		'managed-ollama-native',
		"${{ matrix.scenario != 'xctest' }}"
	);
	assert.equal(pipeline.stepField(body, 'if'), runtimeOnly);
	assert.doesNotThrow(() => pipeline.validateRaw(files));
	const mutants = [
		['deleted receiver', '', /no step named/],
		['renamed receiver', body.replace(name, 'Omitted selected-release receiving'), /no step named/],
		['duplicate receiver', body + body, /appears 2 times/],
		[
			'forgiven receiver',
			body.replace(head, head + '        continue-on-error: true\n'),
			/failure must remain fatal/
		],
		[
			'missing receiver command',
			body.replace('node tools/diagnostics/macos_release_stage_native_receiving.cjs', 'echo'),
			/receiver exact command/
		],
		[
			'foreign receiver command',
			body.replace('macos_release_stage_native_receiving.cjs', 'foreign_receiving.cjs'),
			/receiver exact command/
		],
		[
			'modified receiver output',
			body.replace('native-selected-release-', 'foreign-output-'),
			/receiver exact command/
		],
		[
			'forgiven command',
			body.replace('        run: |', '        run: |\n          true'),
			/receiver exact command/
		],
		[
			'foreign shell',
			body.replace('        shell: bash', '        shell: sh'),
			/receiver exact shell/
		]
	];
	for (const condition of [
		'false',
		'success()',
		'always()',
		'${{ !cancelled() }}',
		'${{ env.ERGOPTI_DEV_QUALIFICATION_PROFILE }}'
	])
		mutants.push([
			`conditional receiver ${condition}`,
			body.replace('        if: ' + runtimeOnly + '\n', `        if: ${condition}\n`),
			/full step condition/
		]);
	for (const [label, replacement, error] of mutants) {
		const changed = files.map((file) => {
			if (file.rel !== MACOS_BOX) return file;
			assert.equal(file.text.split(body).length, 2, label + ': genuine mutation seam');
			return { ...file, text: file.text.replace(body, () => replacement) };
		});
		assert.notDeepEqual(changed, files, label);
		assert.throws(() => pipeline.fromFiles(changed), error, label);
	}
	assert.equal(
		new Set(mutants.map(([label]) => label)).size,
		mutants.length,
		'every mutant is named once'
	);
	mustCatch(
		'selected-release artifact condition spelling remains exact',
		MACOS_BOX,
		macConditionalPrefix('      - name: Retain selected-release native ownership receiving\n'),
		'      - name: Retain selected-release native ownership receiving\n        if: ${{ always() }}\n',
		stepProblems
	);
	mustCatch(
		'unknown conditional receiver alias remains refused',
		MACOS_BOX,
		head,
		'      - name: Invented selected-release deferred alias\n        if: always()\n',
		stepProblems
	);
	console.log(
		'PASS: selected-release exact raw receiver controls=14; Darwin native receiving UNRUN by source models.'
	);
}

// The clean producer steps live in the shared build-managed-ollama action
// (219235410f): its call carries the role guard, and inside it each step runs
// only after the earlier ones passed. None may gain a predicate of its own or
// swallow its failure. The existing condition loop also rejects a changed call.
{
	const producer = pipeline.jobs(MACOS_BOX).find((job) => job.id === 'e2e-ollama-build');
	assert.ok(producer, 'the clean native build cell exists');
	const source = rawSourceFiles.find((file) => file.rel === MACOS_BOX).text;
	for (const name of [
		'Prepare genuine pinned Go toolchain',
		'Acquire and verify genuine pinned upstream inputs',
		'Build and admit the actual native source asset'
	]) {
		const head = `      - name: ${name}\n`;
		const found = pipeline.steps(producer.body).filter((step) => step.name === name);
		assert.equal(found.length, 1, 'one exact native producer step: ' + name);
		const body = found[0].body;
		assert.ok(body.startsWith(head), 'the producer step starts at its name: ' + name);
		assert.equal(pipeline.stepField(body, 'if'), null, name + ' takes no predicate of its own');
		assert.equal(source.split(body).length - 1, 1, 'one exact native producer step body');
		for (const changed of ['always()', 'failure()', '${{ !cancelled() && false }}']) {
			mustCatch(
				`native producer step ${name}: invented condition ${changed}`,
				MACOS_BOX,
				body,
				body.replace(head, () => head + `        if: ${changed}\n`),
				stepProblems
			);
		}
		const swallowed = rawSourceFiles.map((file) =>
			file.rel === MACOS_BOX
				? {
						...file,
						text: file.text.replace(body, () =>
							body.replace(head, () => head + '        continue-on-error: true\n')
						)
					}
				: file
		);
		assert.notDeepEqual(swallowed, rawSourceFiles);
		assert.throws(
			() => pipeline.validateRaw(swallowed),
			/\[ci-full-default\].*failure must remain fatal/
		);
	}
}

// Model receiving owns one successful admission of the clean build it needs,
// independently of earlier refusals.
{
	const files = pipeline.rawFiles();
	const source = files.find((file) => file.rel === MACOS_BOX);
	const jobs = pipeline.jobsOfText(source.text, MACOS_BOX).filter((job) => job.id === 'e2e-hs');
	assert.equal(jobs.length, 1, 'one current native model receiving job');
	const owner = jobs[0];
	const buildName = 'Receive and admit the clean native source asset from its build cell';
	const modelName = 'Receive actual native model create, pull, inference and retirement';
	const build = pipeline.step(owner.body, buildName);
	const model = pipeline.step(owner.body, modelName);
	const id = '        id: ollama-native-build\n';
	const condition =
		'        if: ' +
		macRole.condition(
			'managed-ollama-native',
			"${{ !cancelled() && steps.ollama-native-build.outcome == 'success' && matrix.scenario != 'xctest' }}"
		) +
		'\n';
	assert.doesNotThrow(() => pipeline.validateRaw(files));
	function refuses(label, before, after, pattern) {
		assert.equal(owner.body.split(before).length - 1, 1, label + ': exact current owner span');
		const changed = owner.body.replace(before, () => after);
		assert.notEqual(changed, owner.body, label + ': real source mutation');
		const mutated = files.map((file) =>
			file.rel === MACOS_BOX
				? { ...file, text: file.text.replace(owner.body, () => changed) }
				: file
		);
		assert.throws(() => pipeline.validateRaw(mutated), pattern, label);
	}
	for (const [label, replacement, pattern] of [
		['missing producer id', '', /native admission build id/],
		['foreign producer id', '        id: unrelated-native-build\n', /native admission build id/],
		['duplicate producer id field', id + id, /step key 'id'.*appears 2 times/]
	])
		refuses(label, id.trimEnd(), replacement.trimEnd(), pattern);
	refuses('missing producer step', build, '', /no step named/);
	refuses(
		'renamed producer step',
		build,
		build.replace(buildName, 'Omitted native source build'),
		/no step named/
	);
	const modelId = '        id: managed-ollama-model-receiving\n';
	assert.equal(model.split(modelId).length - 1, 1, 'one actual model receiver id');
	refuses(
		'producer id stolen by model receiver',
		model,
		model.replace(modelId, id),
		/native admission unique build id/
	);
	const together = build + '\n' + model;
	refuses(
		'receiver precedes producer',
		together,
		model + '\n' + build,
		/native admission precedes model receiving/
	);
	for (const changed of [
		'',
		'success()',
		'always()',
		'${{ !cancelled() }}',
		"${{ !cancelled() && steps.ollama-native-build.outcome != 'failure' }}",
		"${{ !cancelled() && steps.ollama-native-build.conclusion == 'success' }}",
		"${{ !cancelled() && steps.unrelated-native-build.outcome == 'success' }}",
		"${{ !cancelled() && steps.ollama-native-build.outcome == 'success' && env.MACOS_STAGE_ARCHITECTURE == 'arm64' }}"
	])
		refuses(
			`model dependency condition ${changed || '(missing)'}`,
			condition.trimEnd(),
			changed ? `        if: ${changed}` : '',
			/full step condition/
		);
	refuses(
		'forgiven model receiving',
		model,
		model.replace(condition, condition + '        continue-on-error: true\n'),
		/failure must remain fatal/
	);
}

// The final manual SDK diagnostic cannot suppress any earlier native script.
const SHORTCUTS_INDEPENDENT_OBSERVER = retainedManagedStep(
	[
		'      - name: Observe independent native Apple Shortcuts SDK preflight and discovery',
		"        if: ${{ !cancelled() && github.event_name == 'workflow_dispatch' && !inputs.release && matrix.scenario != 'xctest' }}",
		'        shell: bash',
		'        run: |',
		'          set -euo pipefail',
		'          python3 tools/diagnostics/apple_shortcuts_probe/run_probe.py \\',
		'            --source-root "$GITHUB_WORKSPACE" \\',
		'            --source-sha "$GITHUB_SHA" \\',
		'            --output "$RUNNER_TEMP/group3-apple-shortcuts-probe-independent-${{ env.MACOS_STAGE_ARCHITECTURE }}"',
		'        timeout-minutes: 2'
	].join('\n')
);
const SHORTCUTS_INDEPENDENT_RETENTION = retainedManagedStep(
	[
		'      - name: Retain independent native Apple Shortcuts SDK observation',
		"        if: ${{ always() && github.event_name == 'workflow_dispatch' && !inputs.release && matrix.scenario != 'xctest' }}",
		'        uses: actions/upload-artifact@v4',
		'        with:',
		'          name: native-apple-shortcuts-independent-${{ env.MACOS_STAGE_ARCHITECTURE }}-${{ github.sha }}-${{ github.run_id }}-${{ github.run_attempt }}',
		'          retention-days: 7',
		'          if-no-files-found: error',
		'          path: ${{ runner.temp }}/group3-apple-shortcuts-probe-independent-${{ env.MACOS_STAGE_ARCHITECTURE }}'
	].join('\n')
);
function shortcutsIndependentReceivingProblems(files) {
	const jobs = files.flatMap((file) => pipeline.jobsOfText(file.text, file.rel));
	const owners = jobs.filter((job) => job.file === MACOS_BOX && job.id === 'e2e-hs');
	if (owners.length !== 1) return ['independent Shortcuts owner job missing or duplicated'];
	const owned = owners[0];
	const members = macRole.selected(owned.body, 'managed-ollama-native');
	const problems = [];
	for (const [name, expected] of [
		[
			'Observe independent native Apple Shortcuts SDK preflight and discovery',
			SHORTCUTS_INDEPENDENT_OBSERVER
		],
		['Retain independent native Apple Shortcuts SDK observation', SHORTCUTS_INDEPENDENT_RETENTION]
	]) {
		const matches = jobs.flatMap((job) =>
			pipeline
				.steps(job.body)
				.filter((step) => step.name === name)
				.map((step) => ({ job, step }))
		);
		if (matches.length !== 1 || matches[0].job !== owned || matches[0].step.body !== expected)
			problems.push('independent Shortcuts exact unique owner/body: ' + name);
	}
	const python = members.findIndex((step) =>
		/^actions\/setup-python@v[1-9][0-9]*$/.test(pipeline.stepField(step.body, 'uses') ?? '')
	);
	const observer = members.findIndex(
		(step) => step.name === 'Observe independent native Apple Shortcuts SDK preflight and discovery'
	);
	const retention = members.findIndex(
		(step) => step.name === 'Retain independent native Apple Shortcuts SDK observation'
	);
	const installed = members.findIndex(
		(step) => step.name === 'Retain installed Shortcuts Events metadata diagnostic'
	);
	if (
		python < 0 ||
		observer <= python ||
		installed < 0 ||
		installed >= observer ||
		retention !== observer + 1 ||
		retention !== members.length - 1
	)
		problems.push(
			'independent Shortcuts must be the final adjacent pair after installed metadata retention'
		);
	return problems;
}
const shortcutsIndependentFiles = pipeline.files();
assert.deepEqual(
	shortcutsIndependentReceivingProblems(shortcutsIndependentFiles),
	[],
	'actual independent SDK observation remains enrolled'
);
const shortcutsIndependentMutations = [
	['missing observer', SHORTCUTS_INDEPENDENT_OBSERVER, ''],
	[
		'duplicate observer',
		SHORTCUTS_INDEPENDENT_OBSERVER,
		SHORTCUTS_INDEPENDENT_OBSERVER + '\n' + SHORTCUTS_INDEPENDENT_OBSERVER
	],
	[
		'implicit success observer',
		SHORTCUTS_INDEPENDENT_OBSERVER,
		SHORTCUTS_INDEPENDENT_OBSERVER.replace('!cancelled() && ', '')
	],
	[
		'push-only observer',
		SHORTCUTS_INDEPENDENT_OBSERVER,
		SHORTCUTS_INDEPENDENT_OBSERVER.replace("'workflow_dispatch'", "'push'")
	],
	[
		'release observer',
		SHORTCUTS_INDEPENDENT_OBSERVER,
		SHORTCUTS_INDEPENDENT_OBSERVER.replace('!inputs.release', 'inputs.release')
	],
	[
		'extended observer budget',
		SHORTCUTS_INDEPENDENT_OBSERVER,
		SHORTCUTS_INDEPENDENT_OBSERVER.replace('timeout-minutes: 2', 'timeout-minutes: 3')
	],
	[
		'foreign observer SHA',
		SHORTCUTS_INDEPENDENT_OBSERVER,
		SHORTCUTS_INDEPENDENT_OBSERVER.replace('$GITHUB_SHA', '$GITHUB_RUN_ID')
	],
	[
		'foreign observer source root',
		SHORTCUTS_INDEPENDENT_OBSERVER,
		SHORTCUTS_INDEPENDENT_OBSERVER.replace('$GITHUB_WORKSPACE', '$RUNNER_TEMP')
	],
	[
		'forgiven observer status',
		SHORTCUTS_INDEPENDENT_OBSERVER,
		SHORTCUTS_INDEPENDENT_OBSERVER.replace(
			'"\n        timeout-minutes: 2',
			'" || true\n        timeout-minutes: 2'
		)
	],
	[
		'continue-on-error observer',
		SHORTCUTS_INDEPENDENT_OBSERVER,
		SHORTCUTS_INDEPENDENT_OBSERVER.replace(
			'        run: |',
			'        continue-on-error: true\n        run: |'
		)
	],
	[
		'foreign observer output',
		SHORTCUTS_INDEPENDENT_OBSERVER,
		SHORTCUTS_INDEPENDENT_OBSERVER.replace(
			'group3-apple-shortcuts-probe-independent-',
			'group3-foreign-probe-'
		)
	],
	[
		'comment-only observer decoy',
		SHORTCUTS_INDEPENDENT_OBSERVER,
		SHORTCUTS_INDEPENDENT_OBSERVER.split('\n')
			.map((line) => '      # ' + line.trimStart())
			.join('\n')
	],
	['missing retention', SHORTCUTS_INDEPENDENT_RETENTION, ''],
	[
		'duplicate retention',
		SHORTCUTS_INDEPENDENT_RETENTION,
		SHORTCUTS_INDEPENDENT_RETENTION + '\n' + SHORTCUTS_INDEPENDENT_RETENTION
	],
	[
		'success-only retention',
		SHORTCUTS_INDEPENDENT_RETENTION,
		SHORTCUTS_INDEPENDENT_RETENTION.replace('always()', 'success()')
	],
	[
		'release-wide retention',
		SHORTCUTS_INDEPENDENT_RETENTION,
		SHORTCUTS_INDEPENDENT_RETENTION.replace(' && !inputs.release', '')
	],
	[
		'foreign retention uploader',
		SHORTCUTS_INDEPENDENT_RETENTION,
		SHORTCUTS_INDEPENDENT_RETENTION.replace('upload-artifact@v4', 'upload-artifact@v3')
	],
	[
		'warn-only missing evidence',
		SHORTCUTS_INDEPENDENT_RETENTION,
		SHORTCUTS_INDEPENDENT_RETENTION.replace('if-no-files-found: error', 'if-no-files-found: warn')
	],
	[
		'shortened evidence retention',
		SHORTCUTS_INDEPENDENT_RETENTION,
		SHORTCUTS_INDEPENDENT_RETENTION.replace('retention-days: 7', 'retention-days: 1')
	],
	[
		'unbound artifact architecture',
		SHORTCUTS_INDEPENDENT_RETENTION,
		SHORTCUTS_INDEPENDENT_RETENTION.replace(
			'native-apple-shortcuts-independent-${{ env.MACOS_STAGE_ARCHITECTURE }}-',
			'native-apple-shortcuts-independent-'
		)
	],
	[
		'unbound artifact source',
		SHORTCUTS_INDEPENDENT_RETENTION,
		SHORTCUTS_INDEPENDENT_RETENTION.replace('-${{ github.sha }}-', '-')
	],
	[
		'unbound artifact run',
		SHORTCUTS_INDEPENDENT_RETENTION,
		SHORTCUTS_INDEPENDENT_RETENTION.replace('-${{ github.run_id }}-', '-')
	],
	[
		'unbound artifact attempt',
		SHORTCUTS_INDEPENDENT_RETENTION,
		SHORTCUTS_INDEPENDENT_RETENTION.replace('-${{ github.run_attempt }}', '')
	],
	[
		'extra quoted artifact input',
		SHORTCUTS_INDEPENDENT_RETENTION,
		SHORTCUTS_INDEPENDENT_RETENTION + "\n          'overwrite': true"
	]
];
assert.equal(
	new Set(shortcutsIndependentMutations.map(([label]) => label)).size,
	shortcutsIndependentMutations.length,
	'every independently declared SDK inverse is named once'
);
for (const [label, before, after] of shortcutsIndependentMutations) {
	assert.notEqual(before, after, label + ' changes actual source');
	mustCatch(
		'independent SDK: ' + label,
		MACOS_BOX,
		before,
		after,
		shortcutsIndependentReceivingProblems
	);
}
const shortcutsIndependentPair =
	SHORTCUTS_INDEPENDENT_OBSERVER + '\n\n' + SHORTCUTS_INDEPENDENT_RETENTION;
const shortcutsIndependentGuardJob = macRole.body(
	pipeline.file(MACOS_BOX),
	'managed-ollama-native'
);
const shortcutsIndependentGuardian = pipeline.step(
	shortcutsIndependentGuardJob,
	'Receive selected-release shell corpus and native guardian cancellation'
);
// Build depends on every E2E cell; the observer may not move into it.
const shortcutsIndependentPackage = '      - name: Resolve the launch-gate scenario profile\n';
const shortcutsIndependentFixtureCondition =
	'        if: ' + macRole.condition('managed-ollama-native') + '\n';
const shortcutsIndependentLaterFixture =
	'      - name: Later gate fixture\n' +
	shortcutsIndependentFixtureCondition +
	'        run: echo later';
for (const [label, transform] of [
	[
		'observer moved after native guardian',
		(text) =>
			text
				.replace(shortcutsIndependentPair, '')
				.replace(
					shortcutsIndependentGuardian,
					shortcutsIndependentGuardian + '\n' + shortcutsIndependentPair
				)
	],
	[
		'observer moved into dependent package',
		(text) =>
			text
				.replace(shortcutsIndependentPair, '')
				.replace(
					shortcutsIndependentPackage,
					shortcutsIndependentPair + '\n' + shortcutsIndependentPackage
				)
	],
	[
		'later original-style gate after observer',
		(text) =>
			text.replace(
				shortcutsIndependentPair,
				shortcutsIndependentPair + '\n\n' + shortcutsIndependentLaterFixture
			)
	]
]) {
	const mutated = shortcutsIndependentFiles.map((file) =>
		file.rel === MACOS_BOX ? { ...file, text: transform(file.text) } : file
	);
	assert.notDeepEqual(mutated, shortcutsIndependentFiles, label + ' changes actual source');
	if (label === 'later original-style gate after observer')
		assert.ok(
			macRole
				.body(mutated.find((file) => file.rel === MACOS_BOX).text, 'managed-ollama-native')
				.includes(shortcutsIndependentLaterFixture),
			'the later fixture must reach the actual role member guard'
		);
	assert.ok(shortcutsIndependentReceivingProblems(mutated).length > 0, label + ' refuses');
}
// An unguarded later step is refused by the closed stage contract, outside any role.
const shortcutsIndependentUnguarded = pipeline
	.file(MACOS_BOX)
	.replace(
		shortcutsIndependentPair,
		shortcutsIndependentPair + '\n\n      - name: Later gate fixture\n        run: echo later'
	);
assert.notEqual(shortcutsIndependentUnguarded, pipeline.file(MACOS_BOX));
assert.ok(
	macStageProblems(shortcutsIndependentUnguarded).length > 0,
	'an unguarded later gate remains refused by the actual stage contract'
);
const shortcutsIndependentHarmless =
	'      - name: Independent SDK guard harmless fixture\n' +
	shortcutsIndependentFixtureCondition +
	'        run: echo harmless';
for (const name of [
	'Independent SDK guard harmless fixture',
	'Independent SDK guard renamed harmless fixture'
]) {
	const positive = shortcutsIndependentFiles.map((file) =>
		file.rel === MACOS_BOX
			? {
					...file,
					text: file.text.replace(
						shortcutsIndependentPair,
						shortcutsIndependentHarmless.replace('Independent SDK guard harmless fixture', name) +
							'\n\n' +
							shortcutsIndependentPair
					)
				}
			: file
	);
	assert.notDeepEqual(positive, shortcutsIndependentFiles, 'positive changes actual source');
	assert.ok(
		macRole
			.body(positive.find((file) => file.rel === MACOS_BOX).text, 'managed-ollama-native')
			.includes(
				shortcutsIndependentHarmless.replace('Independent SDK guard harmless fixture', name)
			),
		'the positive fixture must reach the actual role member guard: ' + name
	);
	assert.deepEqual(
		shortcutsIndependentReceivingProblems(positive),
		[],
		'unrelated own fixture remains editable: ' + name
	);
}
console.log('PASS: independent Shortcuts SDK source controls=3 positive/28 refusal; native UNRUN.');

if (errors.length > 0) {
	console.error(
		'[FAIL] the CI pipeline wiring can skip a gate, publish a wrong or partial release, or draw a tangled graph:'
	);
	for (const error of errors) console.error(`  - ${error}`);
	process.exit(1);
}

console.log(
	`[OK] one root (${ROOT}) with ${planOutputs.size} plan outputs, ${callers.length} lane callers with ` +
		`three mandatory macOS entries plus one manual diagnostic, one Windows/Linux entry and the declared exits, and ${gatedSecrets} release-only secrets are wired as designed, ` +
		`${CONDITIONS.size} conditional steps are the only ones, and the release preflight runs before any side effect.`
);
