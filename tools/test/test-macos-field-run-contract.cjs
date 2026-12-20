// tools/test/test-macos-field-run-contract.cjs

/**
 * ==============================================================================
 * MODULE: macOS Field Run Contract Tests
 * DESCRIPTION:
 * Pins the contract between tools/dev/collect-macos-field-report.sh and the
 * developer app's field run (static/ergopti_plus/macos/diagnostics/engine/field_run/field_run.lua),
 * both of which read static/ergopti_plus/macos/diagnostics/data/field_run.json:
 * 1. the declaration: a step for every Debug field check, the person verdicts,
 *    progress-aware AI downloads, and a request deadline that covers every
 *    step at its bound and ends before the collector stops waiting, and a
 *    field_check.step label for every literal step the field checks report;
 * 2. the collector reads every name it uses from the declaration;
 * 3. the real collector, in a fixture clone with a recording driver, writes a
 *    request of the declared shape, waits for done, copies the results and
 *    records the step, and reports a refusal without losing the other steps;
 * 4. Ctrl-C during the field run still copies the partial results and the
 *    logs, then commits them, marked interrupted;
 * 5. acceptance survives a developer app that reloads or restarts between its
 *    readiness and the request, and a request never accepted is withdrawn, so
 *    no run starts after the collector gave up (2026-10-28 12:02 run: the
 *    collector quit at 60 s and the app then ran every step unobserved).
 * ==============================================================================
 */

'use strict';

const { fillCatalogue } = require('../lib/products.cjs');

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { spawn, spawnSync } = require('node:child_process');
const { bashExecutable } = require('../lib/git-bash.cjs');
const appDirs = require('./lib/app-dirs.cjs');

const ROOT = path.resolve(__dirname, '../..');
const SCRIPT = 'tools/dev/collect-macos-field-report.sh';
const SPEC_PATH = 'static/ergopti_plus/macos/diagnostics/data/field_run.json';
const CHECKS_PATH = 'static/ergopti_plus/macos/diagnostics/engine/field_check/checks.lua';
const IDENTIFIERS = 'static/ergopti_plus/_shared/core/text/data/identifiers.sh';
const SHELL_CHECKS = 'tools/dev/macos-field-shell-checks.sh';
const PRIVACY_PANES = 'static/ergopti_plus/macos/onboarding/privacy_panes.json';
const FIELD_GIT = 'tools/dev/field-report-git.sh';
// A pending Xcode license is accepted before any /usr/bin shim runs.
const XCODE_LICENSE = 'tools/dev/macos-accept-xcode-license.sh';
// The logs are scrubbed of typed text before they reach the pushed branch.
const LOG_SCRUB = 'tools/dev/field-log-scrub.py';
const REPORT_REDACT = 'tools/dev/field-report-redact.py';
const COLLISIONS = 'tools/dev/hotstring-collisions.py';
// The per-TODO-point summary and the coverage table it reads.
const TODO_SUMMARY = 'tools/dev/field-todo-summary.py';
const TODO_COVERAGE = 'static/ergopti_plus/macos/diagnostics/data/field_todo_coverage.json';
// The summary fills the product placeholders from the generated names, found
// through the generated path projection: both ship with the summary.
const TODO_SUMMARY_SOURCES = [
	repoPaths.rel('tools.lib', '_generated/repo_paths.py'),
	IDENTIFIERS.replace(/\.sh$/, '.py')
];
const LOCALE_EN = repoPaths.rel('i18n', 'data/locales/en.json');
const FIELD_CHECK_DIRS = [
	'static/ergopti_plus/macos/diagnostics/engine/field_check',
	'static/ergopti_plus/_shared/diagnostics/engine/field_check'
];
// The app's own crash reports are summarized without paths or user data.
const IPS_SUMMARY = 'tools/dev/field-ips-summary.py';
// The analyser and the declarations it reads its budgets from.
const ANALYSER = 'tools/dev/field-log-analyse.py';
// The step runner, the machine diagnostics and the facts builder.
const STEPS_LIB = 'tools/dev/field-report-steps.sh';
const DIAGNOSTICS = 'tools/dev/macos-field-diagnostics.sh';
const FACTS = 'tools/dev/field-report-facts.py';
const ANALYSER_SOURCES = JSON.parse(
	spawnSync('python3', [path.join(ROOT, ANALYSER), '--repo', ROOT, '--describe'], {
		encoding: 'utf8'
	}).stdout
).sources;
const BUNDLED_SAMPLE =
	'static/ergopti_plus/_shared/hotstrings/data/catalogue/french/autocorrection.toml';
// The folders and log names come from their shared declarations.
const FIELD_PATHS = 'tools/dev/field-report-paths.py';
const APP_DIRS = 'static/ergopti_plus/_shared/core/fs/data/paths/app_dirs.toml';
// The readiness budget covers the boot's Accessibility wait, read from its owner.
const ACCESSIBILITY_WAIT = 'static/ergopti_plus/macos/onboarding/engine/accessibility_wait.lua';

if (process.platform === 'win32') {
	console.log('[SKIP] The macOS field report collector is a macOS shell tool; not run on Windows.');
	process.exit(0);
}

const spec = JSON.parse(fs.readFileSync(path.join(ROOT, SPEC_PATH), 'utf8'));
const collector = fs.readFileSync(path.join(ROOT, SCRIPT), 'utf8');
let checks = 0;

/** Runs one named check. */
async function check(name, body) {
	await body();
	checks++;
	console.log(`PASS ${name}`);
}

/** Reads a dotted key of the declaration, as plutil -extract does. */
function specValue(keyPath, document = spec) {
	return keyPath
		.split('.')
		.reduce((value, key) => (value == null ? undefined : value[key]), document);
}

const scratch = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-field-run-')));

/** Writes one executable shim. */
function shim(bin, name, body) {
	fs.writeFileSync(path.join(bin, name), `#!/bin/sh\n${body}\n`, { mode: 0o755 });
}

/** Runs git in a folder and fails on error. */
function git(cwd, ...args) {
	const result = spawnSync('git', args, { cwd, encoding: 'utf8' });
	assert.equal(result.status, 0, `git ${args.join(' ')}: ${result.stderr}`);
	return result.stdout.trim();
}

const GIT_IDENTITY = {
	GIT_AUTHOR_NAME: 'Fixture',
	GIT_AUTHOR_EMAIL: 'fixture@example.invalid',
	GIT_COMMITTER_NAME: 'Fixture',
	GIT_COMMITTER_EMAIL: 'fixture@example.invalid',
	GIT_CONFIG_GLOBAL: '/dev/null',
	GIT_CONFIG_NOSYSTEM: '1'
};

/**
 * Builds a fixture clone whose origin holds dev, on a field branch unless
 * `onDev` leaves it on dev.
 */
function fixture(name, { onDev = false } = {}) {
	const base = path.join(scratch, name);
	const clone = path.join(base, 'clone');
	const origin = path.join(base, 'origin.git');
	const bin = path.join(base, 'bin');
	const home = path.join(base, 'home');
	for (const relative of [
		SCRIPT,
		SPEC_PATH,
		IDENTIFIERS,
		SHELL_CHECKS,
		PRIVACY_PANES,
		FIELD_GIT,
		XCODE_LICENSE,
		LOG_SCRUB,
		REPORT_REDACT,
		COLLISIONS,
		TODO_SUMMARY,
		TODO_COVERAGE,
		...TODO_SUMMARY_SOURCES,
		IPS_SUMMARY,
		BUNDLED_SAMPLE,
		FIELD_PATHS,
		APP_DIRS,
		// The folder name is the products manifest's (2026-12-16).
		'manifest/products.json',
		// The collector reads the bundled catalogue's path from the generated paths file.
		repoPaths.rel('tools.lib', '_generated/paths.env'),
		ACCESSIBILITY_WAIT,
		ANALYSER,
		STEPS_LIB,
		DIAGNOSTICS,
		FACTS,
		...ANALYSER_SOURCES
	]) {
		fs.mkdirSync(path.dirname(path.join(clone, relative)), { recursive: true });
		fs.copyFileSync(path.join(ROOT, relative), path.join(clone, relative));
	}
	// The logs are ignored in the real clone too: the collector adds them with -f
	fs.writeFileSync(path.join(clone, '.gitignore'), '/build/\n*.log\n');
	// A launcher source, a build recipe and a developer app built after both:
	// the running app is current, so the collector must reuse it.
	const launcherSource = path.join(clone, 'static/ergopti_plus/macos/launcher/Sources/main.swift');
	fs.mkdirSync(path.dirname(launcherSource), { recursive: true });
	fs.writeFileSync(launcherSource, '// launcher\n');
	fs.mkdirSync(path.join(clone, 'tools/build'), { recursive: true });
	fs.writeFileSync(path.join(clone, 'tools/build/build_macos_app.sh'), '# recipe\n');
	const appBinary = path.join(clone, 'build/macos/Ergoptia.app/Contents/MacOS/Ergoptia');
	fs.mkdirSync(path.dirname(appBinary), { recursive: true });
	fs.writeFileSync(appBinary, '', { mode: 0o755 });
	const past = new Date(Date.now() - 3600 * 1000);
	fs.utimesSync(launcherSource, past, past);
	fs.utimesSync(path.join(clone, 'tools/build/build_macos_app.sh'), past, past);
	// The runner records how it was asked; it starts nothing.
	const runnerLog = path.join(base, 'runner.log');
	const runner = path.join(clone, 'tools/dev/run-macos-dev-app.sh');
	fs.writeFileSync(runner, `printf '%s\\n' "run $*" >> "${runnerLog}"\n`);
	// The managed Ollama stager records its call; it builds nothing.
	const stagerLog = path.join(base, 'stager.log');
	fs.writeFileSync(
		path.join(clone, 'tools/dev/stage-macos-dev-ollama-catalogue.py'),
		`open(${JSON.stringify(stagerLog)}, "a").write("stage\\n")\n`
	);
	fs.mkdirSync(bin, { recursive: true });
	fs.mkdirSync(home, { recursive: true });
	// The fixture app answers within a second and the Mac-only fileless probe is
	// irrelevant here: a 1 s poll and an instant probe keep each collector run
	// short without changing any decision the cases assert.
	const env = {
		...process.env,
		...GIT_IDENTITY,
		HOME: home,
		FIELD_RUN_POLL_SECONDS_OVERRIDE: '1',
		FIELD_FILELESS_PROBE_SECONDS_OVERRIDE: '0',
		// A one-second heartbeat and sampler and a two-second idle window.
		FIELD_HEARTBEAT_SECONDS_OVERRIDE: '1',
		FIELD_IDLE_SECONDS_OVERRIDE: '2',
		FIELD_SAMPLER_SECONDS: '1'
	};
	const run = (...args) => {
		const result = spawnSync('git', args, { cwd: clone, encoding: 'utf8', env });
		assert.equal(result.status, 0, `git ${args.join(' ')}: ${result.stderr}`);
	};
	run('init', '-q', '-b', 'dev');
	run('add', '-A');
	run('commit', '-q', '-m', 'fixture');
	spawnSync('git', ['init', '-q', '--bare', origin], { encoding: 'utf8', env });
	run('remote', 'add', 'origin', `file://${origin}`);
	run('push', '-q', 'origin', 'dev');
	if (!onDev) run('switch', '-q', '-c', 'field/mac-fixture');
	shim(bin, 'uname', 'echo Darwin');
	// The versions step reads macOS facts; the hosted Linux runner has neither tool.
	shim(bin, 'sw_vers', 'printf "ProductName:\\tmacOS\\nProductVersion:\\t15.0\\n"');
	shim(bin, 'sysctl', 'printf "8\\n17179869184\\n"');
	// The app is running: the collector must not try to start it
	shim(bin, 'pgrep', 'exit 0');
	const plutil = path.join(bin, 'plutil.cjs');
	fs.writeFileSync(
		plutil,
		`const fs = require('fs');
const [keyPath, file] = [process.argv[2], process.argv[3]];
let value = JSON.parse(fs.readFileSync(file, 'utf8'));
for (const key of keyPath.split('.')) { if (value == null || !(key in Object(value))) process.exit(1); value = value[key]; }
process.stdout.write(typeof value === 'object' ? JSON.stringify(value) : String(value));\n`
	);
	shim(
		bin,
		'plutil',
		`[ "$1" = -extract ] && [ "$3" = raw ] && [ "$4" = -o ] && [ "$5" = - ] || exit 9\nexec "${process.execPath}" "${plutil}" "$2" "$6"`
	);
	return { clone, bin, home, env, launcherSource, runnerLog, stagerLog };
}

/**
 * Starts a recording driver: it publishes readiness with its own live pid,
 * then answers the first request the collector writes.
 */
function startDriver(paths, mode) {
	const folder = path.join(paths.clone, spec.folder);
	fs.mkdirSync(path.join(folder, spec.files.results), { recursive: true });
	const record = path.join(paths.clone, '..', 'request-seen.json');
	const program = `
const fs = require('fs');
const path = require('path');
const [folder, mode, record] = process.argv.slice(1);
const spec = JSON.parse(process.env.FIELD_RUN_SPEC);
fs.writeFileSync(path.join(folder, spec.files.ready), JSON.stringify({ schema: 1, driver: 'macos', pid: process.pid }));
const requestPath = path.join(folder, spec.files.request);
const timer = setInterval(() => {
	if (!fs.existsSync(requestPath)) return;
	const text = fs.readFileSync(requestPath, 'utf8');
	fs.rmSync(requestPath);
	fs.writeFileSync(record, text);
	const request = JSON.parse(text);
	if (mode === 'hang') {
		const dir = path.join(folder, spec.files.results, request.request_id);
		fs.mkdirSync(dir, { recursive: true });
		fs.writeFileSync(path.join(dir, spec.files.accepted), JSON.stringify({ schema: 1, request_id: request.request_id }));
		fs.writeFileSync(path.join(dir, '01_field_lease.json'), JSON.stringify({ schema: 1, step: 'field_lease', verdict: 'pass', codes: [] }));
	} else if (mode === 'guided') {
		// One guided step: its prompt stays published for two polls, then the run ends
		const dir = path.join(folder, spec.files.results, request.request_id);
		fs.mkdirSync(dir, { recursive: true });
		fs.writeFileSync(path.join(dir, spec.files.accepted), JSON.stringify({ schema: 1, request_id: request.request_id }));
		const prompt = path.join(folder, spec.guided.prompt);
		fs.writeFileSync(prompt, JSON.stringify({ schema: 1, request_id: request.request_id, step: 'guided_capslock_chord',
			mode: 'observe', gesture: 'Press Ctrl+Caps Lock once, in any app.', seconds: 90, answers: ['skip'] }));
		setTimeout(() => {
			fs.rmSync(prompt);
			fs.writeFileSync(path.join(dir, '01_guided_capslock_chord.json'), JSON.stringify({ schema: 1,
				step: 'guided_capslock_chord', verdict: 'needs_person', codes: ['gesture_not_observed_90s'] }));
			fs.writeFileSync(path.join(dir, spec.files.done), JSON.stringify({ schema: 1, request_id: request.request_id,
				interrupted: false, verdicts: { guided_capslock_chord: 'needs_person' } }));
		}, 3500);
	} else if (mode === 'refuse') {
		fs.writeFileSync(path.join(folder, spec.files.refused), JSON.stringify({ schema: 1, request_id: request.request_id, reason: 'busy' }));
	} else {
		const dir = path.join(folder, spec.files.results, request.request_id);
		fs.mkdirSync(dir, { recursive: true });
		fs.writeFileSync(path.join(dir, spec.files.accepted), JSON.stringify({ schema: 1, request_id: request.request_id }));
		fs.writeFileSync(path.join(dir, '01_field_lease.json'), JSON.stringify({ schema: 1, step: 'field_lease', verdict: 'pass', codes: [] }));
		fs.writeFileSync(path.join(dir, spec.files.done), JSON.stringify({ schema: 1, request_id: request.request_id, interrupted: false, verdicts: { field_lease: 'pass' } }));
	}
	clearInterval(timer);
	setTimeout(() => process.exit(0), 60000);
}, 100);
`;
	const child = spawn(process.execPath, ['-e', program, folder, mode, record], {
		env: { ...process.env, FIELD_RUN_SPEC: JSON.stringify(spec) },
		stdio: 'ignore'
	});
	const readyPath = path.join(folder, spec.files.ready);
	return { child, record, readyPath };
}

/**
 * Starts a stand-in app that never takes the request, or one that drops its
 * readiness, publishes a new one under another live pid, then takes the
 * request and completes it.
 * @param {object} paths Fixture paths.
 * @param {'never'|'restart'} mode
 */
function startScriptedDriver(paths, mode) {
	const folder = path.join(paths.clone, spec.folder);
	fs.mkdirSync(path.join(folder, spec.files.results), { recursive: true });
	const program = `
const fs = require('fs');
const path = require('path');
const { spawn } = require('child_process');
const [folder, mode] = process.argv.slice(1);
const spec = JSON.parse(process.env.FIELD_RUN_SPEC);
const readyPath = path.join(folder, spec.files.ready);
const requestPath = path.join(folder, spec.files.request);
fs.writeFileSync(readyPath, JSON.stringify({ schema: 1, driver: 'macos', pid: process.pid }));
setTimeout(() => process.exit(0), 60000);
if (mode === 'restart') {
	const waitRequest = setInterval(() => {
		if (!fs.existsSync(requestPath)) return;
		clearInterval(waitRequest);
		setTimeout(() => fs.rmSync(readyPath, { force: true }), 2000);
		setTimeout(() => {
			const successor = spawn(process.execPath, ['-e', 'setTimeout(() => {}, 60000)'], { stdio: 'ignore' });
			fs.writeFileSync(readyPath, JSON.stringify({ schema: 1, driver: 'macos', pid: successor.pid }));
			setTimeout(() => {
				const request = JSON.parse(fs.readFileSync(requestPath, 'utf8'));
				fs.rmSync(requestPath);
				const dir = path.join(folder, spec.files.results, request.request_id);
				fs.mkdirSync(dir, { recursive: true });
				fs.writeFileSync(path.join(dir, spec.files.accepted), JSON.stringify({ schema: 1, request_id: request.request_id }));
				fs.writeFileSync(path.join(dir, '01_field_lease.json'), JSON.stringify({ schema: 1, step: 'field_lease', verdict: 'pass', codes: [] }));
				fs.writeFileSync(path.join(dir, spec.files.done), JSON.stringify({ schema: 1, request_id: request.request_id, interrupted: false, verdicts: { field_lease: 'pass' } }));
				successor.kill();
			}, 2000);
		}, 4000);
	}, 100);
}
`;
	const child = spawn(process.execPath, ['-e', program, folder, mode], {
		env: { ...process.env, FIELD_RUN_SPEC: JSON.stringify(spec) },
		stdio: 'ignore'
	});
	return {
		child,
		readyPath: path.join(folder, spec.files.ready),
		requestPath: path.join(folder, spec.files.request)
	};
}

/** Waits until a file exists. */
async function waitFor(file, ms = 10000) {
	const until = Date.now() + ms;
	while (!fs.existsSync(file)) {
		if (Date.now() > until) throw new Error(`${file} never appeared`);
		await new Promise((resolve) => setTimeout(resolve, 50));
	}
}

/**
 * Runs the real collector inside a fixture, by default as the maintainer's
 * --push run (to the fixture's file:// origin).
 * @param {object} paths Fixture paths.
 * @param {(child: object) => void} [onStart] Receives the child, in its own process group.
 * @param {{push?: boolean}} [options] push=false runs the local default.
 */
function runCollector(paths, onStart, { push = true } = {}) {
	return new Promise((resolve) => {
		const args = [path.join(paths.clone, SCRIPT)];
		if (push) args.push('--push');
		const child = spawn(bashExecutable(), args, {
			cwd: paths.clone,
			env: { ...paths.env, PATH: `${paths.bin}${path.delimiter}${process.env.PATH}` },
			detached: Boolean(onStart)
		});
		if (onStart) onStart(child);
		let stdout = '';
		let stderr = '';
		child.stdout.on('data', (chunk) => (stdout += chunk));
		child.stderr.on('data', (chunk) => (stderr += chunk));
		const timer = setTimeout(() => child.kill('SIGKILL'), 90000);
		child.on('close', (status) => {
			clearTimeout(timer);
			resolve({ status, stdout, stderr });
		});
	});
}

/**
 * Gives a fixture a stand-in input-source probe: swiftc copies a script that
 * records each invocation's arguments and names its marker file.
 * @param {object} paths Fixture paths.
 * @param {boolean} withMarker Whether an earlier run left the after-logout marker.
 * @returns {string} The file the stand-in records its invocations in.
 */
function addProbe(paths, withMarker) {
	const source = path.join(paths.clone, 'tools/diagnostics/macos_tis_register_probe.swift');
	fs.mkdirSync(path.dirname(source), { recursive: true });
	fs.writeFileSync(source, '// probe\n');
	const log = path.join(paths.home, 'probe.log');
	const marker = path.join(paths.home, 'keep.plist');
	if (withMarker) fs.writeFileSync(marker, '<plist/>\n');
	const standIn = path.join(paths.home, 'probe-stand-in.sh');
	fs.writeFileSync(
		standIn,
		`#!/bin/sh\nprintf '%s\\n' "$*" >> "${log}"\n[ "$1" = marker-path ] && printf '%s\\n' "${marker}"\nexit 0\n`,
		{ mode: 0o755 }
	);
	shim(
		paths.bin,
		'swiftc',
		`while [ $# -gt 0 ]; do [ "$1" = -o ] && out="$2"; shift; done\ncp "${standIn}" "$out" && chmod +x "$out"`
	);
	return log;
}

/**
 * A report file wherever field-report-tidy.py sorted it (0_main, 1_logs, 2_digests, 3_system), else at the root.
 * @param {string} folder The report folder.
 * @param {...string} segments The file's path inside it, joined (« field_run », « done.json »).
 * @returns {string} The file's path.
 */
function reportFile(folder, ...segments) {
	const name = path.join(...segments);
	for (const sub of ['', '0_main', '1_logs', '2_digests', '3_system']) {
		const candidate = path.join(folder, sub, name);
		if (fs.existsSync(candidate)) return candidate;
	}
	return path.join(folder, name);
}

/** The single report folder a collector run committed. */
function reportFolder(paths) {
	const reports = path.join(paths.clone, 'docs/field-reports');
	const folders = fs.readdirSync(reports);
	assert.equal(folders.length, 1, `expected one report folder, found ${folders.join(', ')}`);
	return path.join(reports, folders[0]);
}

(async () => {
	try {
		await check('declares a step for every Debug field check and the person verdicts', () => {
			const source = fs.readFileSync(path.join(ROOT, CHECKS_PATH), 'utf8');
			const table = source.match(/M\.checks = \{([^}]*)\}/);
			assert(table, 'field_check_checks.lua has no M.checks table');
			const names = [...table[1].matchAll(/(\w+)\s*=/g)].map((match) => match[1]);
			assert(names.length >= 7, `too few checks parsed: ${names.join(', ')}`);
			const declared = new Set(
				spec.steps.filter((step) => step.kind === 'field_check').map((step) => step.check)
			);
			// A Debug menu check that waits for a person runs as its automatic sibling
			const substitutes = Object.fromEntries(
				[
					...(source.match(/M\.FIELD_RUN_SUBSTITUTES = \{([^}]*)\}/)?.[1] ?? '').matchAll(
						/(\w+)\s*=\s*"(\w+)"/g
					)
				].map((match) => [match[1], match[2]])
			);
			assert.equal(substitutes.key_accounting, 'typing_selftest');
			for (const name of names)
				assert(
					declared.has(name) || declared.has(substitutes[name]),
					`no field run step runs the check ${name}`
				);
			assert(
				spec.steps.every((step) => !step.person),
				'the field run is automatic: no step may wait for a person'
			);
			for (const verdict of ['pass', 'fail', 'skip', 'timeout', 'needs_person', 'needs_typing'])
				assert(spec.verdicts.includes(verdict), `verdict ${verdict} is not declared`);
			for (const step of spec.steps.filter((item) => item.person))
				assert(spec.verdicts.includes(step.person), `${step.id} names an undeclared verdict`);
			// The maintainer reads what each step proves in the declaration, and its
			// codes and reading notes in the macOS memory's field run entry.
			const memory = fs.readFileSync(path.join(ROOT, 'docs/memory/macos-hammerspoon.md'), 'utf8');
			const stepDetails = memory.slice(
				memory.indexOf('### project-macos-field-run-step-details'),
				memory.indexOf('\n## ', memory.indexOf('### project-macos-field-run-step-details'))
			);
			assert(stepDetails.length > 0, 'the macOS memory has no field run step details entry');
			for (const step of spec.steps) {
				assert(
					typeof step.proves === 'string' && /^[A-Z].{20,240}\.$/.test(step.proves),
					`${step.id} has no one-sentence proves line`
				);
				if (step.kind === 'field_check' && !names.includes(step.check))
					assert.fail(`${step.id} runs the undeclared check ${step.check}`);
			}
			// The Debug menu's own checks are described in their window; the
			// field run's own probes are listed in the memory entry.
			const debugMenuSteps = new Set([
				'field_lease',
				'field_owned_runtime',
				'field_network',
				'field_toolchain',
				'field_login_items',
				'field_composer'
			]);
			for (const step of spec.steps.filter((item) => item.kind === 'field_check'))
				if (!debugMenuSteps.has(step.id) && !step.person)
					assert(
						stepDetails.includes(`\`${step.id}\``),
						`the macOS field run memory entry does not describe ${step.id}`
					);
			for (const id of [
				'diagnostics',
				'ollama_runtime',
				'ollama_model',
				'mlx_runtime',
				'mlx_model'
			])
				assert(
					spec.steps.some((step) => step.id === id),
					`the AI and diagnostics step ${id} is not declared`
				);
		});

		await check(
			'the request deadline covers every step and ends before the collector stops waiting',
			() => {
				const grace = Number(collector.match(/^FIELD_RUN_GRACE_SECONDS=(\d+)$/m)?.[1]);
				assert(grace >= 60 && grace <= 300, `the collector grace is ${grace} s`);
				assert.match(
					collector,
					/\$\(\(now - sent_at\)\) -ge \$\(\(deadline_seconds \+ FIELD_RUN_GRACE_SECONDS\)\)/,
					'the collector must wait for the request deadline it sent plus its grace'
				);
				assert.doesNotMatch(
					collector,
					/FIELD_RUN_DEADLINE_SECONDS/,
					'no second, fixed run deadline'
				);
				// The fixture shortens these through overrides; a real run keeps the
				// budgets the field runs of 2026-10-28 settled on.
				// A new install waits for Accessibility before it is ready: the
				// readiness budget is that wait plus two minutes of boot, read from
				// onboarding/engine/accessibility_wait.lua (field report 2026-11-05).
				assert.match(
					collector,
					/^FIELD_RUN_READY_SECONDS="\$\{FIELD_RUN_READY_SECONDS_OVERRIDE:-\$\(\(FIELD_RUN_ACCESSIBILITY_WAIT_SECONDS \+ 120\)\)\}"$/m,
					'FIELD_RUN_READY_SECONDS covers the Accessibility wait and the boot'
				);
				assert.match(collector, /s\/\^M\\\.DEADLINE_SECONDS = /);
				for (const [name, value] of [
					['FIELD_RUN_ACCEPT_SECONDS', 300],
					['FIELD_RUN_POLL_SECONDS', 5]
				])
					assert.match(
						collector,
						new RegExp(`^${name}="\\$\\{${name}_OVERRIDE:-${value}\\}"$`, 'm'),
						`${name} defaults to ${value} s`
					);
				assert.match(collector, /sleep \$\{FIELD_FILELESS_PROBE_SECONDS_OVERRIDE:-12\}/);
				const { min, default: fallback, max } = spec.deadline_seconds;
				assert(min <= fallback && fallback <= max, 'deadline_seconds needs min <= default <= max');
				const bounds = spec.steps.reduce(
					(sum, step) => sum + (step.progress_max_seconds ?? step.deadline_seconds),
					0
				);
				assert(
					fallback >= bounds,
					`the default request (${fallback} s) is below the step bounds (${bounds} s)`
				);
				for (const id of ['ollama_runtime', 'ollama_model', 'mlx_runtime', 'mlx_model']) {
					const step = spec.steps.find((item) => item.id === id);
					assert(
						step.progress_max_seconds >= step.deadline_seconds,
						`${id} must be judged by its progress, with a bound`
					);
				}
			}
		);

		await check('names every literal step of the field checks in the report', () => {
			// The field report names a step by its field_check.step.<id> label; a
			// missing one prints the closed code (TODO, 196 of them on 2026-11-24).
			const english = fillCatalogue(
				JSON.parse(fs.readFileSync(path.join(ROOT, LOCALE_EN), 'utf8'))
			);
			const missing = new Set();
			let seen = 0;
			for (const dir of FIELD_CHECK_DIRS)
				for (const name of fs
					.readdirSync(path.join(ROOT, dir))
					.filter((file) => file.endsWith('.lua'))) {
					const source = fs.readFileSync(path.join(ROOT, dir, name), 'utf8');
					// A step id built with .. names its subject in its suffix and keeps its code
					for (const match of source.matchAll(/report\.step\(\s*"([a-z0-9_]+)"(?!\s*\.\.)/g)) {
						seen++;
						if (typeof english[`field_check.step.${match[1]}`] !== 'string')
							missing.add(`${name}: ${match[1]}`);
					}
				}
			assert(seen > 200, `too few steps parsed: ${seen}`);
			assert.deepEqual([...missing], [], 'field check steps without a field_check.step label');
		});
		await check('the collector reads every name it uses from the declaration', () => {
			const used = [...collector.matchAll(/spec_value ([\w.]+)/g)].map((match) => match[1]);
			for (const key of [
				'folder',
				'files.ready',
				'files.request',
				'files.refused',
				'files.accepted',
				'files.done',
				'files.results',
				'deadline_seconds.default'
			]) {
				assert(used.includes(key), `the collector does not read ${key} from the declaration`);
			}
			for (const key of used) assert(specValue(key) !== undefined, `${key} is not declared`);
			assert.doesNotMatch(
				collector,
				/build\/field-run/,
				'the folder must come from the declaration'
			);
		});

		// Field report 2026-11-05: a recommended slot macOS still took could not
		// be read against the Mac's own gesture settings.
		await check('the collector reads the Trackpad and Dock gesture keys, read only', () => {
			const start = collector.indexOf('step trackpad_gestures ');
			assert(start >= 0, 'the collector has no trackpad_gestures step');
			const end = collector.indexOf("'\n", collector.indexOf("sh -c '", start) + 7);
			const body = collector.slice(start, end);
			for (const domain of [
				'com.apple.AppleMultitouchTrackpad',
				'com.apple.driver.AppleBluetoothMultitouch.trackpad',
				'showMissionControlGestureEnabled',
				'showAppExposeGestureEnabled'
			]) {
				assert(body.includes(domain), `the trackpad_gestures step does not read ${domain}`);
			}
			assert.doesNotMatch(
				body,
				/defaults (-currentHost )?(write|delete|import)/,
				'the step must stay read only'
			);
			assert.doesNotMatch(
				body,
				/defaults read com\.apple\.dock 2>/,
				"the whole Dock domain lists the user's applications"
			);
		});

		await check('a managed Mac installs the dev prerelease with one administrator password', () => {
			const installer = fs.readFileSync(
				path.join(ROOT, 'tools/dev/install-macos-dev-prerelease.sh'),
				'utf8'
			);
			assert.doesNotMatch(
				installer,
				/\[ -w \/Applications \] \|\| fail/,
				'an unwritable /Applications must not refuse'
			);
			// A company proxy shares one address, whose anonymous REST API quota runs out
			assert.doesNotMatch(installer, /HOST_GITHUB_API/, 'the installer must not need the REST API');
			assert.match(installer, /git ls-remote --tags --refs "\$REMOTE\.git" 'v\*-dev\.\*'/);
			// The dev counter restarts with each core, so the newest tag is the highest
			// core and then the highest counter, never the text order.
			assert.match(
				installer,
				/sort -n -k1,1 -k2,2 -k3,3 -k4,4 \| tail -n 1 \| cut -d' ' -f5/,
				'the newest dev tag is picked by core then counter (the counter restarts with each core)'
			);
			assert.match(installer, /"\$REMOTE\/releases\/download\/\$tag\/\$ARCHIVE"/);
			// A 504 during a GitHub outage was reported as a release without the file.
			assert.match(
				installer,
				/curl -sSL --proto =https --retry 6 --retry-delay 5 --retry-all-errors \\\n\t\t-w '%\{http_code\}' "\$publication_url"/,
				'the publication fetch retries transient failures'
			);
			assert.match(installer, /404\) fail "\$tag publishes no macos-publication\.json\." ;;/);
			assert.match(installer, /could not be downloaded \(HTTP \$status\): GitHub failed/);
			assert.match(
				installer,
				/000 \| ""\) fail "macos-publication\.json of \$tag could not be downloaded: GitHub did not answer/
			);
			// A second copy (a local build) would take the Accessibility grant and the boot would reset it
			const open = installer.indexOf('open --env');
			const unregister = installer.indexOf('"$LSREGISTER" -u "$other"');
			assert(
				unregister > 0 && unregister < open,
				'other copies must be unregistered before the app opens'
			);
			assert(
				installer.indexOf('"$LSREGISTER" -f "$APP"') < open,
				'the installed copy is registered before it opens'
			);
			assert.doesNotMatch(
				installer,
				/rm -rf "\$other/,
				'another copy is unregistered, never deleted'
			);
			assert.match(
				installer,
				/--retry 6 --retry-delay 5 --retry-all-errors -C - \\\n\t\t"\$archive_url"/,
				'a cut transfer resumes instead of ending the run'
			);
			const ask = installer.indexOf('sudo -v || fail');
			assert(ask > 0, 'the installer must ask for the administrator password');
			assert(
				ask < installer.indexOf('Quitting the running'),
				'the password is asked before anything is quit'
			);
			for (const verb of ['rm -rf', 'ditto', 'mv']) {
				assert.match(
					installer,
					new RegExp(`^\\t\\$as_admin ${verb} `, 'm'),
					`${verb} must run as the admin when needed`
				);
			}
		});

		await check('a reload during the run requests it again instead of ending the report', () => {
			// The maintainer reloaded from the menu while nothing seemed to happen (field report 2026-11-05)
			assert.match(collector, /^FIELD_RUN_RELOAD_RETRIES=2$/m);
			assert.match(collector, /plutil -extract cause\.kind raw/);
			assert.match(collector, /request_id="mac-\$\{stamp\}-r\$\{attempt\}"/);
			assert.match(collector, /do not reload or quit Ergopti/);
			assert.match(collector, /printf '%-28s LogsDirPath\\n' "log_folder"/);
			// The driver appends its folder to a LogsDirPath that does not end with it
			// or with a former name of it (2026-12-16)
			const paths = fs.readFileSync(path.join(ROOT, 'tools/dev/field-report-paths.py'), 'utf8');
			assert.match(
				paths,
				/os\.path\.basename\(log_dir\) not in \{app, \*former\}:\n\s+log_dir = os\.path\.join\(log_dir, app\)/
			);
		});

		// The 2026-11-15 report could not say whether a release and a developer
		// app ran at once, nor which process spent the idle CPU no timer explained.
		await check(
			'the collector samples the instances and adds the machine facts, each bounded',
			() => {
				assert.match(collector, /^\. "\$REPO_ROOT\/tools\/dev\/field-report-steps\.sh"$/m);
				assert.match(collector, /^\. "\$REPO_ROOT\/tools\/dev\/macos-field-diagnostics\.sh"$/m);
				for (const [name, fn] of [
					['instances_start', 'field_mac_instances start'],
					['remappers', 'field_mac_remappers'],
					['permissions', 'field_mac_permissions'],
					['input_devices', 'field_mac_input_devices'],
					['environment', 'field_mac_environment'],
					['services', 'field_mac_services'],
					['app_folders', 'field_mac_app_folders'],
					['instances_before_run', 'field_mac_instances before_run'],
					['instances_end', 'field_mac_instances end'],
					['unified_log', 'field_mac_unified_log']
				])
					assert.match(
						collector,
						new RegExp(`^bstep ${name} \\d+ ${fn}\\b`, 'm'),
						`${name} is bounded`
					);
				assert.match(
					collector,
					/^bstep idle_cpu \$\(\(FIELD_IDLE_SECONDS \+ 40\)\) field_mac_idle_cpu/m
				);
				// The sampler runs exactly around the field run, and every helper dies with the collector.
				const sampler = collector.indexOf('field_sampler_start field_mac_instances');
				assert(sampler > 0 && sampler < collector.indexOf('run_field_run 2>&1 | tee'));
				assert(
					collector.indexOf('field_sampler_stop') > collector.indexOf('run_field_run 2>&1 | tee')
				);
				assert.match(
					collector,
					/on_interrupt\(\) \{\n\ttrap '' INT TERM HUP\n\tinterrupted=true\n\tfield_steps_stop_background/
				);
				assert.match(
					collector,
					/^\tfield_report_facts mac\n\t# Last: it also reads/m,
					'the facts precede the analysis'
				);
				// The heartbeat of every wait: readiness, the run, the steps.
				assert.match(collector, /waiting for the app's readiness/);
				assert.match(
					collector,
					/field run still running: \$\{seen_count\} of \$\{requested_total\} step results/
				);
				const diagnostics = fs.readFileSync(path.join(ROOT, DIAGNOSTICS), 'utf8');
				// The shell function log() would shadow macOS log(1).
				assert.match(diagnostics, /\/usr\/bin\/log show --style compact --start/);
				assert.doesNotMatch(diagnostics, /^\tlog show/m);
				// Read only: the TCC databases are opened read-only and never written.
				assert.match(diagnostics, /sqlite3 -readonly/);
				assert.doesNotMatch(diagnostics, /tccutil|defaults write|INSERT|UPDATE access/);
				const steps = fs.readFileSync(path.join(ROOT, STEPS_LIB), 'utf8');
				assert.match(
					steps,
					/^FIELD_HEARTBEAT_SECONDS="\$\{FIELD_HEARTBEAT_SECONDS_OVERRIDE:-15\}"$/m
				);
				assert.match(steps, /kill -TERM "\$\{FIELD_STEP_BOUNDED\}"/, 'a bound stops its step');
				assert.match(
					steps,
					/while sleep "\$\{FIELD_HEARTBEAT_SECONDS\}" <\/dev\/null >\/dev\/null 2>&1; do/
				);
			}
		);

		// The tester must never run the reset by hand: an --installed run
		// removes an unfinished install's leftovers before it installs.
		await check(
			'an --installed run resets an unfinished owned runtime install before installing',
			() => {
				const reset = collector.indexOf(
					'bash "${REPO_ROOT}/tools/dev/reset-macos-owned-runtime.sh"'
				);
				const install = collector.indexOf(
					'bash "${REPO_ROOT}/tools/dev/install-macos-dev-prerelease.sh"'
				);
				assert(reset > 0 && reset < install, 'the reset runs before the install');
				assert(
					reset > collector.indexOf('if [ "${installed}" = true ]; then'),
					'only for --installed'
				);
				const todo = fs.readFileSync(path.join(ROOT, 'TODO-tests-macos.md'), 'utf8');
				assert.doesNotMatch(todo, /Run\s+`tools\/dev\/reset-macos-owned-runtime\.sh` first/);
			}
		);

		await check('the collector runs the shell checklist steps from their own file', () => {
			assert.match(collector, /^\. "\$REPO_ROOT\/tools\/dev\/macos-field-shell-checks\.sh"$/m);
			assert.match(
				collector,
				/^step privacy_pane_urls field_privacy_pane_urls "\$\{REPO_ROOT\}"$/m
			);
			assert.match(collector, /^step system_bash field_system_bash$/m);
			const checks = fs.readFileSync(path.join(ROOT, SHELL_CHECKS), 'utf8');
			assert.match(
				checks,
				/PRIVACY_PANES_SPEC="static\/ergopti_plus\/macos\/onboarding\/privacy_panes\.json"/
			);
			// System Settings is quit only when the run opened it
			assert.match(
				checks,
				/was_running\}" = false \]; then\n\t\t\/usr\/bin\/osascript -e 'tell application "System Settings" to quit'/
			);
		});

		await check("the collector summarizes the run's own crash reports without paths", () => {
			assert.match(
				collector,
				/^step crash_summaries python3 "\$\{REPO_ROOT\}\/tools\/dev\/field-ips-summary\.py" --since "\$\{run_started_epoch\}" \\\n\t"\$\{HOME\}\/Library\/Logs\/DiagnosticReports"$/m
			);
			assert.match(collector, /^run_started_epoch="\$\(date \+%s\)"$/m);
			const dir = fs.mkdtempSync(path.join(scratch, 'ips-'));
			// The home a real crash report records: the summary must print none of it.
			// One constant, not a literal checkout path (test-dev-tool-paths.cjs).
			const reportHome = '/Users/someone';
			const reportExecutable = `${reportHome}/ergopti/build/macos/Ergoptia.app/Contents/MacOS/Ergoptia`;
			const header = JSON.stringify({
				app_name: 'ErgoptiPlus',
				bug_type: '309',
				name: 'ErgoptiPlus'
			});
			const body = JSON.stringify({
				procName: 'ErgoptiPlus',
				procRole: 'Background',
				parentProc: 'launchd',
				codeSigningID: 'fr.ergopti.ergoptia',
				codeSigningTeamID: '',
				codeSigningFlags: 570556929,
				procPath: reportExecutable,
				exception: {
					type: 'EXC_CRASH',
					signal: 'SIGKILL',
					subtype: 'Invalid Page',
					codes: '0x0, 0x0'
				},
				termination: { namespace: 'CODESIGNING', code: 2, indicator: 'Invalid Page' },
				faultingThread: 0,
				usedImages: [
					{
						name: 'ErgoptiPlus',
						path: reportExecutable
					},
					{ name: 'libsystem_kernel.dylib', path: '/usr/lib/system/libsystem_kernel.dylib' }
				],
				threads: [
					{
						frames: [
							{ imageIndex: 1, imageOffset: 4096, symbol: '__pthread_kill' },
							{
								imageIndex: 0,
								imageOffset: 8192,
								symbol: 'ManagedHTTPWorker.run(arguments:)',
								symbolLocation: 64
							},
							{ imageIndex: 0, imageOffset: 12288 }
						]
					}
				],
				environment: { HOME: reportHome }
			});
			fs.writeFileSync(path.join(dir, 'Ergoptia-2026-10-30-210130.ips'), `${header}\n${body}`);
			fs.writeFileSync(path.join(dir, 'Safari-2026-10-30.ips'), `${header}\n${body}`);
			const old = path.join(dir, 'ollama-2026-10-01.ips');
			fs.writeFileSync(old, `${header}\n${body}`);
			const since = Math.floor(Date.now() / 1000) - 60;
			fs.utimesSync(old, new Date((since - 3600) * 1000), new Date((since - 3600) * 1000));
			const result = spawnSync(
				'python3',
				[path.join(ROOT, IPS_SUMMARY), '--since', String(since), dir],
				{
					encoding: 'utf8'
				}
			);
			assert.equal(result.status, 0, result.stderr);
			assert.match(result.stdout, /^owned reports since the run started: 1$/m);
			assert.match(result.stdout, /^ {2}exception\.signal: SIGKILL$/m);
			assert.match(result.stdout, /^ {2}termination\.namespace: CODESIGNING$/m);
			assert.match(result.stdout, /^ {2}procRole: Background$/m);
			assert.match(result.stdout, /^ {2}parentProc: launchd$/m);
			assert.match(result.stdout, /^ {2}codeSigningID: fr\.ergopti\.ergoptia$/m);
			assert.match(
				result.stdout,
				/^ {2}codeSigningTeamID: none$/m,
				'an ad hoc signature has no team'
			);
			assert.match(result.stdout, /^ {2}#1 ErgoptiPlus ManagedHTTPWorker\.run\(arguments:\)\+64$/m);
			assert.match(result.stdout, /^ {2}#2 ErgoptiPlus 0x3000$/m);
			assert.doesNotMatch(
				result.stdout,
				/someone|Users|__pthread_kill|Safari|ollama/,
				'no path, other image or other report'
			);
		});

		await check(
			'the collector recompiles a stale compiled AppleScript and only a stale one',
			() => {
				assert.match(
					collector,
					/^step scpt_recompile python3 "\$\{REPO_ROOT\}\/tools\/dev\/recompile-applescripts\.py" "\$\{REPO_ROOT\}"$/m
				);
				assert.match(collector, /git add -u -- '\*\.scpt'/);
				const repo = fs.mkdtempSync(path.join(scratch, 'scpt-'));
				const bin = fs.mkdtempSync(path.join(scratch, 'scpt-bin-'));
				// osacompile writes a marker then the source, and fails under FAIL;
				// osadecompile prints it back with its own indentation, CR line ends
				// and its own spelling of "thru", as the real tool respells the
				// source (Encryptor's roundtrip_mismatch, field report 2026-11-08).
				shim(
					bin,
					'osacompile',
					'[ -z "$FAIL" ] || exit 3\n[ "$1" = -o ] || exit 64\n{ echo COMPILED; cat "$3"; } > "$2"'
				);
				shim(
					bin,
					'osadecompile',
					'head -1 "$1" | grep -qx COMPILED || exit 1\ntail -n +2 "$1" | sed -e "s/^ */\t/" -e "s/thru/through/" | tr "\\n" "\\r"'
				);
				const folder = path.join(repo, 'Stale App.app');
				fs.mkdirSync(folder);
				fs.writeFileSync(
					path.join(folder, 'main.applescript'),
					'on run\n  -- keystats\n  return text 1 thru 2 of "kept"\nend run\n'
				);
				fs.writeFileSync(
					path.join(folder, 'main.scpt'),
					'COMPILED\non run\n  -- metrics\n  return text 1 thru 2 of "kept"\nend run\n'
				);
				fs.writeFileSync(path.join(repo, 'fresh.applescript'), 'say text 1 thru 2 of "hi"\n');
				fs.writeFileSync(
					path.join(repo, 'fresh.scpt'),
					'COMPILED\n    say text 1 thru 2 of "hi"\n\n'
				);
				fs.writeFileSync(path.join(repo, 'lonely.applescript'), 'beep\n');
				git(repo, 'init', '-q');
				git(repo, 'add', '.');
				const env = { ...process.env, PATH: `${bin}:${process.env.PATH}` };
				const tool = path.join(ROOT, 'tools/dev/recompile-applescripts.py');
				const refused = spawnSync('python3', [tool, repo], {
					encoding: 'utf8',
					env: { ...env, FAIL: '1' }
				});
				assert.equal(refused.status, 1, refused.stdout + refused.stderr);
				assert.match(refused.stdout, /^scpt_failed:Stale App\.app\/main\.scpt:osacompile_exit_3$/m);
				assert.match(refused.stdout, /^scpt_recompiled:0$/m);
				assert.match(
					fs.readFileSync(reportFile(folder, 'main.scpt'), 'utf8'),
					/metrics/,
					'a source that does not compile never replaces the script'
				);
				const result = spawnSync('python3', [tool, repo], { encoding: 'utf8', env });
				assert.equal(result.status, 0, result.stdout + result.stderr);
				assert.match(result.stdout, /^recompiled Stale App\.app\/main\.scpt$/m);
				assert.match(
					result.stdout,
					/^up_to_date fresh\.scpt$/m,
					'the decompiler respelling the source is not a change'
				);
				assert.match(result.stdout, /^scpt_recompiled:1$/m);
				assert.doesNotMatch(
					result.stdout,
					/lonely/,
					'a source without a compiled script is not compiled'
				);
				assert.match(fs.readFileSync(reportFile(folder, 'main.scpt'), 'utf8'), /keystats/);
				assert.deepEqual(
					fs.readdirSync(folder).sort(),
					['main.applescript', 'main.scpt'],
					'no temporary file left'
				);
				const again = spawnSync('python3', [tool, repo], { encoding: 'utf8', env });
				assert.match(again.stdout, /^scpt_recompiled:0$/m);
			}
		);

		await check(
			'the input-source probe answers every question it declares, without the v4 defects',
			() => {
				const probe = fs.readFileSync(
					path.join(ROOT, 'tools/diagnostics/macos_tis_register_probe.swift'),
					'utf8'
				);
				for (const question of [
					'P0',
					'P1',
					'P2',
					'P3',
					'P4',
					'P5',
					'P6',
					'P7',
					'P8',
					'P9',
					'P10'
				]) {
					assert.match(probe, new RegExp(`^ \\* {3}${question} `, 'm'), `${question} is declared`);
					assert.match(
						probe,
						new RegExp(`verdict\\("${question}"|\\("${question}", `),
						`${question} is answered`
					);
				}
				// v4 inserted "$1<name>$2" literally, so the cloned layout was invalid XML
				assert.match(
					probe,
					/expression\.replacementString\(for: match, in: text, offset: 0, template: template\)/
				);
				// v4 kickstarted a label of the user domain: launchctl answered 113 and nothing restarted
				assert.doesNotMatch(probe, /kickstart", "-k", "user\//);
				assert.match(probe, /"kickstart", "-k", "\\\(guiDomain\)\/\\\(label\)"/);
				for (const mode of ['after-logout', 'marker-path', 'query', 'select']) {
					assert.match(probe, new RegExp(`mode == "${mode}"`), `the ${mode} mode exists`);
				}
			}
		);

		await check(
			'a ready app built from the current launcher is reused, a newer launcher rebuilds it',
			async () => {
				const current = fixture('current');
				const driver = startDriver(current, 'done');
				try {
					await waitFor(driver.readyPath);
					const result = await runCollector(current);
					assert.equal(result.status, 0, `${result.stdout}\n${result.stderr}`);
					assert.match(result.stdout, /Reusing the running developer app/);
					assert(!fs.existsSync(current.runnerLog), 'a current, ready app is not restarted');
					// Field run 2026-10-28 14:16: the reused app had no managed
					// Ollama catalogue, since only the runner staged it.
					assert.equal(
						fs.readFileSync(current.stagerLog, 'utf8'),
						'stage\n',
						'the reused app gets the managed Ollama of the current sources'
					);
				} finally {
					driver.child.kill();
				}
				const stale = fixture('stale');
				const staleDriver = startDriver(stale, 'done');
				try {
					await waitFor(staleDriver.readyPath);
					// A git pull rewrote the launcher after the build: the ready app is stale.
					const future = new Date(Date.now() + 3600 * 1000);
					fs.utimesSync(stale.launcherSource, future, future);
					// The stand-in runner opens no app: the readiness wait that follows
					// the rebuild gives up, so its budget is short here.
					stale.env.FIELD_RUN_READY_SECONDS_OVERRIDE = '3';
					const result = await runCollector(stale);
					assert.match(result.stdout, /Building and opening the developer app/);
					assert.equal(
						fs.readFileSync(stale.runnerLog, 'utf8'),
						'run \n',
						'the runner rebuilds (no --open-only) even though the stale app answers'
					);
					assert(!fs.existsSync(stale.stagerLog), 'the runner, not the collector, stages it');
					// Field run 2026-10-30 14:54: the stopped app's readiness took the
					// request and the collector waited 80 minutes for nothing.
					assert(
						!fs.existsSync(staleDriver.record),
						"the stale app's readiness never receives the request"
					);
				} finally {
					staleDriver.child.kill();
				}
			}
		);

		await check(
			'the collector requests every step, waits for done and copies the results',
			async () => {
				const paths = fixture('done');
				const driver = startDriver(paths, 'done');
				try {
					await waitFor(driver.readyPath);
					const result = await runCollector(paths);
					assert.equal(result.status, 0, `${result.stdout}\n${result.stderr}`);
					const request = JSON.parse(fs.readFileSync(driver.record, 'utf8'));
					assert.deepEqual(Object.keys(request).sort(), [
						'deadline_seconds',
						'request_id',
						'schema',
						'steps'
					]);
					assert.equal(request.schema, spec.schema);
					// The developer app is signed ad hoc, so the owned runtime would refuse to
					// install: the steps that need the signed app wait for --installed.
					const signedOnly = spec.steps.filter((step) => step.signed_app).map((step) => step.id);
					assert.deepEqual(signedOnly, [
						'field_owned_install',
						'owned_install_reload',
						'field_owned_start',
						// Guided checks of the installed copy (TODO two copies, installed app)
						'guided_two_copies_accessibility',
						'guided_installed_app'
					]);
					assert.deepEqual(
						request.steps,
						spec.steps.filter((step) => !step.signed_app).map((step) => step.id)
					);
					assert.match(result.stdout, /the Karabiner runtime install steps are left out/);
					assert.equal(request.deadline_seconds, spec.deadline_seconds.default);
					assert.match(request.request_id, new RegExp(spec.request_id_pattern));
					const folder = reportFolder(paths);
					const done = JSON.parse(
						fs.readFileSync(reportFile(folder, 'field_run', spec.files.done), 'utf8')
					);
					assert.equal(done.request_id, request.request_id);
					assert(fs.existsSync(reportFile(folder, 'field_run/01_field_lease.json')));
					assert.match(
						fs.readFileSync(reportFile(folder, 'steps.txt'), 'utf8'),
						/^field_run\s+exit=0$/m
					);
					// The maintainer scans the output for the marks, not the words.
					assert.match(result.stdout, /✅ field run 01_field_lease: pass/);
					assert.match(result.stdout, /Field run summary: ✅ \d+ pass, ❌ \d+ fail, \d+ other\./);
					// The machine facts, the timing and the live progress (2026-11-17).
					const stepsText = fs.readFileSync(reportFile(folder, 'steps.txt'), 'utf8');
					for (const name of [
						'instances_start',
						'remappers',
						'permissions',
						'input_devices',
						'environment',
						'services',
						'app_folders',
						'instances_before_run',
						'instances_end',
						'idle_cpu',
						'unified_log'
					])
						assert.match(stepsText, new RegExp(`^${name}\\s+exit=\\d+$`, 'm'), `step ${name}`);
					assert.match(stepsText, /^facts\s+exit=0$/m);
					assert.match(result.stdout, /^\[field-report\] ▶ step 1\/\d+ versions$/m, 'step k/N');
					assert.match(result.stdout, /^\[field-report\] {3}✅ versions \(\d+ s\)$/m);
					assert.match(
						result.stdout,
						/^\[field-report\] {3}\.\.\. idle_cpu still running \(\d+ s\)/m,
						'heartbeat'
					);
					assert.match(result.stdout, /waiting for you: keep your hands off the keyboard/);
					assert.match(
						fs.readFileSync(reportFile(folder, 'instances_start.txt'), 'utf8'),
						/^fact\tsample\tphase=start\tt=\d+$/m
					);
					const env = JSON.parse(fs.readFileSync(reportFile(folder, 'env.json'), 'utf8'));
					assert.equal(env.os, 'mac');
					assert(
						env.remappers.some((row) => row.name === 'Karabiner-Elements'),
						'Karabiner is always named'
					);
					const times = fs.readFileSync(reportFile(folder, 'step_times.tsv'), 'utf8');
					assert.match(times, /^versions\tcollector\t\d+\t\d+\t\d+\t30$/m);
					assert.match(times, /^field_run\tphase\t\d+\t\d+\t0\t\d+$/m);
					assert.match(
						fs.readFileSync(reportFile(folder, 'timeline.txt'), 'utf8'),
						/^## Slowest steps$/m
					);
					assert.match(
						fs.readFileSync(reportFile(folder, 'analysis.md'), 'utf8'),
						/^## Slowest steps$/m
					);
					// The analysis runs even without a day log, on the probes' verdicts.
					assert.match(result.stdout, /Check verdicts summary: ✅ \d+ pass, ❌ \d+ fail, /);
					assert.match(result.stdout, /Log analysis: \d+ error group\(s\)/);
					assert.match(
						fs.readFileSync(reportFile(folder, 'steps.txt'), 'utf8'),
						/^analysis\s+exit=0$/m
					);
					const committed = git(paths.clone, 'show', '--name-only', '--format=', 'HEAD');
					assert.match(committed, /field_run\/done\.json/);
					assert.match(committed, /\/analysis\.md$/m);
					assert.match(committed, /\/analysis\.json$/m);
				} finally {
					driver.child.kill();
				}
			}
		);

		await check(
			'the collector prints a guided prompt once and ends on one verdict per TODO point',
			async () => {
				const paths = fixture('guided');
				const driver = startDriver(paths, 'guided');
				try {
					await waitFor(driver.readyPath);
					const result = await runCollector(paths);
					assert.equal(result.status, 0, `${result.stdout}\n${result.stderr}`);
					const announced = result.stdout.match(
						/👉 GUIDED guided_capslock_chord \(up to 90 s\): Press Ctrl\+Caps Lock once/g
					);
					assert.equal(announced?.length, 1, `the prompt is printed once:\n${result.stdout}`);
					assert.match(result.stdout, /type s and Enter to skip it/);
					assert.match(result.stdout, /Stay at the Mac: the guided steps print a gesture here/);
					// No terminal here: the collector never answers for the person
					assert(!fs.existsSync(path.join(paths.clone, spec.folder, spec.guided.answer)));
					const folder = reportFolder(paths);
					assert.match(
						fs.readFileSync(reportFile(folder, 'steps.txt'), 'utf8'),
						/^todo_summary\s+exit=0$/m
					);
					const summary = JSON.parse(
						fs.readFileSync(reportFile(folder, 'todo_summary.json'), 'utf8')
					);
					const coverage = JSON.parse(fs.readFileSync(path.join(ROOT, TODO_COVERAGE), 'utf8'));
					assert.deepEqual(
						summary.points.map((point) => point.id),
						coverage.points.map((point) => point.id)
					);
					const capslock = summary.points.find((point) => point.id === 'ctrl_capslock');
					assert.equal(capslock.verdict, 'needs_person');
					assert.match(result.stdout, /TODO « To confirm on the Mac », one verdict per point/);
					assert.match(result.stdout, /needs_person +ctrl_capslock/);
					assert.match(result.stdout, /not_testable +app_cloner +\(not field-testable: /);
					const committed = git(paths.clone, 'show', '--name-only', '--format=', 'HEAD');
					assert.match(committed, /\/todo_summary\.md$/m);
				} finally {
					driver.child.kill();
				}
			}
		);

		await check(
			'the probe runs after-logout first when an earlier run left its marker, and says why it skipped otherwise',
			async () => {
				for (const withMarker of [true, false]) {
					const paths = fixture(withMarker ? 'probe-marker' : 'probe-no-marker');
					const log = addProbe(paths, withMarker);
					const driver = startDriver(paths, 'done');
					try {
						await waitFor(driver.readyPath);
						const result = await runCollector(paths);
						assert.equal(result.status, 0, `${result.stdout}\n${result.stderr}`);
						const runs = fs.readFileSync(log, 'utf8').split('\n').slice(0, -1);
						const expected = withMarker
							? [
									'marker-path',
									'after-logout',
									'',
									'--write-prefs',
									'--replace-ergopti --write-prefs'
								]
							: ['marker-path', '', '--write-prefs', '--replace-ergopti --write-prefs'];
						assert.deepEqual(runs, expected);
						const steps = fs.readFileSync(path.join(reportFolder(paths), 'steps.txt'), 'utf8');
						assert.match(
							steps,
							withMarker
								? /^probe_after_logout\s+exit=0$/m
								: /^probe_after_logout\s+skipped \(no marker from an earlier run\)$/m
						);
						assert.match(steps, /^probe_replace_ergopti\s+exit=0$/m);
					} finally {
						driver.child.kill();
					}
				}
			}
		);

		await check(
			'a request the app never takes is withdrawn when the collector gives up',
			async () => {
				const paths = fixture('never-accepted');
				paths.env.FIELD_RUN_ACCEPT_SECONDS_OVERRIDE = '2';
				const driver = startScriptedDriver(paths, 'never');
				try {
					await waitFor(driver.readyPath);
					const result = await runCollector(paths);
					assert.equal(result.status, 0, `${result.stdout}\n${result.stderr}`);
					const folder = reportFolder(paths);
					assert.match(
						fs.readFileSync(reportFile(folder, 'steps.txt'), 'utf8'),
						/^field_run\s+exit=1$/m
					);
					assert.match(
						fs.readFileSync(reportFile(folder, 'field_run.txt'), 'utf8'),
						/request withdrawn/
					);
					assert.equal(
						fs.existsSync(driver.requestPath),
						false,
						'no request is left for the app to run unobserved'
					);
				} finally {
					driver.child.kill();
				}
			}
		);

		await check(
			'acceptance waits across a developer app that restarts after its readiness',
			async () => {
				const paths = fixture('restarted');
				// Shorter than the time the stand-in takes from the request to its acceptance:
				// only a budget that restarts with the new readiness lets the run through.
				paths.env.FIELD_RUN_ACCEPT_SECONDS_OVERRIDE = '4';
				const driver = startScriptedDriver(paths, 'restart');
				try {
					await waitFor(driver.readyPath);
					const result = await runCollector(paths);
					assert.equal(result.status, 0, `${result.stdout}\n${result.stderr}`);
					const folder = reportFolder(paths);
					assert.match(
						fs.readFileSync(reportFile(folder, 'steps.txt'), 'utf8'),
						/^field_run\s+exit=0$/m
					);
					const text = fs.readFileSync(reportFile(folder, 'field_run.txt'), 'utf8');
					assert.match(text, /published its readiness again/);
					assert(fs.existsSync(reportFile(folder, 'field_run/01_field_lease.json')));
				} finally {
					driver.child.kill();
				}
			}
		);

		await check(
			'started on dev, the collector reports on a field branch derived from dev and names its base',
			async () => {
				const paths = fixture('from-dev', { onDev: true });
				const driver = startDriver(paths, 'done');
				try {
					await waitFor(driver.readyPath);
					const devBefore = git(paths.clone, 'rev-parse', 'dev').trim();
					const result = await runCollector(paths);
					assert.equal(result.status, 0, `${result.stdout}\n${result.stderr}`);
					const today = git(
						paths.clone,
						'log',
						'-1',
						'--format=%cd',
						'--date=format:%Y-%m-%d'
					).trim();
					const expected = `field/mac-${today}-dev`;
					assert.equal(git(paths.clone, 'branch', '--show-current').trim(), expected);
					assert.equal(git(paths.clone, 'rev-parse', 'dev').trim(), devBefore, 'dev must not move');
					assert.equal(
						git(paths.clone, 'config', '--get', `branch.${expected}.ergoptiFieldBase`),
						'dev'
					);
					const folder = reportFolder(paths);
					assert(fs.existsSync(reportFile(folder, 'field_run', spec.files.done)));
					assert.match(
						fs.readFileSync(reportFile(folder, 'base.txt'), 'utf8'),
						/^field_branch: field\/mac-.*-dev\nbase: dev\ncommit: \w+\n$/
					);
				} finally {
					driver.child.kill();
				}
			}
		);

		await check(
			'without --push the report is saved locally and git is left alone (no branch, commit or push)',
			async () => {
				const paths = fixture('local', { onDev: true });
				const driver = startDriver(paths, 'done');
				try {
					await waitFor(driver.readyPath);
					const headBefore = git(paths.clone, 'rev-parse', 'HEAD').trim();
					const result = await runCollector(paths, undefined, { push: false });
					assert.equal(result.status, 0, `${result.stdout}\n${result.stderr}`);
					assert.equal(
						git(paths.clone, 'branch', '--show-current').trim(),
						'dev',
						'no field branch'
					);
					assert.equal(
						git(paths.clone, 'rev-parse', 'HEAD').trim(),
						headBefore,
						'nothing committed'
					);
					assert.equal(git(paths.clone, 'stash', 'list').trim(), '', 'nothing stashed');
					assert.equal(
						git(paths.clone, 'ls-remote', '--heads', 'origin', 'field/*').trim(),
						'',
						'nothing pushed'
					);
					const folder = reportFolder(paths);
					assert.match(
						fs.readFileSync(reportFile(folder, 'base.txt'), 'utf8'),
						/^field_branch: dev\nbase: dev\ncommit: \w+\n$/
					);
					assert.match(result.stdout, /Saved locally in .*: nothing was committed or pushed\./);
					assert.match(result.stdout, /Attach that folder .* to an issue/);
				} finally {
					driver.child.kill();
				}
			}
		);

		await check('a refusal is reported and the other steps still run and commit', async () => {
			const paths = fixture('refused');
			const driver = startDriver(paths, 'refuse');
			try {
				await waitFor(driver.readyPath);
				const result = await runCollector(paths);
				assert.equal(result.status, 0, `${result.stdout}\n${result.stderr}`);
				const folder = reportFolder(paths);
				assert.match(
					fs.readFileSync(reportFile(folder, 'steps.txt'), 'utf8'),
					/^field_run\s+exit=1$/m
				);
				assert.match(
					fs.readFileSync(reportFile(folder, 'field_run_refused.json'), 'utf8'),
					/"reason":"busy"/
				);
				assert.match(
					fs.readFileSync(reportFile(folder, 'steps.txt'), 'utf8'),
					/^versions\s+exit=/m
				);
			} finally {
				driver.child.kill();
			}
		});

		await check('Ctrl-C during the field run still commits its results and logs', async () => {
			const paths = fixture('interrupted');
			// LogsDirPath moves the day logs; the launcher's own log stays in the default folder
			const defaultLogs = path.join(paths.home, ...appDirs.segments('logs.macos', 'macos'));
			const logs = path.join(paths.home, 'moved-logs', appDirs.folderName('macos'));
			fs.mkdirSync(defaultLogs, { recursive: true });
			fs.mkdirSync(logs, { recursive: true });
			fs.writeFileSync(
				path.join(defaultLogs, 'launcher.log'),
				'[2026-10-30 21:06:03] embedded Hammerspoon exited with status 70\n'
			);
			const today = new Date();
			const day = [
				today.getFullYear(),
				String(today.getMonth() + 1).padStart(2, '0'),
				String(today.getDate()).padStart(2, '0')
			].join('-');
			fs.writeFileSync(
				path.join(logs, `Ergoptia_${day}.log`),
				"[INFO] fixture day log\n[DEBUG] [keymap] Auto-expand: 'adr' → '12 rue privée'.\n" +
					`${day} 10:00:00:000 [ERROR] [menu] Fixture menu failure 3.\n` +
					`${day} 10:00:01:000 [WARNING] [preferences] Slow preferences save 900 ms (prepare=1 write=1 ms; operations=1; ).\n`
			);
			// The trail a lost reload left (diagnostics/adapters/reload_breadcrumb.lua), then the next boot
			fs.writeFileSync(
				path.join(defaultLogs, 'reload_breadcrumb.txt'),
				'accepted 5000.000\nlease_fence_requested 5001.250\nboot 9000.000\n'
			);
			// A configuration folder moved by the launcher's paths.toml, as
			// config_paths.lua reads it: the collisions must follow it.
			const moved = path.join(paths.home, 'moved-config');
			const pathsFile = path.join(
				paths.home,
				...appDirs.segments('config.macos', 'macos', 'paths_file')
			);
			fs.mkdirSync(path.dirname(pathsFile), { recursive: true });
			fs.writeFileSync(pathsFile, `ConfigDirPath = "${moved}/"\nLogsDirPath = "${logs}/"\n`);
			const personal = path.join(moved, 'hotstrings');
			fs.mkdirSync(personal, { recursive: true });
			fs.writeFileSync(
				path.join(personal, 'personal_hotstrings.toml'),
				'[[metiers]]\n"sru" = { output = "SECRET-SRU", is_word = true, priority = 100 }\n'
			);
			const driver = startDriver(paths, 'hang');
			try {
				await waitFor(driver.readyPath);
				const result = await runCollector(paths, (child) => {
					const poll = setInterval(() => {
						const reports = path.join(paths.clone, 'docs/field-reports');
						const folders = fs.existsSync(reports) ? fs.readdirSync(reports) : [];
						const text = folders.length ? path.join(reports, folders[0], 'field_run.txt') : '';
						if (
							text &&
							fs.existsSync(text) &&
							/01_field_lease: pass/.test(fs.readFileSync(text, 'utf8'))
						) {
							clearInterval(poll);
							// The terminal sends Ctrl-C to the whole foreground group
							process.kill(-child.pid, 'SIGINT');
						}
					}, 100);
					child.on('close', () => clearInterval(poll));
				});
				assert.equal(result.status, 130, `${result.stdout}\n${result.stderr}`);
				const folder = reportFolder(paths);
				assert(fs.existsSync(reportFile(folder, 'field_run/01_field_lease.json')));
				const copied = fs.readFileSync(reportFile(folder, `Ergoptia_${day}.log`), 'utf8');
				assert.match(copied, /fixture day log/);
				assert.doesNotMatch(copied, /rue privée|'adr'/, 'the pushed log must carry no typed text');
				// The analysis reads the scrubbed copy, even after Ctrl-C.
				const analysis = JSON.parse(fs.readFileSync(reportFile(folder, 'analysis.json'), 'utf8'));
				assert.equal(analysis.errors.find((group) => group.module === 'menu').count, 1);
				assert.equal(
					analysis.performance.find((row) => row.metric === 'preferences.save').verdict,
					'over'
				);
				assert.doesNotMatch(
					fs.readFileSync(reportFile(folder, 'analysis.md'), 'utf8'),
					/rue privée|'adr'/,
					'the analysis quotes no typed text'
				);
				const collisions = fs.readFileSync(reportFile(folder, 'hotstring_collisions.txt'), 'utf8');
				assert.match(collisions, /^'sru' personal is_word=True priority=100$/m);
				assert.doesNotMatch(
					collisions,
					/SECRET-SRU|metiers/,
					'no personal text or section travels'
				);
				assert.match(
					fs.readFileSync(reportFile(folder, 'steps.txt'), 'utf8'),
					/^collector\s+interrupted$/m
				);
				assert.match(git(paths.clone, 'log', '-1', '--format=%s'), /\(interrupted\)$/);
				const committed = git(paths.clone, 'show', '--name-only', '--format=', 'HEAD');
				assert.match(committed, /field_run\/01_field_lease\.json/);
				assert.match(committed, /Ergoptia_\d{4}-\d{2}-\d{2}\.log/);
				assert.equal(
					fs.readFileSync(reportFile(folder, 'reload_breadcrumb.txt'), 'utf8'),
					'accepted 5000.000\nlease_fence_requested 5001.250\nboot 9000.000\n',
					'the reload trail travels as written'
				);
				assert.match(committed, /reload_breadcrumb\.txt/);
				assert.match(
					fs.readFileSync(reportFile(folder, 'launcher.log'), 'utf8'),
					/embedded Hammerspoon exited with status 70/,
					'launcher.log is read from the default folder, not the moved one'
				);
				assert.match(
					fs.readFileSync(reportFile(folder, 'steps.txt'), 'utf8'),
					/^hammerspoon-fatal\.txt\s+missing$/m
				);
				assert.equal(git(paths.clone, 'status', '--porcelain', '--untracked-files=no'), '');
			} finally {
				driver.child.kill();
			}
		});
	} finally {
		fs.rmSync(scratch, { recursive: true, force: true });
	}
	console.log(`[OK] macOS field run contract (${checks} checks).`);
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
