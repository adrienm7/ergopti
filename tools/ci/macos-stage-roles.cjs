// tools/ci/macos-stage-roles.cjs
'use strict';

/** Keeps the six visible Mac stages complete through exact source-bound stage receipts. */
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { parseClosedJson, LAUNCH_QUALIFICATION_MATRIX } = require('./dev-release-qualification.cjs');
const STAGES = ['unit', 'integration', 'e2e', 'build', 'testbuild'];
/**
 * The jobs of each stage, in workflow order. A matrix cell cannot need another
 * cell, so the clean managed Ollama builds run in a job of their own that the
 * E2E job needs: the cells that receive a build start only once it is sealed,
 * instead of polling for an artifact whose producer may still be queued behind
 * the account's five macOS runners (the Intel handoff of run 44072500520
 * never arrived within the receiver's bound).
 */
const STAGE_JOBS = Object.freeze({
	unit: Object.freeze(['test-hs']),
	integration: Object.freeze(['integration-hs']),
	e2e: Object.freeze(['e2e-ollama-build', 'e2e-hs']),
	build: Object.freeze(['package-macos']),
	testbuild: Object.freeze(['launch'])
});
/** The roles a job runs when its stage has several jobs; the stage's other job runs every other role. */
const JOB_ROLES = Object.freeze({ 'e2e-ollama-build': Object.freeze(['managed-ollama-build']) });
/** The jobs of its own stage a job needs, beside the jobs of the predecessor stages. */
const JOB_NEEDS = Object.freeze({ 'e2e-hs': Object.freeze(['e2e-ollama-build']) });
/**
 * The stages each stage admits directly. The lane is strictly sequential:
 * Integration follows Unit, E2E follows Integration, Build packages only after
 * E2E succeeded, and the test build (Install and launch) admits Build alone, so
 * every receipt chain names each earlier stage exactly once, in STAGES order,
 * and the verdict proof covers all five stages. No stage runs beside another.
 */
const PREDECESSORS = Object.freeze({
	unit: Object.freeze([]),
	integration: Object.freeze(['unit']),
	e2e: Object.freeze(['integration']),
	build: Object.freeze(['e2e']),
	testbuild: Object.freeze(['build'])
});

/** The stages a receipt of one stage carries before itself: its transitive predecessors, in STAGES order. */
function priorStages(stage) {
	assert.ok(STAGES.includes(stage), 'Unknown stage');
	const found = new Set();
	const visit = (name) => {
		for (const predecessor of PREDECESSORS[name]) {
			found.add(predecessor);
			visit(predecessor);
		}
	};
	visit(stage);
	return STAGES.filter((name) => found.has(name));
}

/** A chain row without its attempts, which may differ after a legitimate partial rerun. */
function meaning(row) {
	return { stage: row.stage, cells: row.cells.map(({ attempt, ...value }) => value) };
}

/** The newest producer attempt of one chain row. */
function newestAttempt(row) {
	return Math.max(...row.cells.map((cell) => cell.attempt));
}
const fields = (value, names) =>
	assert.deepEqual(
		Object.keys(value).sort(),
		[...names].sort(),
		'Closed stage receipt fields required'
	);

function validateContext(value) {
	fields(value, ['source_sha', 'run_id', 'event_name', 'release', 'scenarios']);
	assert.match(value.source_sha, /^[a-f0-9]{40}$/);
	assert.match(value.run_id, /^[1-9][0-9]*$/);
	assert.ok(['push', 'pull_request', 'workflow_dispatch'].includes(value.event_name));
	assert.equal(typeof value.release, 'boolean');
	assert.ok(Array.isArray(value.scenarios) && value.scenarios.length > 0);
	assert.ok(
		value.scenarios.every((name) => typeof name === 'string' && /^[a-z][a-z0-9_]*$/.test(name))
	);
	assert.equal(new Set(value.scenarios).size, value.scenarios.length);
	return value;
}

/**
 * The one owner of each cell host: its runner label and, on macOS, the
 * version every job, lot and step name states. The Swift launcher classes
 * run on macOS 15 in the Managed Ollama cells and again on macOS 26 in the
 * launcher-native cell; that repetition is deliberate cross-version coverage,
 * not duplicated work to remove.
 */
const HOSTS = Object.freeze({
	stubbed: Object.freeze({ runner: 'ubuntu-latest', macos: null }),
	arm64: Object.freeze({ runner: 'macos-15', macos: '15' }),
	amd64: Object.freeze({ runner: 'macos-15-intel', macos: '15' }),
	host: Object.freeze({ runner: 'macos-latest', macos: '26' })
});

/**
 * The build host of a run that publishes nothing: the same macOS, Xcode and SDK as
 * HOSTS.host, on Intel. GitHub had no Apple silicon Mac for 41 of 80 jobs on
 * 2026-12-22 and 23, and Build waited behind them; the application is universal, so
 * its processor does not matter. A release keeps Apple silicon (maintainer,
 * 2026-12-23).
 */
const DEV_BUILD_RUNNER = 'macos-26-intel';

/** A cell of the build host, on the machine this run may use for it. */
function buildHostCell(role, timeout, release) {
	const selected = cell(role, 'host', timeout);
	return release ? selected : { ...selected, runner: DEV_BUILD_RUNNER };
}

function cell(role, architecture, timeout, scenario = '') {
	assert.ok(Object.hasOwn(HOSTS, architecture), 'Unknown cell host');
	return {
		role,
		runner: HOSTS[architecture].runner,
		architecture,
		timeout_minutes: timeout,
		scenario
	};
}

/** The macOS version a cell runs on, as its names state it ("macOS 15"). */
function macosName(architecture) {
	assert.ok(Object.hasOwn(HOSTS, architecture) && HOSTS[architecture].macos, 'Not a macOS host');
	return 'macOS ' + HOSTS[architecture].macos;
}

/** Refuses a macOS runner whose actual version is not the one its names state. */
function confirmMacosVersion(selected, productVersion) {
	const architecture =
		selected.runner === DEV_BUILD_RUNNER
			? 'host'
			: Object.keys(HOSTS).find((key) => HOSTS[key].runner === selected.runner);
	assert.ok(architecture && HOSTS[architecture].macos, 'Not a macOS cell runner');
	assert.match(
		String(productVersion),
		/^[1-9][0-9]*(?:\.[0-9]+)*$/,
		'Invalid macOS product version'
	);
	assert.equal(
		String(productVersion).split('.')[0],
		HOSTS[architecture].macos,
		'The runner is not the ' + macosName(architecture) + ' its names state'
	);
}

const MODULE_GROUPS = path.resolve(
	__dirname,
	'../../apps/ergoptia/src/macos/tests/support/module_groups.lua'
);
let unitGroupNames;
// The module group the Integration stage runs instead of a Unit cell.
const INTEGRATION_GROUP = 'integration';
// Stages of one fixed cell: no human lot matrix, no lot metadata to admit.
const SINGLE_CELL_STAGES = Object.freeze(['integration', 'build']);

/**
 * The Lua runner's domain groups, in order, read from their one owner
 * (run.lua --module=<group>). Each names one Unit cell, except the integration
 * group, which the Integration cell runs; the groups partition the suite, so
 * the Unit cells and the Integration cell together run every test module once.
 */
function unitGroups() {
	if (unitGroupNames) return unitGroupNames.slice();
	const source = fs.readFileSync(MODULE_GROUPS, 'utf8').replace(/\r\n/g, '\n');
	const table = /^M\.GROUPS = \{\n([\s\S]*?)\n\}\n/m.exec(source);
	assert.ok(table, 'module_groups.lua must declare M.GROUPS');
	const entries = table[1].split('\n').filter((line) => /^\t\{ name = /.test(line));
	const names = entries.map(
		(line) => /^\t\{ name = "([a-z][a-z0-9_]*)", prefixes = /.exec(line)?.[1]
	);
	assert.ok(names.length > 0, 'module_groups.lua declares no group');
	assert.ok(names.every(Boolean), 'Every module group needs a one-line literal name');
	assert.equal(new Set(names).size, names.length, 'Duplicate module group');
	assert.match(
		entries[entries.length - 1],
		/prefixes = \{\} \},?$/,
		'The last group must be the catch-all'
	);
	assert.equal(names[0], INTEGRATION_GROUP, 'The integration group must claim its files first');
	unitGroupNames = names.slice(1);
	return unitGroupNames.slice();
}

/** Authored roles retain the original operating systems, architectures and job bounds. */
function plan(stage, context) {
	validateContext(context);
	if (stage === 'unit')
		return unitGroups().map((group) => cell('lua-unit-meta', 'stubbed', 360, group));
	// The Lua modules the integration group of module_groups.lua wires together
	// for real: one cell, on the stubbed host like the unit cells.
	if (stage === 'integration') return [cell('lua-integration', 'stubbed', 20, INTEGRATION_GROUP)];
	// Each managed-ollama-build cell runs the clean native source build of the
	// managed-ollama-native cell of its architecture in the e2e-ollama-build job,
	// which the E2E job needs (STAGE_JOBS); the sealed bytes travel through
	// tools/ci/managed-ollama-handoff.cjs.
	// The Intel managed-ollama-native role runs as two cells: its XCTest cohorts
	// ("xctest") beside the runtime receiving ("runtime"). Apple silicon keeps
	// one cell that runs both.
	// launcher-native runs the full launcher XCTest and the native probes on the
	// build host, so Build only builds, packages and signs. Outside a release both
	// run on Intel (DEV_BUILD_RUNNER).
	// The account runs five macOS jobs at a time and starts each job's cells in
	// this order: the Intel build first, the longest of the two builds (about
	// 12 min on run 44072500520); then the Intel cells, the launcher cell (the
	// longest E2E cell, about 16 min), and the short tooltip cell and the
	// dispatch-only cells last.
	if (stage === 'e2e') {
		const rows = [
			cell('e2e-hs', 'stubbed', 360),
			cell('managed-ollama-build', 'amd64', 60),
			cell('managed-ollama-native', 'amd64', 45, 'xctest'),
			cell('managed-ollama-native', 'amd64', 60, 'runtime'),
			cell('managed-ollama-build', 'arm64', 60),
			cell('managed-ollama-native', 'arm64', 60),
			buildHostCell('launcher-native', 30, context.release),
			cell('tooltip-canvas', 'arm64', 10)
		];
		if (context.event_name === 'workflow_dispatch' && !context.release)
			rows.push(
				cell('item36-native', 'host', 25),
				cell('lease-silence-native', 'arm64', 20),
				cell('lease-silence-native', 'amd64', 20)
			);
		return rows;
	}
	if (stage === 'build') return [buildHostCell('package-macos', 45, context.release)];
	assert.equal(stage, 'testbuild');
	return testbuildCells(context.scenarios, context.release);
}

/**
 * The launch jobs of one run. The account runs five macOS jobs at a time, so
 * four launch lots beside the cold bootstrap start together instead of one
 * scenario per job in waves of five.
 */
const LAUNCH_LOTS = 4;
const LAUNCH_SETUP_MINUTES = 6;
const LAUNCH_SCENARIO_MINUTES = 5;
// A lot is its scenarios in canonical order, joined; no scenario name holds it.
const LOT_SEPARATOR = '__';
// The macOS 26 lot then builds its own application and receives the cold MLX
// bootstrap (about two minutes of build and a receiver bounded at 35).
const COLD_MLX_MINUTES = 45;

/**
 * The Install and launch cells of one profile. Each runner launches every
 * scenario once across its lots. The last Apple silicon lot runs on the build
 * host (macOS 26) instead of macOS 15 and, after its scenarios, receives the
 * cold MLX bootstrap of an application it builds itself, the check Build used
 * to run before signing: the stage covers macOS 15 and 26 and still holds five
 * macOS jobs, the account's runner budget.
 */
function testbuildCells(scenarios, release) {
	assert.equal(typeof release, 'boolean', 'Invalid release profile');
	const architectures = release ? ['arm64', 'amd64'] : ['arm64'];
	const launches = architectures.flatMap((architecture) => {
		const lots = launchLots(scenarios, architectures.length);
		if (architecture !== 'arm64') return lots.map((lot) => launchCell(architecture, lot, 0));
		assert.ok(lots.length >= 2, 'Apple silicon needs a macOS 15 and a macOS 26 lot');
		const host = lots[lots.length - 1];
		assert.ok(
			host.every((name) => !LAUNCH_QUALIFICATION_MATRIX.scenarios.includes(name)),
			'A scenario whose deferrable launch receipt names macOS 15 cannot run on macOS 26'
		);
		return [
			...lots.slice(0, -1).map((lot) => launchCell(architecture, lot, 0)),
			launchCell('host', host, COLD_MLX_MINUTES)
		];
	});
	return [...launches, cell('cold-bootstrap-native', 'arm64', 90)];
}

/** One launch lot on one host, bounded by its scenarios and any cold receiving. */
function launchCell(architecture, lot, extraMinutes) {
	return cell(
		'launch',
		architecture,
		LAUNCH_SETUP_MINUTES + LAUNCH_SCENARIO_MINUTES * lot.length + extraMinutes,
		lot.join(LOT_SEPARATOR)
	);
}

/** Whether a test-build cell receives the cold MLX bootstrap of the application it builds. */
function receivesColdBootstrap(selected) {
	return (
		selected.role === 'cold-bootstrap-native' ||
		(selected.role === 'launch' && selected.architecture === 'host')
	);
}

/** The runner of every macOS cell an Install and launch cell can be. */
function launchRunners() {
	return ['arm64', 'amd64', 'host'].map((architecture) => HOSTS[architecture].runner);
}

/** Splits the canonical scenarios into contiguous, balanced, non-empty lots per runner. */
function launchLots(scenarios, runnerCount) {
	assert.ok([1, 2].includes(runnerCount), 'Unknown launch runner count');
	assert.ok(
		scenarios.every((name) => !name.includes(LOT_SEPARATOR)),
		'A scenario name holds the lot separator'
	);
	const count = LAUNCH_LOTS / runnerCount;
	const lots = [];
	for (let index = 0; index < count; index++) {
		const lot = scenarios.slice(
			Math.round((index * scenarios.length) / count),
			Math.round(((index + 1) * scenarios.length) / count)
		);
		if (lot.length > 0) lots.push(lot);
	}
	assert.deepEqual(lots.flat(), scenarios, 'Every scenario belongs to exactly one lot');
	return lots;
}

/** The scenarios of one launch lot, each a canonical scenario name. */
function lotScenarios(scenario) {
	const names = scenario.split(LOT_SEPARATOR);
	assert.ok(
		names.every((name) => /^[a-z][a-z0-9]*(?:_[a-z0-9]+)*$/.test(name)),
		'Invalid launch lot'
	);
	assert.equal(new Set(names).size, names.length, 'Duplicate launch lot scenario');
	return names;
}

/** Gives an admitted cell one human label without changing its runtime identity. */
function humanLot(stage, selected) {
	fields(selected, ['role', 'runner', 'architecture', 'timeout_minutes', 'scenario']);
	return roleLot(stage, selected.role, selected.architecture, selected.scenario);
}

/** Names an existing role without asserting a runtime cell or constructing a CI context. */
function roleLot(stage, role, architecture, scenario) {
	for (const [name, value] of Object.entries({ stage, role, architecture, scenario }))
		assert.equal(typeof value, 'string', 'Invalid human lot ' + name);
	const native = () => {
		assert.ok(['arm64', 'amd64'].includes(architecture), 'Unknown human lot architecture');
		return macosName(architecture) + ', ' + (architecture === 'arm64' ? 'Apple silicon' : 'Intel');
	};
	if (stage === 'unit' && role === 'lua-unit-meta') {
		assert.equal(architecture, 'stubbed');
		assert.ok(unitGroups().includes(scenario), 'Unknown Unit module group');
		return scenario;
	}
	if (stage === 'testbuild' && role === 'launch') {
		const names = lotScenarios(scenario).map((name) => name.replace(/_/g, ' '));
		// The macOS 26 lot also receives the cold MLX bootstrap after its scenarios.
		if (architecture === 'host')
			return (
				'Installed app: ' +
				names.join(', ') +
				', cold MLX bootstrap (' +
				macosName(architecture) +
				')'
			);
		return 'Installed app: ' + names.join(', ') + ' (' + native() + ')';
	}
	if (
		stage === 'e2e' &&
		role === 'managed-ollama-native' &&
		['runtime', 'xctest'].includes(scenario)
	) {
		assert.equal(architecture, 'amd64', 'Only the Intel managed native role is split');
		// The runtime cell keeps the name the build handoff and Build wait for.
		return (scenario === 'runtime' ? 'Managed Ollama (' : 'Native XCTest (') + native() + ')';
	}
	assert.equal(scenario, '', 'Unexpected scenario for this human lot');
	switch (stage + '/' + role) {
		case 'e2e/e2e-hs':
			assert.equal(architecture, 'stubbed');
			return 'Virtual-keyboard replay (stubbed)';
		case 'e2e/tooltip-canvas':
			assert.equal(architecture, 'arm64');
			return 'Tooltip canvas (' + native() + ')';
		case 'e2e/managed-ollama-native':
			return 'Managed Ollama (' + native() + ')';
		case 'e2e/managed-ollama-build':
			return 'Managed Ollama build (' + native() + ')';
		case 'e2e/item36-native':
			assert.equal(architecture, 'host');
			return 'Archive update controls (' + macosName(architecture) + ')';
		case 'e2e/launcher-native':
			assert.equal(architecture, 'host');
			return 'Launcher XCTest and native probes (' + macosName(architecture) + ')';
		case 'e2e/lease-silence-native':
			return 'Lease silence (' + native() + ')';
		case 'testbuild/cold-bootstrap-native':
			assert.equal(architecture, 'arm64');
			return 'Cold native bootstrap (' + native() + ')';
		default:
			throw new Error('Unknown human lot stage or role');
	}
}

/** Separates the only matrix axis from the complete canonical cell metadata. */
function displayPlan(stage, context) {
	assert.ok(['unit', 'e2e', 'testbuild'].includes(stage), 'Stage has no human lot matrix');
	const rows = plan(stage, context);
	const lots = rows.map((selected) => humanLot(stage, selected));
	assert.equal(new Set(lots).size, rows.length, 'Duplicate human lot label');
	return {
		matrix: { lot: lots },
		metadata: Object.fromEntries(lots.map((lot, index) => [lot, rows[index]]))
	};
}

/** The job of its stage that runs one cell: the job owning its role, else the stage's general job. */
function jobOf(stage, selected) {
	assert.ok(STAGES.includes(stage), 'Unknown stage');
	const owners = STAGE_JOBS[stage].filter((job) => JOB_ROLES[job]?.includes(selected.role));
	if (owners.length === 1) return owners[0];
	const general = STAGE_JOBS[stage].filter((job) => !Object.hasOwn(JOB_ROLES, job));
	assert.equal(general.length, 1, 'One general job per stage');
	return general[0];
}

/** The job output carrying one job's lot matrix: the general job keeps the stage's name. */
function matrixOutput(stage, job) {
	assert.ok(STAGES.includes(stage) && STAGE_JOBS[stage].includes(job), 'Unknown stage job');
	return (Object.hasOwn(JOB_ROLES, job) ? job.replace(/-/g, '_') : stage) + '_matrix';
}

/** Splits one stage's lots by the job that runs them, every job keeping the plan order. */
function jobMatrices(stage, context) {
	const displayed = displayPlan(stage, context);
	const matrices = Object.fromEntries(
		STAGE_JOBS[stage].map((job) => [
			job,
			{
				lot: displayed.matrix.lot.filter((lot) => jobOf(stage, displayed.metadata[lot]) === job)
			}
		])
	);
	// GitHub refuses a matrix job without a row instead of skipping it.
	for (const [job, matrix] of Object.entries(matrices))
		assert.ok(matrix.lot.length > 0, 'Job ' + job + ' has no lot');
	return matrices;
}

/** The job one admitted lot must run in, so a cell cannot run under a job that skipped its needs. */
function lotJob(stage, lot, metadata, context) {
	if (SINGLE_CELL_STAGES.includes(stage)) return STAGE_JOBS[stage][0];
	return jobOf(stage, selectLot(stage, lot, metadata, context));
}

/** Refuses a partial or altered map before returning the unchanged canonical cell. */
function selectLot(stage, lot, metadata, context) {
	const expected = displayPlan(stage, context);
	assert.deepEqual(metadata, expected.metadata, 'Complete human lot metadata map differs');
	assert.ok(
		typeof lot === 'string' && Object.hasOwn(expected.metadata, lot),
		'Missing or foreign human lot'
	);
	return expected.metadata[lot];
}

/** Unit lots are the module groups and need no predecessor to produce their metadata map. */
function selectUnitLot(lot, context) {
	return selectLot('unit', lot, displayPlan('unit', context).metadata, context);
}

/**
 * Validate the receiver's complete lot map, then every direct predecessor
 * aggregate, before reading prior receipts. Each predecessor stage is admitted
 * whole; a receipt of any other stage, a missing stage or two different
 * histories of a shared earlier stage refuse.
 */
function admit(receiver, lot, metadata, needs, context, currentAttempt, receive) {
	assert.ok(
		['integration', 'e2e', 'build', 'testbuild'].includes(receiver),
		'Unknown receiving stage'
	);
	const job = SINGLE_CELL_STAGES.includes(receiver)
		? STAGE_JOBS[receiver][0]
		: jobOf(receiver, selectLot(receiver, lot, metadata, context));
	const predecessors = PREDECESSORS[receiver];
	const result = aggregate(needs, predecessors, JOB_NEEDS[job] ?? []);
	assert.equal(typeof receive, 'function', 'Missing prior receipt reader');
	const receipts = receive();
	assert.ok(Array.isArray(receipts), 'Prior stage receipts must be a list');
	for (const receipt of receipts)
		assert.ok(
			receipt !== null && typeof receipt === 'object' && predecessors.includes(receipt.stage),
			'Foreign stage receipt'
		);
	const proofs = predecessors.map((stage) =>
		union(
			stage,
			receipts.filter((receipt) => receipt.stage === stage),
			result,
			context,
			currentAttempt
		)
	);
	return join(receiver, proofs, context);
}

/** Joins admitted predecessor proofs into the receiver's exact prior chain. */
function join(receiver, proofs, context) {
	const byStage = new Map();
	for (const proof of proofs) {
		fields(proof, ['context', 'chain']);
		assert.deepEqual(proof.context, context, 'Foreign source, run or expected role context');
		for (const row of proof.chain) {
			const known = byStage.get(row.stage);
			if (known === undefined) {
				byStage.set(row.stage, row);
				continue;
			}
			assert.deepEqual(meaning(row), meaning(known), 'Conflicting predecessor receipt chain');
			// Keep the earliest successful witness, as union does inside one stage.
			if (newestAttempt(row) < newestAttempt(known)) byStage.set(row.stage, row);
		}
	}
	const chain = priorStages(receiver).map((stage) => byStage.get(stage));
	assert.ok(
		chain.every(Boolean) && byStage.size === chain.length,
		'Missing, repeated or reordered prior stage'
	);
	validateChain(chain, receiver, context);
	return { context, chain };
}

/** Bind the visible lot to the original receipt cell without extending the receipt schema. */
function recordLot(stage, selected, result, prior, context, host, attempt, lot, metadata) {
	if (!SINGLE_CELL_STAGES.includes(stage)) {
		const expected =
			stage === 'unit' ? selectUnitLot(lot, context) : selectLot(stage, lot, metadata, context);
		assert.deepEqual(selected, expected, 'Selected human lot and receipt cell differ');
		assert.equal(humanLot(stage, selected), lot, 'Receipt human lot differs');
	}
	return record(stage, selected, result, prior, context, host, attempt);
}

function identity(value) {
	return [value.role, value.runner, value.scenario].join('/');
}

function validateHost(host, selected) {
	fields(host, ['os', 'architecture']);
	assert.equal(
		host.os,
		selected.runner === 'ubuntu-latest' ? 'linux' : 'darwin',
		'Wrong OS for stage role'
	);
	const expected = { arm64: 'arm64', amd64: 'x64' }[selected.architecture];
	if (expected) assert.equal(host.architecture, expected, 'Wrong architecture for stage role');
	else assert.ok(['arm64', 'x64'].includes(host.architecture), 'Unsupported host architecture');
}

function validateCells(stage, rows, context) {
	const expected = plan(stage, context),
		byIdentity = new Map();
	assert.equal(rows.length, expected.length, 'Missing or extra stage role receipt');
	for (const row of rows) {
		fields(row, ['cell', 'host', 'result', 'attempt']);
		const key = identity(row.cell);
		assert.ok(!byIdentity.has(key), 'Duplicate stage role receipt');
		const wanted = expected.find((candidate) => identity(candidate) === key);
		assert.ok(wanted, 'Unexpected stage role receipt');
		assert.deepEqual(row.cell, wanted, 'Changed role, runtime, runner or bound');
		validateHost(row.host, wanted);
		assert.equal(row.result, 'success', 'Stage role did not succeed');
		assert.ok(Number.isSafeInteger(row.attempt) && row.attempt > 0, 'Invalid producer attempt');
		byIdentity.set(key, row);
	}
	return expected.map((wanted) => byIdentity.get(identity(wanted)));
}

function validateChain(chain, beforeStage, context) {
	assert.ok(Array.isArray(chain));
	assert.deepEqual(
		chain.map((row) => row?.stage),
		priorStages(beforeStage),
		'Missing, repeated or reordered prior stage'
	);
	const newest = new Map();
	for (const row of chain) {
		fields(row, ['stage', 'cells']);
		assert.deepEqual(row.cells, validateCells(row.stage, row.cells, context));
		// A stage runs after its own predecessors.
		const priorAttempt = Math.max(
			0,
			...PREDECESSORS[row.stage].map((stage) => newest.get(stage) ?? 0)
		);
		assert.ok(
			row.cells.every((cell) => cell.attempt >= priorAttempt),
			'Backward predecessor attempt lineage'
		);
		newest.set(row.stage, newestAttempt(row));
	}
	return chain;
}

/**
 * The direct GitHub matrix aggregates are admitted before any receipt is
 * consumed: every job of the predecessor stages, which must have succeeded, plus
 * the jobs of its own stage the receiving job needs (sameStage), which only
 * have to be over: one result covers all their cells, and the cell that
 * receives a build admits that build by itself (managed-ollama-handoff.cjs).
 * The next stage still requires a receipt of every cell, these jobs' included.
 */
function aggregate(needs, stages, sameStage = []) {
	const names = typeof stages === 'string' ? [stages] : stages;
	assert.ok(
		Array.isArray(names) && names.length > 0 && names.every((stage) => STAGES.includes(stage)),
		'Unknown predecessor stage'
	);
	assert.ok(Array.isArray(sameStage), 'Same-stage needs must be a list');
	const jobs = [...names.flatMap((stage) => STAGE_JOBS[stage]), ...sameStage];
	fields(needs, jobs);
	for (const job of jobs) {
		if (!sameStage.includes(job))
			assert.equal(needs[job].result, 'success', 'Direct predecessor aggregate did not succeed');
		else
			// GitHub starts a job once those it needs are over, and names a job no
			// runner took « abandoned », which its documentation does not list: the
			// two values that mean it was never asked for are refused, not a list
			// of the ways to end.
			assert.ok(
				typeof needs[job].result === 'string' && !['', 'skipped'].includes(needs[job].result),
				'A job of the same stage was not asked for'
			);
	}
	return 'success';
}

function union(stage, receipts, result, context, currentAttempt) {
	assert.equal(result, 'success', 'Direct predecessor aggregate did not succeed');
	assert.ok(
		Number.isSafeInteger(currentAttempt) && currentAttempt > 0,
		'Invalid receiving attempt'
	);
	validateContext(context);
	assert.ok(STAGES.includes(stage));
	assert.ok(Array.isArray(receipts));
	let prior,
		priorWitnessAttempt = Infinity;
	const rows = receipts.map((receipt) => {
		fields(receipt, ['schema', 'context', 'stage', 'cell', 'host', 'result', 'attempt', 'prior']);
		assert.equal(receipt.schema, 1);
		assert.deepEqual(receipt.context, context, 'Foreign source, run or expected role context');
		assert.equal(receipt.stage, stage, 'Foreign stage receipt');
		validateChain(receipt.prior, stage, context);
		assert.ok(receipt.attempt <= currentAttempt, 'Future producer attempt');
		for (const previous of receipt.prior)
			for (const row of previous.cells)
				assert.ok(row.attempt <= receipt.attempt, 'Predecessor from a future attempt');
		if (prior === undefined) prior = receipt.prior;
		else {
			// Attempt metadata can differ after a legitimate partial rerun of the same source/run.
			assert.deepEqual(
				receipt.prior.map(meaning),
				prior.map(meaning),
				'Conflicting predecessor receipt chain'
			);
		}
		// Preserve a real admitted earlier chain when successful cells survive partial reruns.
		if (receipt.attempt < priorWitnessAttempt) {
			prior = receipt.prior;
			priorWitnessAttempt = receipt.attempt;
		}
		return {
			cell: receipt.cell,
			host: receipt.host,
			result: receipt.result,
			attempt: receipt.attempt
		};
	});
	const cells = validateCells(stage, rows, context);
	return { context, chain: [...prior, { stage, cells }] };
}

/** Successful earlier attempts may be retained by GitHub's rerun-failed-jobs behavior. */
function record(stage, selected, result, prior, context, host, attempt) {
	assert.ok(STAGES.includes(stage));
	validateContext(context);
	fields(prior, ['context', 'chain']);
	assert.deepEqual(prior.context, context);
	validateChain(prior.chain, stage, context);
	assert.ok(['success', 'failure', 'cancelled'].includes(result));
	const wanted = plan(stage, context).find((row) => identity(row) === identity(selected));
	assert.ok(wanted, 'Unplanned role cannot publish a receipt');
	assert.deepEqual(selected, wanted);
	validateHost(host, wanted);
	assert.ok(Number.isSafeInteger(attempt) && attempt > 0);
	for (const previous of prior.chain)
		for (const row of previous.cells)
			assert.ok(row.attempt <= attempt, 'Predecessor from a future attempt');
	return { schema: 1, context, stage, cell: selected, host, result, attempt, prior: prior.chain };
}

function legacyNeeds(proof, context) {
	fields(proof, ['context', 'chain']);
	assert.deepEqual(proof.context, context);
	assert.deepEqual(
		proof.chain.map((row) => row.stage),
		STAGES
	);
	for (const row of proof.chain) {
		fields(row, ['stage', 'cells']);
		assert.deepEqual(row.cells, validateCells(row.stage, row.cells, context));
	}
	return Object.fromEntries(
		[
			'test-hs',
			'integration-hs',
			'e2e-hs',
			'package-macos',
			'launch',
			'tooltip-canvas',
			'managed-ollama-native',
			'cold-bootstrap-native'
		].map((id) => [id, { result: 'success' }])
	);
}

/** Uses publication-plan's bounded handle admission with this producer's pretty JSON image. */
function read(file) {
	const before = fs.lstatSync(file, { bigint: true });
	assert.ok(before.isFile() && !before.isSymbolicLink(), 'Stage receipt is not a regular file');
	assert.ok(before.size > 0n && before.size <= 65536n, 'Stage receipt size is invalid');
	const fd = fs.openSync(
		file,
		fs.constants.O_RDONLY | fs.constants.O_NONBLOCK | (fs.constants.O_NOFOLLOW || 0)
	);
	try {
		const acquired = fs.fstatSync(fd, { bigint: true });
		const same = (a, b) =>
			['dev', 'ino', 'size', 'mtimeNs', 'ctimeNs'].every((key) => a[key] === b[key]);
		assert.ok(
			acquired.isFile() && same(before, acquired),
			'Stage receipt changed before acquisition'
		);
		const bytes = Buffer.alloc(Number(acquired.size) + 1);
		assert.equal(
			fs.readSync(fd, bytes, 0, bytes.length, 0),
			Number(acquired.size),
			'Stage receipt read is incomplete or grew'
		);
		const after = fs.lstatSync(file, { bigint: true });
		assert.ok(
			after.isFile() &&
				!after.isSymbolicLink() &&
				same(acquired, fs.fstatSync(fd, { bigint: true })) &&
				same(acquired, after),
			'Stage receipt changed during reading'
		);
		const raw = bytes.subarray(0, Number(acquired.size));
		const value = parseClosedJson(raw.toString('utf8'));
		assert.ok(
			raw.equals(Buffer.from(JSON.stringify(value, null, 2) + '\n', 'utf8')),
			'Stage receipt bytes are not canonical'
		);
		return value;
	} finally {
		fs.closeSync(fd);
	}
}

function readReceipts(directory, depth = 0) {
	assert.ok(depth <= 1, 'Nested artifact directory is unexpected');
	const metadata = fs.lstatSync(directory);
	assert.ok(
		metadata.isDirectory() && !metadata.isSymbolicLink(),
		'A regular stage artifact directory is required'
	);
	return fs.readdirSync(directory, { withFileTypes: true }).flatMap((entry) => {
		assert.ok(!entry.isSymbolicLink(), 'Linked stage artifact refused');
		const file = path.join(directory, entry.name);
		if (entry.isDirectory()) return readReceipts(file, depth + 1);
		assert.ok(entry.isFile() && entry.name === 'receipt.json', 'Foreign stage artifact member');
		return [read(file)];
	});
}

function environmentContext() {
	const release = process.env.ERGOPTI_DEV_RELEASE_RELEASE;
	assert.ok(['true', 'false'].includes(release));
	const profile = release === 'true' ? 'release' : 'ci';
	const raw = execFileSync(
		'python3',
		['tools/diagnostics/macos_launch_gate.py', '--print-matrix', profile],
		{ encoding: 'utf8', timeout: 30000 }
	);
	assert.match(raw.trim(), /^scenarios=/);
	return validateContext({
		source_sha: process.env.GITHUB_SHA,
		run_id: process.env.GITHUB_RUN_ID,
		event_name: process.env.GITHUB_EVENT_NAME,
		release: release === 'true',
		scenarios: JSON.parse(raw.trim().slice('scenarios='.length))
	});
}

function save(file, value) {
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, JSON.stringify(value, null, 2) + '\n', { flag: 'wx' });
}

function main(args) {
	const [command, stage, input, output] = args;
	const context = environmentContext();
	if (command === 'plan') {
		assert.equal(args.length, 2);
		assert.ok(['e2e', 'testbuild'].includes(stage));
		if (stage === 'testbuild')
			assert.deepEqual(
				JSON.parse(process.env.MACOS_LAUNCH_SCENARIOS),
				context.scenarios,
				'Build scenario output differs from canonical owner'
			);
		const displayed = displayPlan(stage, context);
		const matrices = jobMatrices(stage, context);
		fs.appendFileSync(
			process.env.GITHUB_OUTPUT,
			STAGE_JOBS[stage]
				.map((job) => matrixOutput(stage, job) + '=' + JSON.stringify(matrices[job]) + '\n')
				.join('') +
				stage +
				'_metadata=' +
				JSON.stringify(displayed.metadata) +
				'\n'
		);
	} else if (command === 'select') {
		assert.equal(args.length, 2);
		assert.equal(stage, 'unit');
		const selected = selectUnitLot(process.env.MACOS_STAGE_LOT, context);
		fs.appendFileSync(process.env.GITHUB_OUTPUT, 'cell=' + JSON.stringify(selected) + '\n');
	} else if (command === 'admit') {
		assert.equal(args.length, 4);
		assert.equal(
			process.env.GITHUB_JOB,
			lotJob(
				stage,
				process.env.MACOS_STAGE_LOT,
				SINGLE_CELL_STAGES.includes(stage)
					? undefined
					: parseClosedJson(process.env.MACOS_STAGE_METADATA),
				context
			),
			'The lot runs in another job of its stage'
		);
		// A macOS cell runs on the macOS version its job and lot names state.
		if (process.platform === 'darwin')
			confirmMacosVersion(
				SINGLE_CELL_STAGES.includes(stage)
					? plan(stage, context)[0]
					: selectLot(
							stage,
							process.env.MACOS_STAGE_LOT,
							parseClosedJson(process.env.MACOS_STAGE_METADATA),
							context
						),
				execFileSync('sw_vers', ['-productVersion'], { encoding: 'utf8', timeout: 10000 }).trim()
			);
		save(
			output,
			admit(
				stage,
				process.env.MACOS_STAGE_LOT,
				SINGLE_CELL_STAGES.includes(stage)
					? undefined
					: parseClosedJson(process.env.MACOS_STAGE_METADATA),
				parseClosedJson(process.env.MACOS_STAGE_NEEDS),
				context,
				Number(process.env.GITHUB_RUN_ATTEMPT),
				() => readReceipts(input)
			)
		);
	} else if (command === 'record') {
		assert.equal(args.length, 4);
		const prior = input === '-' ? { context, chain: [] } : read(input);
		save(
			output,
			recordLot(
				stage,
				parseClosedJson(process.env.MACOS_STAGE_CELL),
				process.env.MACOS_STAGE_RESULT,
				prior,
				context,
				{ os: process.platform, architecture: process.arch },
				Number(process.env.GITHUB_RUN_ATTEMPT),
				process.env.MACOS_STAGE_LOT,
				['e2e', 'testbuild'].includes(stage)
					? parseClosedJson(process.env.MACOS_STAGE_METADATA)
					: undefined
			)
		);
	} else {
		assert.equal(command, 'verdict');
		assert.equal(args.length, 2);
		const result = aggregate(parseClosedJson(process.env.MACOS_STAGE_NEEDS), 'testbuild');
		const proof = union(
			'testbuild',
			readReceipts(stage),
			result,
			context,
			Number(process.env.GITHUB_RUN_ATTEMPT)
		);
		fs.appendFileSync(
			process.env.GITHUB_OUTPUT,
			'needs=' + JSON.stringify(legacyNeeds(proof, context)) + '\n'
		);
	}
}

module.exports = {
	unitGroups,
	STAGES,
	STAGE_JOBS,
	JOB_ROLES,
	JOB_NEEDS,
	PREDECESSORS,
	DEV_BUILD_RUNNER,
	HOSTS,
	macosName,
	confirmMacosVersion,
	priorStages,
	plan,
	launchLots,
	testbuildCells,
	receivesColdBootstrap,
	launchRunners,
	lotScenarios,
	humanLot,
	roleLot,
	displayPlan,
	jobOf,
	matrixOutput,
	jobMatrices,
	lotJob,
	selectLot,
	selectUnitLot,
	admit,
	recordLot,
	record,
	aggregate,
	union,
	validateChain,
	legacyNeeds,
	readReceipts,
	validateContext
};
if (require.main === module) main(process.argv.slice(2));
