'use strict';

/**
 * Read the mandatory full CI graph without rewriting any source predicate.
 * The temporary all-suite fast route is retired. Its reintroduction refuses;
 * the independent bounded qualification scopes remain owned by their policy.
 * Known scoped wrappers are admitted before inspecting their retained full commands.
 * All workflow predicates and unrelated scripts remain unchanged.
 */
const raw = require('./ci-pipeline.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
// The shared lane's workflow, named from the manifest like every other path.
const CI_COMMON = `${repoPaths.rel('github.workflows')}/ci-common.yml`;
const assert = require('node:assert/strict');
const YAML = require('yaml');
const macRole = require('./fixtures/macos-stage-source.cjs');
const START = require('./fixtures/lane-start-conditions.cjs');
const { CONDITIONS: BESIDE } = require('./lib/ci-beside-jobs.cjs');
const macPlans = require('../ci/macos-stage-roles.cjs');
const { projectScopedSteps } = require('./fixtures/ci-scoped-full-branches.cjs');
const ROOT = raw.ROOT;
const ENTRY_REL = raw.ENTRY_REL;
const COMPLETE = "needs.validate.outputs.complete == 'true' && (inputs.os_lanes || 'all') == 'all'";
const JOBS = [
	[`${repoPaths.rel('github.workflows')}/ci.yml`, 'validate', null],
	[`${repoPaths.rel('github.workflows')}/ci.yml`, 'core', null],
	[`${repoPaths.rel('github.workflows')}/ci.yml`, 'prepare-common', null],
	[
		`${repoPaths.rel('github.workflows')}/ci.yml`,
		'windows-load',
		"needs.validate.outputs.lane_windows == 'true'"
	],
	[CI_COMMON, 'shared-validation', null],
	[CI_COMMON, 'common-integration', null],
	[CI_COMMON, 'common-verdict', 'always()'],
	// The site chain runs unless the persisted change impact plan skipped it;
	// the Common verdict admits the skip against that plan.
	[CI_COMMON, 'common-e2e', 'inputs.site'],
	[CI_COMMON, 'common-e2e-studio', 'inputs.site'],
	[CI_COMMON, 'common-build', null],
	[CI_COMMON, 'common-site-a11y', null],
	[CI_COMMON, 'common-testbuild', null],
	[CI_COMMON, 'common-site-geometry', null],
	[CI_COMMON, 'common-site-judge', null],
	[
		`${repoPaths.rel('github.workflows')}/ci.yml`,
		'macos',
		"needs.validate.outputs.lane_macos == 'true'"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci.yml`,
		'windows',
		"needs.validate.outputs.lane_windows == 'true'"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci.yml`,
		'linux',
		"needs.validate.outputs.lane_linux == 'true'"
	],
	...Object.entries(BESIDE).map((row) => [`${repoPaths.rel('github.workflows')}/ci.yml`, ...row]),
	[`${repoPaths.rel('github.workflows')}/ci.yml`, 'publication', 'always() && !cancelled()'],
	[`${repoPaths.rel('github.workflows')}/ci-release.yml`, 'publication-plan', null],
	[
		`${repoPaths.rel('github.workflows')}/ci-release.yml`,
		'promo-film',
		"github.event_name == 'push' && needs.publication-plan.outputs.release == 'true'"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-release.yml`,
		'macos-update',
		"github.event_name == 'push' && needs.publication-plan.outputs.release == 'true'"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-release.yml`,
		'release',
		"github.event_name == 'push' && needs.publication-plan.outputs.release == 'true'"
	],
	[`${repoPaths.rel('github.workflows')}/macos-update-proof.yml`, 'build', null],
	[`${repoPaths.rel('github.workflows')}/macos-update-proof.yml`, 'update', null],
	// The later stages of a lane run unless the persisted plan left them out; the
	// stages after Integration follow it through needs, and a verdict of its own
	// admits the Unit stage alone against that plan.
	[`${repoPaths.rel('github.workflows')}/ci-macos.yml`, 'test-hs', null],
	[`${repoPaths.rel('github.workflows')}/ci-macos.yml`, 'integration-hs', 'inputs.tail'],
	[`${repoPaths.rel('github.workflows')}/ci-macos.yml`, 'e2e-ollama-build', null],
	[`${repoPaths.rel('github.workflows')}/ci-macos.yml`, 'e2e-hs', macRole.E2E_CONDITION],
	[`${repoPaths.rel('github.workflows')}/ci-macos.yml`, 'package-macos', START['package-macos']],
	[`${repoPaths.rel('github.workflows')}/ci-macos.yml`, 'launch', START['launch']],
	// The Apple silicon cells beside the stages of a run that publishes nothing.
	...Object.entries(macRole.APPLE_CONDITIONS).map((row) => [
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		...row
	]),
	[`${repoPaths.rel('github.workflows')}/ci-macos.yml`, 'macos-ok', 'always() && inputs.tail'],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'macos-rows-ok',
		'always() && !inputs.tail'
	],
	[`${repoPaths.rel('github.workflows')}/ci-windows.yml`, 'test-ahk', null],
	[`${repoPaths.rel('github.workflows')}/ci-windows.yml`, 'integration-ahk', 'inputs.tail'],
	[`${repoPaths.rel('github.workflows')}/ci-windows.yml`, 'e2e-ahk', null],
	[
		`${repoPaths.rel('github.workflows')}/ci-windows.yml`,
		'package-windows',
		START['package-windows']
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-windows.yml`,
		'launch-windows',
		START['launch-windows']
	],
	[`${repoPaths.rel('github.workflows')}/ci-windows.yml`, 'windows-ok', 'always() && inputs.tail'],
	[
		`${repoPaths.rel('github.workflows')}/ci-windows.yml`,
		'windows-rows-ok',
		'always() && !inputs.tail'
	],
	[`${repoPaths.rel('github.workflows')}/ci-linux.yml`, 'test-linux', null],
	[`${repoPaths.rel('github.workflows')}/ci-linux.yml`, 'integration-linux', 'inputs.tail'],
	[`${repoPaths.rel('github.workflows')}/ci-linux.yml`, 'e2e-linux', null],
	[`${repoPaths.rel('github.workflows')}/ci-linux.yml`, 'package-linux', START['package-linux']],
	[`${repoPaths.rel('github.workflows')}/ci-linux.yml`, 'install-linux', START['install-linux']],
	[`${repoPaths.rel('github.workflows')}/ci-linux.yml`, 'linux-ok', 'always() && inputs.tail'],
	[`${repoPaths.rel('github.workflows')}/ci-linux.yml`, 'linux-rows-ok', 'always() && !inputs.tail']
];
const FULL_STEPS = [
	[
		`${repoPaths.rel('github.workflows')}/ci-common.yml`,
		'shared-validation',
		'Check hotstring TOML files are sorted and formatted',
		"${{ !cancelled() && steps.common-lot.outputs.suite == 'hotstrings-format' }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-common.yml`,
		'common-build',
		'Build and seal production site — ${{ matrix.lot }}',
		null
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-common.yml`,
		'common-site-a11y',
		'Scan received production site accessibility — ${{ matrix.lot }}, ${{ matrix.shard }}',
		null
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-common.yml`,
		'common-testbuild',
		'Test received production site — ${{ matrix.lot }}',
		null
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Receive closed lease silence transcript controls',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'lease-silence-native' && (github.event_name == 'workflow_dispatch' && !inputs.release) }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Execute the actual paired native silence control',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'lease-silence-native' && (github.event_name == 'workflow_dispatch' && !inputs.release) }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Retain exact paired-process native receiving',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'lease-silence-native' && (github.event_name == 'workflow_dispatch' && !inputs.release) && (always()) }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Observe independent native Apple Shortcuts SDK preflight and discovery',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (!cancelled() && github.event_name == 'workflow_dispatch' && !inputs.release && matrix.scenario != 'xctest') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Retain independent native Apple Shortcuts SDK observation',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (always() && github.event_name == 'workflow_dispatch' && !inputs.release && matrix.scenario != 'xctest') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-linux.yml`,
		'integration-linux',
		'Qualify actual LuaJIT XI2 ABI and property cookies',
		"${{ !cancelled() && matrix.group == 'native' }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-linux.yml`,
		'integration-linux',
		'Retain actual LuaJIT XI2 diagnostic evidence',
		"${{ always() && matrix.group == 'native' }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-linux.yml`,
		'integration-linux',
		'Qualify X11 input source activation',
		"${{ !cancelled() && matrix.group == 'native' }}"
	],
	// The clean build is the shared build-managed-ollama action: its call
	// carries the role guard, and its steps run unconditionally inside it.
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-ollama-build',
		'Build the clean native source asset',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-build' }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-ollama-build',
		'Prepare genuine pinned Go toolchain',
		null
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-ollama-build',
		'Acquire and verify genuine pinned upstream inputs',
		null
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-ollama-build',
		'Build and admit the actual native source asset',
		null
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-ollama-build',
		'Seal the clean native source build for its receiving cell',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-build' && (!cancelled() && steps.ollama-native-producer.outcome == 'success') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-ollama-build',
		'Hand the clean native source build to its receiving cell',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-build' && (!cancelled() && steps.ollama-native-seal.outcome == 'success') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Receive and admit the clean native source asset from its build cell',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (!cancelled() && matrix.scenario != 'xctest') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Qualify actual selected number-row Carbon XCTest controls',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (!cancelled() && matrix.scenario != 'runtime') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Receive selected-release shell corpus and native guardian cancellation',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (matrix.scenario != 'xctest') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Retain selected number-row Carbon XCTest diagnostics',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (always() && matrix.scenario != 'runtime') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Qualify native input-source and launcher XCTest controls',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (!cancelled() && matrix.scenario != 'runtime') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Retain native input-source and launcher XCTest diagnostics',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (always() && matrix.scenario != 'runtime') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Retain selected-release native ownership receiving',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (always() && matrix.scenario != 'xctest') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Observe the actual no-prompt SDK permission API independently',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'item36-native' && (github.event_name == 'workflow_dispatch' && !inputs.release) && (!cancelled()) }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Prepare locked native HTTP receiving clients',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Receive actual private-session and numeric TLS peer controls',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (matrix.scenario != 'xctest') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Retain actual private-session and numeric TLS peer diagnostics',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (always() && matrix.scenario != 'xctest') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Qualify actual SDK accepted-owner and deadline XCTest controls',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (matrix.scenario != 'runtime') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Qualify numeric logger boundary XCTest controls',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (matrix.scenario != 'runtime') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Qualify actual native PAC source ownership XCTest controls',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (!cancelled() && matrix.scenario != 'runtime') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Retain independent native SDK XCTest diagnostics',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (always() && matrix.scenario != 'runtime') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Qualify actual native PAC and WPAD XCTest controls',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (!cancelled() && matrix.scenario != 'runtime') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Retain independent native PAC XCTest diagnostics',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (always() && matrix.scenario != 'runtime') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Receive actual independent managed HTTP native clients',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (!cancelled() && matrix.scenario != 'xctest') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Retain independent native HTTP clock receiving',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (always() && steps.native_http_clock.outputs.clock_expected == 'true' && matrix.scenario != 'xctest') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Qualify actual explicit curl stream ownership',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (!cancelled() && matrix.scenario != 'xctest') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Receive actual native model create, pull, inference and retirement',
		"${{ steps.stage-admission.outcome == 'success' && matrix.role == 'managed-ollama-native' && (!cancelled() && steps.ollama-native-build.outcome == 'success' && matrix.scenario != 'xctest') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Run reporter lifecycle self-tests',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Run owned program XCTest notice constructed-policy controls',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Admit native nonreaping Python prerequisites',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Prepare locked managed HTTP native clients',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Prepare scoped native qualification profile',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Run portable Brew ownership and refusal controls',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Verify scoped Swift test target exclusion',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Receive actual managed HTTP native clients',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Run Swift launcher tests on macOS 26',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Retain scoped native Brew qualification receipt',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' && (always()) }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Upload Swift launcher failure transcript',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' && (failure() && steps.swift-launcher-tests.outcome == 'failure') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Retain archive diagnostic session',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' && (always() && steps.swift-launcher-tests.outputs.archive_session_dir != '') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Retain closed TIS diagnostic session',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' && (always() && steps.swift-launcher-tests.outcome != 'skipped' && steps.swift-launcher-tests.outputs.tis_session_dir != '') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Run signed Hammerspoon program provider inventory',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' && (always()) }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Retain native Hammerspoon provider inventory',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' && (always()) }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Observe native notification constructors',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' && (always()) }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Retain native notification constructor observations',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' && (always()) }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Observe native global application switcher',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' && (always()) }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Retain native global application switcher observations',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' && (always()) }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Observe native Apple Shortcuts discovery',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' && (always()) }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Retain native Apple Shortcuts observation',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' && (always()) }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'apple-ok',
		'Admit the received native qualification receipts',
		"${{ inputs.release && steps.judge.outputs.receipts == 'true' }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'package-macos',
		'Build, sign and upload the application',
		"${{ steps.stage-admission.outcome == 'success' }}"
	],
	// The build is the shared build-macos action: its steps compare the string
	// input release with 'true'.
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'package-macos',
		'Install Sparkle signing tool',
		"${{ inputs.release == 'true' }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'e2e-hs',
		'Self-test the launch verdict',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' }}"
	],
	// The cold MLX bootstrap of macOS 26 left Build for the macOS 26 launch lot.
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'launch',
		'Receive actual isolated cold native MLX bootstrap on macOS 26',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launch' && (env.MACOS_STAGE_ARCHITECTURE == 'host' && !cancelled() && steps.lot-cold-app.outcome == 'success') }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'launch',
		'Retain native cold bootstrap evidence of macOS 26',
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launch' && (env.MACOS_STAGE_ARCHITECTURE == 'host' && always()) }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'package-macos',
		'Smoke test built Ergoptia.app (crash-on-launch guard)',
		"${{ inputs.release == 'true' && inputs.launch_check == 'true' }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'package-macos',
		'Retain packaged application startup evidence',
		"${{ always() && inputs.release == 'true' && inputs.launch_check == 'true' }}"
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'macos-ok',
		'Download launch evidence',
		null
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'macos-ok',
		'Download native cold bootstrap evidence',
		null
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'macos-ok',
		'Verify mandatory jobs and launch scenarios',
		null
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-windows.yml`,
		'windows-ok',
		'Download launch evidence',
		null
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-windows.yml`,
		'windows-ok',
		'Install locked evidence validation dependencies',
		null
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-windows.yml`,
		'windows-ok',
		'Verify mandatory jobs and launch scenarios',
		null
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-linux.yml`,
		'package-linux',
		'Record mandatory package evidence',
		null
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-linux.yml`,
		'package-linux',
		'Upload mandatory package evidence',
		null
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-linux.yml`,
		'linux-ok',
		'Download assertion evidence',
		null
	],
	[
		`${repoPaths.rel('github.workflows')}/ci-linux.yml`,
		'linux-ok',
		'Assert all mandatory subjects ran and passed',
		null
	]
];

function refuse(message) {
	throw new Error(`[ci-full-default] ${message}`);
}
function requireEqual(actual, expected, label) {
	if (actual !== expected) refuse(label);
}
const LEASE_SILENCE_NATIVE_BODY = `    name: 'Native paired lease silence · \${{ matrix.architecture }}'\n    if: \${{ github.event_name == 'workflow_dispatch' && !inputs.release }}\n    runs-on: \${{ matrix.runner }}\n    timeout-minutes: 20\n    strategy:\n      fail-fast: false\n      matrix:\n        include:\n          - runner: macos-15\n            architecture: arm64\n          - runner: macos-15-intel\n            architecture: amd64\n    steps:\n      - uses: actions/checkout@v4\n      - uses: actions/setup-node@v4\n        with:\n          node-version-file: '.node-version'\n      - name: Receive closed lease silence transcript controls\n        run: node ${repoPaths.rel('tools.test')}/test-lease-silence-xctest-evidence.cjs\n      - name: Execute the actual paired native silence control\n        shell: bash\n        run: bash ${repoPaths.rel('tools')}/diagnostics/run_lease_silence_native.sh '\${{ matrix.architecture }}'\n      - name: Retain exact paired-process native receiving\n        if: always()\n        uses: actions/upload-artifact@v4\n        with:\n          name: lease-silence-native-\${{ github.sha }}-\${{ matrix.architecture }}-\${{ github.run_id }}-\${{ github.run_attempt }}\n          retention-days: 7\n          if-no-files-found: error\n          path: |\n            \${{ runner.temp }}/lease-silence-native/source.json\n            \${{ runner.temp }}/lease-silence-native/verdict.json\n            \${{ runner.temp }}/lease-silence-native/xctest.log\n            \${{ runner.temp }}/lease-silence-native/swift-status.txt\n            \${{ runner.temp }}/lease-silence-native/script-status.txt\n            \${{ runner.temp }}/lease-silence-native/capture-status.txt`;
function validateRaw(files) {
	if (!Array.isArray(files)) refuse('workflow files must be an array');
	const entries = new Map();
	for (const entry of files) {
		if (
			!entry ||
			typeof entry.rel !== 'string' ||
			typeof entry.text !== 'string' ||
			entries.has(entry.rel)
		)
			refuse('invalid or duplicate workflow identity');
		entries.set(entry.rel, entry.text);
		const executable = entry.text
			.split('\n')
			.filter((line) => !line.trimStart().startsWith('#'))
			.join('\n');
		if (/fast_prerelease|ERGOPTI_FAST_PRERELEASE|--fast-action/.test(executable))
			refuse(`${entry.rel} retired fast route`);
	}
	const expectedFiles = [...new Set(JOBS.map((row) => row[0]))];
	if (entries.size !== expectedFiles.length || expectedFiles.some((rel) => !entries.has(rel)))
		refuse('exact workflow call graph');
	const jobs = files.flatMap((entry) => raw.jobsOfText(entry.text, entry.rel));
	if (jobs.length !== JOBS.length) refuse('complete mandatory job inventory');
	for (const [rel, id, condition] of JOBS) {
		const found = jobs.filter((job) => job.file === rel && job.id === id);
		if (found.length !== 1) refuse(`ambiguous/missing job ${rel}/${id}`);
		requireEqual(raw.field(found[0].body, 'if'), condition, `${id} full job condition`);
		requireEqual(
			raw.field(found[0].body, 'continue-on-error'),
			macRole.toleranceOf(id),
			`${id} job failure must remain fatal`
		);
	}
	for (const [rel, id, name, condition] of FULL_STEPS) {
		const job = jobs.find((entry) => entry.file === rel && entry.id === id);
		const body = raw.step(job.body, name);
		const expectedCondition =
			rel === `${repoPaths.rel('github.workflows')}/ci-macos.yml`
				? macRole.metadata(condition, id)
				: condition;
		requireEqual(raw.stepField(body, 'if'), expectedCondition, `${id}/${name} full step condition`);
		if (name === 'Check hotstring TOML files are sorted and formatted') {
			requireEqual(raw.stepField(body, 'id'), 'hotstrings-format', 'mandatory TOML step identity');
			requireEqual(
				raw.runOf(body)?.join('\n'),
				`python ${repoPaths.rel('tools')}/format_toml.py --hotstrings --all --check`,
				'mandatory TOML check command'
			);
		}
		// The clean producer runs in its own build cell; the receiving cell admits
		// its sealed handoff under the original build id, before model receiving.
		if (name === 'Build the clean native source asset') {
			requireEqual(
				raw.stepField(body, 'id'),
				'ollama-native-producer',
				'native producer exact build id'
			);
			const members = raw.steps(job.body);
			requireEqual(
				members.filter((member) => raw.stepField(member.body, 'id') === 'ollama-native-producer')
					.length,
				1,
				'native producer unique build id'
			);
			requireEqual(
				members.findIndex((member) => member.name === name) <
					members.findIndex(
						(member) => member.name === 'Seal the clean native source build for its receiving cell'
					),
				true,
				'native producer precedes its sealed handoff'
			);
		}
		if (name === 'Receive and admit the clean native source asset from its build cell') {
			requireEqual(raw.stepField(body, 'id'), 'ollama-native-build', 'native admission build id');
			requireEqual(
				raw.runOf(body)?.join('\n'),
				`set -euo pipefail\nnode ${repoPaths.rel('tools.ci')}/managed-ollama-handoff.cjs receive "$RUNNER_TEMP/managed-ollama-handoff"`,
				'native admission exact command'
			);
			const members = raw.steps(job.body);
			requireEqual(
				members.filter((member) => raw.stepField(member.body, 'id') === 'ollama-native-build')
					.length,
				1,
				'native admission unique build id'
			);
			requireEqual(
				members.findIndex((member) => member.name === name) <
					members.findIndex(
						(member) =>
							member.name === 'Receive actual native model create, pull, inference and retirement'
					),
				true,
				'native admission precedes model receiving'
			);
		}
		if (name === 'Receive selected-release shell corpus and native guardian cancellation') {
			requireEqual(raw.stepField(body, 'shell'), 'bash', 'selected-release receiver exact shell');
			requireEqual(
				raw.runOf(body)?.join('\n'),
				[
					'set -euo pipefail',
					`node ${repoPaths.rel('tools')}/diagnostics/macos_release_stage_native_receiving.cjs \\`,
					'  --output "$RUNNER_TEMP/native-selected-release-$ERGOPTI_OLLAMA_EXPECTED_ARCHITECTURE"'
				].join('\n'),
				'selected-release receiver exact command'
			);
		}
		requireEqual(
			raw.stepField(body, 'continue-on-error'),
			null,
			`${id}/${name} failure must remain fatal`
		);
	}
	const macText = entries.get(`${repoPaths.rel('github.workflows')}/ci-macos.yml`);
	const macContract = require('./fixtures/macos-stage-contract.json');
	const macJobs = YAML.parse(macText).jobs;
	assert.deepEqual(
		Object.entries(macJobs).map(([id, job]) => ({
			id,
			metadata: Object.fromEntries(Object.entries(job).filter(([key]) => key !== 'steps'))
		})),
		macContract.jobs.map(({ id, metadata }) => ({ id, metadata })),
		'Mac stage metadata differs.'
	);
	const unitSelection = macJobs['test-hs'].steps.filter((step) => step.id === 'stage-selection');
	assert.deepEqual(unitSelection, [
		{
			name: 'Admit the authored unit lot',
			id: 'stage-selection',
			run: `node ${repoPaths.rel('tools.ci')}/macos-stage-roles.cjs select unit`
		}
	]);
	assert.equal(
		macJobs['test-hs'].steps.indexOf(unitSelection[0]),
		1,
		'Unit selects before products'
	);
	const unitRecord = macJobs['test-hs'].steps.filter(
		(step) => step.name === 'Record actual stage role outcome'
	);
	assert.equal(unitRecord.length, 1, 'Unit keeps one actual receipt writer');
	assert.deepEqual(unitRecord[0].env, {
		MACOS_STAGE_CELL: '${{ steps.stage-selection.outputs.cell }}',
		MACOS_STAGE_RESULT: '${{ job.status }}'
	});
	// The Integration cell records exactly the one cell its stage plans.
	const integrationRecord = macJobs['integration-hs'].steps.filter(
		(step) => step.name === 'Record actual stage role outcome'
	);
	assert.equal(integrationRecord.length, 1, 'Integration keeps one actual receipt writer');
	assert.deepEqual(integrationRecord[0].env, {
		MACOS_STAGE_CELL: JSON.stringify(
			macPlans.plan('integration', {
				source_sha: 'a'.repeat(40),
				run_id: '1',
				event_name: 'push',
				release: false,
				scenarios: ['clean']
			})[0]
		),
		MACOS_STAGE_RESULT: '${{ job.status }}'
	});
	// Each job names the stage it receives; Build admits E2E and the test build admits Build.
	for (const [id, prior] of [
		['integration-hs', 'integration'],
		['e2e-hs', 'e2e'],
		['package-macos', 'build'],
		['launch', 'testbuild']
	]) {
		const admissions = macJobs[id].steps.filter((step) => step.id === 'stage-admission');
		assert.deepEqual(admissions, [
			{
				name: 'Admit complete successful predecessor stage',
				id: 'stage-admission',
				env: { MACOS_STAGE_NEEDS: '${{ toJSON(needs) }}' },
				run: `node ${repoPaths.rel('tools.ci')}/macos-stage-roles.cjs admit ${prior} "$RUNNER_TEMP/macos-stage-inputs" "$RUNNER_TEMP/macos-stage-prior.json"`
			}
		]);
		assert.equal(macJobs[id].steps.indexOf(admissions[0]), 2, `${id} admits before products`);
	}
	const originalSilence = YAML.parse('job:\n' + LEASE_SILENCE_NATIVE_BODY).job;
	// The E2E stage job checks out once before admission, so a role no longer
	// checks out the same commit again: the original body's checkout is dropped.
	const expectedSilenceSteps = originalSilence.steps
		.filter((step) => step.uses !== 'actions/checkout@v4')
		.map((step) => ({
			...macRole.metadata(step, 'lease-silence-native'),
			if: macRole.condition('lease-silence-native', step.if ?? null)
		}));
	const silenceSteps = YAML.parse(macRole.body(macText, 'lease-silence-native')).steps;
	assert.deepEqual(
		silenceSteps,
		expectedSilenceSteps,
		'lease silence native exact source/artifact owner'
	);
	const context = {
		source_sha: 'a'.repeat(40),
		run_id: '1',
		event_name: 'workflow_dispatch',
		release: false,
		scenarios: ['clean']
	};
	assert.deepEqual(
		[...macPlans.applePlan('e2e', context), ...macPlans.plan('e2e', context)].filter(
			(cell) => cell.role === 'lease-silence-native'
		),
		originalSilence.strategy.matrix.include.map((cell) => ({
			role: 'lease-silence-native',
			...cell,
			timeout_minutes: 20,
			scenario: ''
		})),
		'lease silence exact host, architecture and timeout owner'
	);
	for (const lane of ['macos', 'windows', 'linux']) {
		const caller = jobs.find((job) => job.file === ENTRY_REL && job.id === lane);
		requireEqual(
			raw.field(caller.body, 'uses'),
			`./${repoPaths.rel('github.workflows')}/ci-${lane}.yml`,
			`${lane} actual caller`
		);
		for (const key of ['release', 'prerelease', 'channel', 'tag', 'version']) {
			const value =
				key === 'release'
					? "needs.validate.outputs.release == 'true'"
					: `needs.validate.outputs.${key}`;
			const line = `      ${key}: \${{ ${value} }}\n`;
			if (caller.body.split(line).length !== 2) refuse(`${lane} exact ${key} source binding`);
		}
	}
}
function fromFiles(files) {
	validateRaw(files);
	const projected = files.map((entry) => ({
		...entry,
		text: projectScopedSteps(entry.text, entry.rel)
	}));
	const file = (rel) => {
		const found = projected.find((f) => f.rel === rel);
		if (!found) refuse(`unknown file ${rel}`);
		return found.text;
	};
	const jobs = (rel) => raw.jobsOfText(file(rel), rel);
	const locate = (id) => {
		const found = projected.flatMap((f) => jobs(f.rel)).filter((j) => j.id === id);
		if (found.length !== 1) refuse(`ambiguous/missing raw job ${id}`);
		return found[0];
	};
	const text = () => projected.map((f) => f.text).join('\n');
	const findStep = (name) => {
		const found = projected.flatMap((f) =>
			jobs(f.rel).flatMap((j) =>
				raw
					.steps(j.body)
					.filter((s) => s.name === name)
					.map((s) => ({ file: f.rel, job: j.id, body: s.body }))
			)
		);
		if (found.length !== 1) refuse(`ambiguous/missing projected step ${name}`);
		return found[0];
	};
	return {
		...raw,
		files: () => projected.map((f) => ({ ...f })),
		rawFiles: () => files.map((f) => ({ ...f })),
		file,
		text,
		jobs,
		locate,
		job: (id) => locate(id).body,
		findStep,
		textWithout: (id) => {
			const j = locate(id);
			return projected
				.map((f) => (f.rel === j.file ? f.text.replace(j.body, '') : f.text))
				.join('\n');
		},
		calls: (rel = ENTRY_REL) =>
			jobs(rel)
				.map((j) => ({ id: j.id, uses: raw.field(j.body, 'uses') }))
				.filter((j) => j.uses !== null)
	};
}
function open(root) {
	return fromFiles(raw.open(root).files());
}
module.exports = { ...open(ROOT), open, fromFiles, validateRaw };
