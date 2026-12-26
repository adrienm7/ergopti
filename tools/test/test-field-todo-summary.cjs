// tools/test/test-field-todo-summary.cjs

/**
 * ==============================================================================
 * MODULE: Field TODO Summary Tests
 * DESCRIPTION:
 * Pins tools/dev/field-report/field-todo-summary.py, which gives every point of TODO.md
 * « To confirm on the Mac » its verdict from one macOS field report:
 * 1. a point takes the worst verdict of its checks, a report step it names
 *    decides a passing step, a missing report step fails, a max bounds a count
 *    or a duration, and a collector step is read from steps.txt;
 * 2. a step absent from the run is not_run with its reason (signed_app needs
 *    --installed), never a pass;
 * 3. a point with no check is not_testable with its reason, in the summary
 *    and in the terminal lines;
 * 4. the coverage table of docs/tooling/macos-field-report-coverage.md is the
 *    one the tool generates (--check-doc), and so are the Linux and Windows ones;
 * 5. TODO-tests-windows.md tags every open line of « To confirm on the Windows
 *    PC » with a point its coverage declares once, each point names only steps
 *    the Windows field run declares (or says why none can decide it), and every
 *    step decides a point: the Windows report named steps only (TODO.md, field
 *    report follow-ups, 2026-12-12).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const ROOT = path.resolve(__dirname, '../..');
const TOOL = path.join(ROOT, 'tools/dev/field-report/field-todo-summary.py');
const coverage = JSON.parse(
	fs.readFileSync(
		path.join(ROOT, 'apps/ergoptia/src/macos/diagnostics/data/field_todo_coverage.json'),
		'utf8'
	)
);
let checks = 0;

/** Runs one named check. */
function check(name, body) {
	body();
	checks++;
	console.log(`PASS ${name}`);
}

/** Runs the tool; returns its status and output. */
function run(...args) {
	const result = spawnSync('python3', [TOOL, ...args], { encoding: 'utf8' });
	return { status: result.status, stdout: result.stdout, stderr: result.stderr };
}

/**
 * Writes a report folder: field_run/NN_<step>.json per result, steps.txt.
 * @param {object[]} results Step result documents.
 * @param {string} steps The steps.txt text.
 */
function report(results, steps = '') {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'todo-summary-'));
	fs.mkdirSync(path.join(folder, 'field_run'));
	results.forEach((document, index) => {
		const name = `${String(index + 1).padStart(2, '0')}_${document.step}.json`;
		fs.writeFileSync(
			path.join(folder, 'field_run', name),
			JSON.stringify({ schema: 1, ...document })
		);
	});
	fs.writeFileSync(path.join(folder, 'steps.txt'), steps);
	return folder;
}

/** The summary of a report folder, by point id. */
function summarize(folder, ...flags) {
	const result = run('--report', folder, ...flags);
	assert.equal(result.status, 0, result.stderr);
	const summary = JSON.parse(fs.readFileSync(path.join(folder, 'todo_summary.json'), 'utf8'));
	assert(
		fs.readFileSync(path.join(folder, 'todo_summary.md'), 'utf8').includes('| Point | Verdict |')
	);
	return {
		byId: Object.fromEntries(summary.points.map((point) => [point.id, point])),
		stdout: result.stdout
	};
}

const lease = (steps, verdict = 'pass') => ({
	step: 'field_lease',
	verdict,
	codes: [],
	report: { check: 'lease', steps }
});

check('a point takes the worst verdict of its checks and its named report steps', () => {
	const { byId } = summarize(
		report([
			lease(
				[
					{ id: 'lease_failure_kinds', state: 'info', value: 'none' },
					{ id: 'memory_free_percent', state: 'info', value: '41' },
					{ id: 'deploy_write_verdict', state: 'fail', value: 'shrink' }
				],
				'fail'
			),
			{ step: 'driver_reload', verdict: 'pass', codes: ['reloaded'], report: { reload_ms: 4812 } },
			{ step: 'field_composer', verdict: 'pass', codes: [] }
		])
	);
	// The step failed, but on another report step: the named ones decide
	assert.equal(byId.lease_117_140.verdict, 'pass');
	assert.equal(byId.lease_deploy_write.verdict, 'fail');
	assert.match(byId.lease_deploy_write.evidence[0], /deploy_write_verdict=fail:shrink/);
	assert.equal(byId.timed_reload.verdict, 'fail', 'reload_ms over its 4000 ms bound');
	assert.match(byId.timed_reload.evidence[0], /reload_ms=4812>4000/);
	assert.equal(byId.composer_l52.verdict, 'pass');
	// A report step the result does not carry is a failure, never a pass
	assert.equal(byId.l24_key_events.verdict, 'fail');
	assert.match(byId.l24_key_events.evidence[0], /key_losses=missing/);
});

check('a step absent from the run is not_run with its reason', () => {
	const { byId } = summarize(report([]));
	assert.equal(byId.composer_l52.verdict, 'not_run');
	assert.match(byId.composer_l52.evidence[0], /field_composer:absent_from_run/);
	assert.match(byId.owned_install_launcher.evidence[0], /field_owned_install:needs_installed_run/);
	assert.match(byId.ctrl_capslock.evidence[0], /guided_capslock_chord:absent_from_run/);
	const installed = summarize(report([]), '--installed').byId;
	assert.match(installed.owned_install_launcher.evidence[0], /field_owned_install:absent_from_run/);
});

check('guided outcomes and collector steps reach their points', () => {
	const { byId } = summarize(
		report(
			[
				{
					step: 'guided_capslock_chord',
					verdict: 'needs_person',
					codes: ['gesture_not_observed_90s']
				},
				{
					step: 'field_capslock_chord',
					verdict: 'pass',
					codes: [],
					report: {
						steps: [{ id: 'capslock_chord_delivered', state: 'pass', value: 'delivered:1' }]
					}
				},
				{ step: 'guided_input_policies', verdict: 'pass', codes: ['attested_pass'] }
			],
			'droplet_scripts              exit=0\nversions                     exit=0\n'
		)
	);
	assert.equal(byId.ctrl_capslock.verdict, 'needs_person', 'no gesture is never a pass');
	assert.equal(byId.input_policies.verdict, 'pass');
	assert.equal(byId.encryptor_libressl.verdict, 'pass');
	assert.match(byId.encryptor_libressl.evidence[0], /droplet_scripts:exit_0/);
	const failed = summarize(report([], 'droplet_scripts              exit=3\n')).byId;
	assert.equal(failed.encryptor_libressl.verdict, 'fail');
});

check('a point no run can test says why, in the summary and the terminal', () => {
	const untestable = coverage.points.filter((point) => point.checks.length === 0);
	assert(untestable.length > 0);
	const { byId, stdout } = summarize(report([]));
	for (const point of untestable) {
		assert.equal(byId[point.id].verdict, 'not_testable');
		assert.equal(byId[point.id].not_testable, point.not_testable);
		assert(point.not_testable.length > 20, `${point.id} gives no reason`);
		assert.match(stdout, new RegExp(`not_testable +${point.id} +\\(not field-testable: `));
	}
	assert.equal(Object.keys(byId).length, coverage.points.length, 'one record per point');
});

check('a Linux report reads the field run and the collector steps of its own coverage', () => {
	// The daemon's setup check decides the input path, autostart and polkit
	const folder = report([
		{
			step: 'field_setup',
			verdict: 'fail',
			codes: ['fail_polkit_agent'],
			report: {
				check: 'setup',
				steps: [
					{ id: 'uinput_writable', state: 'pass' },
					{ id: 'evdev_readable', state: 'pass' },
					{ id: 'focus_listening', state: 'skip', value: 'no_compositor_source' },
					{ id: 'unit_enabled', state: 'pass' },
					{ id: 'polkit_agent', state: 'fail', value: 'not_running' }
				]
			}
		}
	]);
	fs.mkdirSync(path.join(folder, 'field_guided'));
	const guided = (index, step, verdict, codes, steps = []) =>
		fs.writeFileSync(
			path.join(folder, 'field_guided', `${String(index).padStart(2, '0')}_${step}.json`),
			JSON.stringify({ schema: 1, step, verdict, codes, report: { check: step, steps } })
		);
	guided(11, 'linux_physical_hands', 'pass', ['attested_pass']);
	guided(13, 'linux_layout_emulation_kde', 'needs_person', ['no_answer_420s']);
	const result = run('--os', 'linux', '--report', folder);
	assert.equal(result.status, 0, result.stderr);
	const summary = JSON.parse(fs.readFileSync(path.join(folder, 'todo_summary.json'), 'utf8'));
	const byId = Object.fromEntries(summary.points.map((point) => [point.id, point]));
	const linux = JSON.parse(
		fs.readFileSync(
			path.join(ROOT, 'apps/ergoptia/src/linux/diagnostics/data/field_todo_coverage.json'),
			'utf8'
		)
	);
	assert.deepEqual(
		Object.keys(byId),
		linux.points.map((point) => point.id)
	);
	assert.equal(byId.physical_acceptance.verdict, 'fail', 'no polkit agent fails the point by name');
	assert.match(byId.physical_acceptance.evidence.join(' '), /polkit_agent=fail:not_running/);
	assert.equal(byId.layout_emulation_w1_w4.verdict, 'needs_person');
	assert.equal(byId.owned_gtk_host.verdict, 'not_run');
	// The editor that bound a slot is removed: no run can test the point any more
	assert.equal(byId.physical_shortcut_delivery.verdict, 'not_testable');
	assert(
		fs
			.readFileSync(path.join(folder, 'todo_summary.md'), 'utf8')
			.includes('« To confirm on Linux »')
	);
});

check('a count bound reads a minimum as well as a maximum', () => {
	const { byId } = summarize(
		report([
			{
				step: 'field_log_signals',
				verdict: 'pass',
				codes: [],
				report: { steps: [{ id: 'log_boot_completions', state: 'info', value: '2' }] }
			}
		])
	);
	assert.equal(byId.production_profile.verdict, 'fail', 'two boots today are fewer than four');
	assert.match(byId.production_profile.evidence.join(' '), /log_boot_completions=info:2<4/);
});

check('the documentation carries the generated coverage table', () => {
	const result = run('--check-doc');
	assert.equal(result.status, 0, result.stderr);
	const linux = run('--os', 'linux', '--check-doc');
	assert.equal(linux.status, 0, linux.stderr);
	const windows = run('--os', 'windows', '--check-doc');
	assert.equal(windows.status, 0, windows.stderr);
	const doc = fs.readFileSync(
		path.join(ROOT, 'docs/tooling/macos-field-report-coverage.md'),
		'utf8'
	);
	for (const point of coverage.points)
		assert(doc.includes(`\`${point.id}\``), `${point.id} is not in the doc`);
});

const WINDOWS = 'apps/ergoptia/src/windows/diagnostics';
const windowsCoverage = JSON.parse(
	fs.readFileSync(path.join(ROOT, WINDOWS, 'data/field_todo_coverage.json'), 'utf8')
);
const windowsSteps = JSON.parse(
	fs.readFileSync(path.join(ROOT, WINDOWS, 'data/field_run_steps.json'), 'utf8')
).steps.map((step) => step.id);

/** The lines of a TODO-tests section, from its heading to the next one. */
function sectionLines(todo) {
	const lines = fs.readFileSync(path.join(ROOT, todo.file), 'utf8').split('\n');
	const start = lines.indexOf(todo.section);
	assert(start >= 0, `${todo.file} has no ${todo.section}`);
	const end = lines.findIndex((line, index) => index > start && line.startsWith('## '));
	return lines.slice(start + 1, end < 0 ? lines.length : end);
}

check('every open Windows TODO line carries a declared field point, once', () => {
	const declared = new Set();
	for (const point of windowsCoverage.points) {
		assert(!declared.has(point.id), `point declared twice: ${point.id}`);
		declared.add(point.id);
	}
	const tag = new RegExp(`<!-- ${windowsCoverage.todo.tag}: ([a-z0-9_]+) -->`);
	const tagged = new Set();
	let open = 0;
	for (const line of sectionLines(windowsCoverage.todo)) {
		const id = (line.match(tag) || [])[1];
		if (line.startsWith('- [ ]')) {
			open++;
			assert(id, `an open TODO line has no field-point tag: ${line.slice(0, 80)}`);
		}
		if (!id) continue;
		assert(declared.has(id), `the TODO tag ${id} has no coverage entry`);
		assert(!tagged.has(id), `two TODO lines carry the tag ${id}`);
		tagged.add(id);
	}
	assert(open > 0, 'the section was found and has open lines');
	for (const id of declared) assert(tagged.has(id), `the coverage entry ${id} tags no TODO line`);
});

check('every Windows point names declared steps or says why none decides it', () => {
	const read = new Set();
	for (const point of windowsCoverage.points) {
		assert(typeof point.title === 'string' && point.title !== '', `${point.id} has no title`);
		for (const item of point.checks) {
			assert(
				windowsSteps.includes(item.step),
				`${point.id} names the undeclared step ${item.step}`
			);
			read.add(item.step);
		}
		if (point.checks.length === 0)
			assert(
				typeof point.not_testable === 'string' && point.not_testable.length > 20,
				`${point.id} has no check and no reason it cannot be tested`
			);
	}
	for (const step of windowsSteps) assert(read.has(step), `${step} decides no Windows TODO point`);
});

check('a Windows report gives each point its verdict from the field run', () => {
	const folder = report([
		{ step: 'field_network', verdict: 'pass', codes: [] },
		{ step: 'field_hook_probe', verdict: 'fail', codes: ['rehook_no'] }
	]);
	const result = run('--os', 'windows', '--report', folder);
	assert.equal(result.status, 0, result.stderr);
	const summary = JSON.parse(fs.readFileSync(path.join(folder, 'todo_summary.json'), 'utf8'));
	const byId = Object.fromEntries(summary.points.map((point) => [point.id, point]));
	assert.deepEqual(
		Object.keys(byId),
		windowsCoverage.points.map((point) => point.id)
	);
	assert.equal(byId.corporate_network.verdict, 'pass');
	assert.equal(byId.input_probes_in_report.verdict, 'fail', 'a failed probe fails its point');
	assert.equal(byId.timing_budgets.verdict, 'not_run');
	assert.equal(byId.game_chat_mode.verdict, 'not_testable');
	assert(
		fs
			.readFileSync(path.join(folder, 'todo_summary.md'), 'utf8')
			.includes('« To confirm on the Windows PC »')
	);
});

console.log(`[OK] field TODO summary (${checks} checks).`);
