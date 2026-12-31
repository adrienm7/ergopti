// tools/test/test-linux-field-report-contract.cjs

/**
 * ==============================================================================
 * MODULE: Linux Field Report Collector Tests
 * DESCRIPTION:
 * Runs the real {tools}/dev/field-report/collect-linux-field-report.sh in fixture clones with
 * a file:// origin, a stand-in luajit that names a fixture logs folder, and
 * shims for the session commands. Pins the contract it shares with the macOS
 * collector:
 * 1. the field report names come from the shared identifiers, and the logs
 *    folder from the driver's own resolver;
 * 2. with --push, from dev the report goes to field/linux-<today>-dev, the
 *    base is recorded in git config and in base.txt, only the report folder
 *    is committed (logs included with -f), and the branch is pushed; without
 *    it (the default) the report is only saved and git is left alone;
 * 3. on that field branch a later run reads the recorded base, brings the
 *    base's new commit from origin and reuses the branch;
 * 4. a base that is not on origin is not updated and still reports;
 * 5. Ctrl-C still commits the evidence, marked interrupted;
 * 6. tracked changes are refused before anything is switched;
 * 7. the collector runs its own checks ({tools}/dev/field-report/machine/linux-field-shell-checks.sh)
 *    and the shared analyser, which marks every verdict and writes
 *    analysis.md and analysis.json from the scrubbed copies only.
 * ==============================================================================
 */

'use strict';

const { today } = require('./lib/away-from-midnight.cjs');
const { PATH_FILES } = require('./lib/planted-paths.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const assert = require('node:assert/strict');
// The command and its systemd unit bear the application's name.
const COMMAND = require('../lib/product/products.cjs').name('app', 'slug');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { matching } = require('../lib/path_pattern.cjs');
const { expand: repoPath } = repoPaths;
const { spawn, spawnSync } = require('node:child_process');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { escapeRegExp } = require('../lib/text/text-escape.cjs');
const AppDirs = require('./lib/app-dirs.cjs');
const { runChecks } = require('./lib/concurrent-checks.cjs');

// Before any module-level probe: the analyser description below spawns python3,
// which on Windows is the Store alias and would throw before this skip.
if (process.platform === 'win32') {
	console.log('[SKIP] The Linux field report collector is a Linux shell tool; not run on Windows.');
	process.exit(0);
}

const ROOT = path.resolve(__dirname, '../..');
const SCRIPT = repoPath('{tools}/dev/field-report/collect-linux-field-report.sh');
const FIELD_GIT = repoPath('{tools}/dev/field-report/field-report-git.sh');
const MAC_SCRIPT = repoPath('{tools}/dev/field-report/collect-macos-field-report.sh');
const IDENTIFIERS = repoPath('{ergoptia.shared}/core/text/_generated/identifiers.sh');
const IDENTIFIERS_JSON = repoPath('{ergoptia.shared}/core/text/data/identifiers.json');
const APP_DIRS = repoPath('{ergoptia.shared}/core/fs/_generated/app_dirs.lua');
const LOG_SCRUB = repoPath('{tools}/dev/field-report/field-log-scrub.py');
const REPORT_REDACT = repoPath('{tools}/dev/field-report/field-report-redact.py');
const COLLISIONS = repoPath('{tools}/dev/field-report/hotstring-collisions.py');
// The TOML reader the scrubber and the collisions share.
const TOML_READER = repoPath('{tools}/dev/field-report/field_toml.py');
// The collector's guided and probe steps, and the per-TODO-point summary.
const GUIDED = repoPath('{tools}/dev/field-report/field-guided.py');
const GUIDED_STEPS = repoPath('{ergoptia.linux}/diagnostics/data/field_guided_steps.json');
const TODO_SUMMARY = repoPath('{tools}/dev/field-report/field-todo-summary.py');
const TODO_COVERAGE = repoPath('{ergoptia.linux}/diagnostics/data/field_todo_coverage.json');
// The summary fills the product placeholders from the generated names, found
// through the generated path projection: both ship with the summary.
const TODO_SUMMARY_SOURCES = [
	repoPaths.rel('tools.lib', '_generated/repo_paths.py'),
	IDENTIFIERS.replace(/\.sh$/, '.py')
];
const RUN_STEPS = repoPath('{ergoptia.linux}/diagnostics/data/field_run_steps.json');
const SHELL_CHECKS = repoPath('{tools}/dev/field-report/machine/linux-field-shell-checks.sh');
const FIELD_RUN = repoPath('{tools}/dev/field-report/machine/linux-field-run.sh');
const SERVICE = `${repoPath('{ergoptia.linux}')}/${COMMAND}.service`;
// The analyser and the declarations it reads its budgets from.
const ANALYSER = repoPath('{tools}/dev/field-report/field-log-analyse.py');
// The step runner, the machine diagnostics and the facts builder.
const STEPS_LIB = repoPath('{tools}/dev/field-report/field-report-steps.sh');
const DIAGNOSTICS = repoPath('{tools}/dev/field-report/machine/linux-field-diagnostics.sh');
const FACTS = repoPath('{tools}/dev/field-report/field-report-facts.py');
const ANALYSER_SOURCES = JSON.parse(
	spawnSync('python3', [path.join(ROOT, ANALYSER), '--repo', ROOT, '--describe'], {
		encoding: 'utf8'
	}).stdout
).sources;
const BUNDLED_SAMPLE = repoPath('{ergoptia.hotstrings_catalogue}/french/autocorrection.toml');

const names = JSON.parse(fs.readFileSync(path.join(ROOT, IDENTIFIERS_JSON), 'utf8')).field_report;
names.folder = repoPath(names.folder);
const collector = readSpelled(path.join(ROOT, SCRIPT));
const helper = readSpelled(path.join(ROOT, FIELD_GIT));
const appDirs = readSpelled(path.join(ROOT, APP_DIRS));
const appDir = (key) => appDirs.match(new RegExp(`\\b${key} = "([^"]+)"`))[1];
const LOG_FILES = {
	main: appDir('unified_prefix'),
	errors: appDir('errors_prefix'),
	extension: appDir('extension'),
	bootstrap: appDir('bootstrap_log'),
	crashes: appDir('crash_reports_dir')
};

const scratch = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-linux-field-')));

const GIT_IDENTITY = {
	GIT_AUTHOR_NAME: 'Fixture',
	GIT_AUTHOR_EMAIL: 'fixture@example.invalid',
	GIT_COMMITTER_NAME: 'Fixture',
	GIT_COMMITTER_EMAIL: 'fixture@example.invalid',
	GIT_CONFIG_GLOBAL: '/dev/null',
	GIT_CONFIG_NOSYSTEM: '1'
};

/** Runs git in a folder and fails on error. */
function git(cwd, ...args) {
	const result = spawnSync('git', args, {
		cwd,
		encoding: 'utf8',
		env: { ...process.env, ...GIT_IDENTITY }
	});
	assert.equal(result.status, 0, `git ${args.join(' ')}: ${result.stderr}`);
	return result.stdout.trim();
}

/** Writes one executable shim. */
function shim(bin, name, body) {
	fs.writeFileSync(path.join(bin, name), `#!/bin/sh\n${body}\n`, { mode: 0o755 });
}

/**
 * Builds a fixture clone whose origin holds dev, checked out on `start`.
 * @param {string} name Fixture folder name.
 * @param {{start?: string, hang?: boolean}} [options] Starting branch (pushed
 *   to origin unless it is local-only), and whether a step hangs.
 */
function fixture(name, { start = 'dev', localOnly = false, hang = false } = {}) {
	const base = path.join(scratch, name);
	const clone = path.join(base, 'clone');
	const origin = path.join(base, 'origin.git');
	const bin = path.join(base, 'bin');
	const home = path.join(base, 'home');
	const logs = path.join(home, 'state', ...AppDirs.segments('logs.linux', 'linux'));
	for (const relative of [
		SCRIPT,
		FIELD_GIT,
		IDENTIFIERS,
		LOG_SCRUB,
		REPORT_REDACT,
		COLLISIONS,
		TOML_READER,
		GUIDED,
		GUIDED_STEPS,
		TODO_SUMMARY,
		TODO_COVERAGE,
		...TODO_SUMMARY_SOURCES,
		RUN_STEPS,
		BUNDLED_SAMPLE,
		SHELL_CHECKS,
		// The collector reads the bundled catalogue's path from the generated paths file.
		...PATH_FILES,
		FIELD_RUN,
		SERVICE,
		ANALYSER,
		STEPS_LIB,
		DIAGNOSTICS,
		FACTS,
		...ANALYSER_SOURCES
	]) {
		fs.mkdirSync(path.dirname(path.join(clone, relative)), { recursive: true });
		fs.copyFileSync(path.join(ROOT, relative), path.join(clone, relative));
	}
	fs.mkdirSync(path.join(clone, repoPath('{ergoptia.linux}/bin')), { recursive: true });
	fs.writeFileSync(path.join(clone, repoPath('{ergoptia.linux}/bin/.keep')), '');
	// The logs are ignored in the real clone too: the collector adds them with -f
	fs.writeFileSync(path.join(clone, '.gitignore'), '*.log\n');
	fs.mkdirSync(bin, { recursive: true });
	fs.mkdirSync(logs, { recursive: true });
	const day = today();
	fs.writeFileSync(
		path.join(logs, `${LOG_FILES.main}${day}${LOG_FILES.extension}`),
		'2026-10-28 10:00:00 [INFO] [BootProfile] Boot complete in 812 ms (cpu 300 ms) since the process started.\n' +
			'2026-10-28 10:01:00 [INFO] [network_check] check=network verdict=pass steps=1 pac=pass\n' +
			'2026-10-28 10:01:10 [INFO] [composer_check] check=composer verdict=fail steps=2 build=fail\n' +
			'2026-10-28 10:01:20 [INFO] [field_check] check=layout_probe verdict=skip steps=0\n' +
			'2026-10-28 10:01:30 [INFO] [field_check] check=typing_probe verdict=needs_typing steps=1\n' +
			'2026-10-28 10:01:40 [INFO] [field_check] check=odd_probe verdict=partial steps=1\n' +
			'2026-10-28 10:02:00 [WARNING] [Fixture] a warning\n' +
			"2026-10-28 10:03:00 [ERROR] [injector] Cannot deliver 'TYPEDCANARY' before erasing its trigger: boom.\n" +
			"2026-10-28 10:04:00 [TRACE] [injector] inject(): bc=3 text='TYPEDCANARY'…\n"
	);
	fs.writeFileSync(path.join(logs, `${LOG_FILES.main}2000-01-01${LOG_FILES.extension}`), 'old\n');
	fs.writeFileSync(path.join(logs, LOG_FILES.bootstrap), 'refused session_lock\n');
	// No person and no terminal here: each guided step reads its sources and gives its
	// verdict at once. One second each made 13 s of every run.
	const env = {
		...process.env,
		...GIT_IDENTITY,
		HOME: home,
		USER: 'fixtureuser',
		FIELD_GUIDED_SECONDS_OVERRIDE: '0',
		// A one-second heartbeat and a two-second idle window: the idle step then
		// outlives one heartbeat, which the run must print.
		FIELD_HEARTBEAT_SECONDS_OVERRIDE: '1',
		FIELD_IDLE_SECONDS_OVERRIDE: '2',
		FIELD_SAMPLER_SECONDS: '1'
	};
	git(clone, 'init', '-q', '-b', 'dev');
	git(clone, 'add', '-A');
	git(clone, 'commit', '-q', '-m', 'fixture');
	// The repository's pre-commit hook formats and re-stages the staged files:
	// a commit naming its paths does that on a temporary index, and the real
	// one kept the unformatted bytes (2026-11-23, the switch back to dev failed).
	const hook = path.join(clone, '.git', 'hooks', 'pre-commit');
	fs.writeFileSync(
		hook,
		'#!/bin/sh\nfor f in $(git diff --cached --name-only -- "*analysis.md"); do\n\tprintf "\\n" >> "$f"\n\tgit add -f -- "$f"\ndone\n'
	);
	fs.chmodSync(hook, 0o755);
	spawnSync('git', ['init', '-q', '--bare', origin], { encoding: 'utf8', env });
	git(clone, 'remote', 'add', 'origin', `file://${origin}`);
	git(clone, 'push', '-q', 'origin', 'dev');
	if (start !== 'dev') {
		git(clone, 'switch', '-q', '-c', start);
		if (!localOnly) git(clone, 'push', '-q', 'origin', start);
	}
	shim(bin, 'uname', 'echo Linux');
	// The driver's resolver: the folder, then the app_dirs.lua file names.
	shim(
		bin,
		'luajit',
		`case "$*" in *get_logs_dir*) printf '%s\\n' "${logs}" "${LOG_FILES.main}" "${LOG_FILES.errors}" "${LOG_FILES.extension}" "${LOG_FILES.bootstrap}" "${LOG_FILES.crashes}" "${home}/personal_hotstrings.toml" "${home}/metrics.sqlite" ;; *) echo "LuaJIT fixture" ;; esac`
	);
	// A fact that names the home folder and the user: both must be masked.
	shim(bin, 'localectl', `echo "VC Keymap: fr in ${home}/keymaps for fixtureuser"`);
	const marker = path.join(base, 'hanging');
	shim(bin, 'ss', hang ? `: > "${marker}"\nsleep 30` : 'echo "LISTEN 127.0.0.1:11434 ollama"');
	for (const name of ['systemctl', 'pgrep', 'gsettings', 'setxkbmap'])
		shim(bin, name, `echo "${name} fixture"`);
	return { base, clone, origin, bin, home, env, logs, marker };
}

/**
 * Runs the real collector inside a fixture, by default as the maintainer's
 * --push run (to the fixture's file:// origin).
 * @param {object} paths Fixture paths.
 * @param {{push?: boolean, onStart?: (child: object) => void}} [options] push=false runs the local default.
 */
function runCollector(paths, { push = true, onStart } = {}) {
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
		const timer = setTimeout(() => child.kill('SIGKILL'), 60000);
		child.on('close', (status) => {
			clearTimeout(timer);
			resolve({ status, stdout, stderr });
		});
	});
}

/** The report folders a fixture holds, oldest first. */
function reportFolders(paths) {
	const reports = path.join(paths.clone, names.folder);
	return fs.existsSync(reports)
		? fs
				.readdirSync(reports)
				.sort()
				.map((folder) => path.join(reports, folder))
		: [];
}

/** Reads one report file. */
/** A report file wherever field-report-tidy.py sorted it (0_main, 1_logs, 2_digests, 3_system), else at the root. */
function reportFile(folder, name) {
	for (const sub of ['', '0_main', '1_logs', '2_digests', '3_system']) {
		const candidate = path.join(folder, sub, name);
		if (fs.existsSync(candidate)) return candidate;
	}
	return path.join(folder, name);
}

function read(folder, name) {
	return fs.readFileSync(reportFile(folder, name), 'utf8');
}

// Each scenario owns its fixture and mostly waits: they run side by side.
runChecks(
	'Linux field report collector',
	async (check) => {
		check('the field report names come from the shared identifiers', () => {
			assert.deepEqual(Object.keys(names).sort(), [
				'base_config_key',
				'branch_prefix',
				'environment',
				'folder'
			]);
			const identifiers = readSpelled(path.join(ROOT, IDENTIFIERS));
			assert.match(identifiers, /^ERGOPTI_FIELD_REPORT_BRANCH_PREFIX="field\/"$/m);
			for (const [file, text] of [
				[SCRIPT, collector],
				[FIELD_GIT, helper],
				[MAC_SCRIPT, readSpelled(path.join(ROOT, MAC_SCRIPT))]
			]) {
				const code = text
					.split('\n')
					.filter((line) => !/^\s*#/.test(line))
					.join('\n');
				for (const value of Object.values(names))
					assert(!code.includes(value), `${file} spells ${value} instead of the shared name`);
			}
			for (const text of [collector, readSpelled(path.join(ROOT, MAC_SCRIPT))]) {
				assert.match(
					text,
					matching.m`^\. "\$REPO_ROOT/{ergoptia.shared}/core/text/_generated/identifiers\.sh"$`
				);
				assert.match(text, /^\. "\$REPO_ROOT\/tools\/dev\/field-report\/field-report-git\.sh"$/m);
			}
			for (const key of ['BRANCH_PREFIX', 'FOLDER', 'BASE_CONFIG_KEY'])
				assert.match(helper, new RegExp(`\\$\\{ERGOPTI_FIELD_REPORT_${key}\\}`));
		});

		check("the logs folder and file names are the driver's own", () => {
			assert.match(collector, /require\("settings\.engine\.paths"\)\.get_logs_dir\(\)/);
			assert.match(collector, /require\("core.fs._generated.app_dirs"\)/);
			assert.doesNotMatch(
				collector.replace(/^\s*#.*$/gm, ''),
				new RegExp(`${LOG_FILES.main}|\\.local/state|${LOG_FILES.bootstrap.replace('.', '\\.')}`),
				'no second copy of a log name or folder formula'
			);
		});

		check('the header says what the collector does not cover and why', () => {
			assert.match(collector, /^# NOT COVERED, AND WHY:$/m);
			assert.match(collector, /A daemon that is not running gets no field run/);
			assert.match(collector, /No diagnostics export\./);
		});

		check(
			"the field run asks the daemon itself, with the shared declaration's folders and names",
			() => {
				assert.match(
					collector,
					/^\. "\$REPO_ROOT\/tools\/dev\/field-report\/machine\/linux-field-run\.sh"$/m
				);
				assert.match(collector, /^field_linux_run "\$\{REPO_ROOT\}" "\$\{out\}"/m);
				// The composer check needs the app's Python: the collector installs it
				// first, running it being the consent, said in one line before the download.
				const ensure = collector.search(/^field_linux_ensure_python "\$\{REPO_ROOT\}"/m);
				assert.ok(ensure >= 0, "the collector installs the app's Python");
				assert.ok(
					ensure < collector.search(/^field_linux_run /m),
					'Python is installed before the field run asks the daemon'
				);
				const runner = readSpelled(path.join(ROOT, FIELD_RUN));
				assert.match(runner, /require\("layouts\.engine\.registry\.registry"\)\.install_python\(/);
				assert.match(runner, /running this collector is the consent/);
				assert.match(runner, /require\("diagnostics\.engine\.field_run\.field_run"\)/);
				assert.match(runner, /FieldRun\.load\(/);
				assert.doesNotMatch(
					runner.replace(/^\s*#.*$/gm, ''),
					/field-run|ready\.json|request\.json|done\.json|"schema":1|\["all"\]/,
					'no second copy of a folder, a file name, the schema or the every-step word'
				);
			}
		);

		check(
			'started on dev, the report goes to field/linux-<today>-dev, names its base and is pushed',
			async () => {
				const paths = fixture('from-dev');
				const devBefore = git(paths.clone, 'rev-parse', 'dev');
				const result = await runCollector(paths);
				assert.equal(result.status, 0, `${result.stdout}\n${result.stderr}`);
				const expected = `${names.branch_prefix}linux-${today()}-dev`;
				assert.equal(git(paths.clone, 'branch', '--show-current'), expected);
				assert.equal(git(paths.clone, 'rev-parse', 'dev'), devBefore, 'dev must not move');
				assert.equal(
					git(paths.clone, 'config', '--get', `branch.${expected}.${names.base_config_key}`),
					'dev'
				);
				const folders = reportFolders(paths);
				assert.equal(folders.length, 1);
				const folder = folders[0];
				assert.match(path.basename(folder), /^linux-\d{4}-\d{2}-\d{2}_\d{6}$/);
				const head = git(paths.clone, 'rev-parse', '--short', 'HEAD~1');
				assert.equal(
					read(folder, 'base.txt'),
					`field_branch: ${expected}\nbase: dev\ncommit: ${head}\n`
				);
				const steps = read(folder, 'steps.txt');
				for (const name of [
					'versions',
					'session',
					'toolchain',
					'input_access',
					'units',
					'listeners',
					'field_python'
				])
					assert.match(steps, new RegExp(`^${name}\\s+exit=\\d+$`, 'm'));
				const dayLog = `${LOG_FILES.main}${today()}${LOG_FILES.extension}`;
				assert.match(steps, new RegExp(`^${escapeRegExp(dayLog)}\\s+copied \\(scrubbed\\)$`, 'm'));
				assert.match(steps, /^hotstring_collisions\s+exit=0$/m);
				// The guided and probe steps, then one verdict per TODO point
				assert.match(steps, /^field_guided\s+exit=0$/m);
				assert.match(steps, /^todo_summary\s+exit=0$/m);
				// The session probes are the daemon's field run step now (field_setup)
				assert(
					!fs
						.readdirSync(path.join(folder, 'field_guided'))
						.some((name) =>
							/_linux_(input_access|autostart|polkit_agent|focus_listener)\.json$/.test(name)
						),
					'the collector no longer probes what the daemon checks'
				);
				const topology = JSON.parse(read(folder, 'field_guided/01_linux_window_topology.json'));
				assert.equal(topology.verdict, 'fail', 'no Metrics database is named, never a pass');
				assert.match(topology.codes.join(','), /topo_window_move_no_metrics_database/);
				// The day log exists but holds no withdrawal: no gesture, never a pass
				const window = JSON.parse(
					read(folder, 'field_guided/05_linux_prediction_window_switch.json')
				);
				assert.equal(window.verdict, 'needs_person');
				assert.deepEqual(window.codes, ['gesture_not_observed_0s']);
				const hands = JSON.parse(read(folder, 'field_guided/06_linux_prediction_keep.json'));
				assert.equal(hands.verdict, 'needs_person');
				assert.deepEqual(hands.codes, ['no_answer_0s']);
				assert.match(
					result.stdout,
					/👉 GUIDED linux_network_toggle \(up to 0 s\): Unplug the network/
				);
				const todoSummary = JSON.parse(read(folder, 'todo_summary.json'));
				const coverage = JSON.parse(fs.readFileSync(path.join(ROOT, TODO_COVERAGE), 'utf8'));
				assert.deepEqual(
					todoSummary.points.map((point) => point.id),
					coverage.points.map((point) => point.id)
				);
				assert.match(result.stdout, /TODO « To confirm on Linux », one verdict per point/);
				assert.doesNotMatch(result.stdout, /GUIDED linux_physical_shortcut/);
				assert.doesNotMatch(
					read(folder, dayLog),
					/TYPEDCANARY/,
					'the pushed day log keeps no typed text'
				);
				assert.match(read(folder, dayLog), /Cannot deliver <text withheld> before erasing/);
				assert.match(read(folder, dayLog), /inject\(\): bc=3 text=<text withheld>$/m);
				assert(fs.existsSync(reportFile(folder, LOG_FILES.bootstrap)));
				assert(
					!fs.existsSync(reportFile(folder, `${LOG_FILES.main}2000-01-01${LOG_FILES.extension}`))
				);
				assert.match(read(folder, 'digest_field_checks.txt'), /check=network verdict=pass/);
				// The macOS marks, the verdict word kept after each, and one summary.
				const marked = read(folder, 'field_checks.txt');
				for (const line of [
					'✅ field check network: pass',
					'❌ field check composer: fail',
					'⏭️ field check layout_probe: skip',
					'⌨️ field check typing_probe: needs_typing',
					'⚠️ field check odd_probe: partial'
				]) {
					assert.ok(marked.includes(`  ${line}\n`), `field_checks.txt names ${line}`);
					assert.ok(
						result.stdout.includes(`[field-report]   ${line}`),
						`the terminal shows ${line}`
					);
				}
				const summary =
					'Field check summary: ✅ 1 pass, ❌ 1 fail, ⏭️ 1 skip, ⌨️ 1 needs_typing, ⚠️ 1 other.';
				assert.ok(marked.endsWith(`${summary}\n`), 'field_checks.txt ends with the summary');
				assert.ok(
					result.stdout.includes(`[field-report] ${summary}`),
					'the terminal shows the summary'
				);
				assert.match(read(folder, 'digest_boot.txt'), /Boot complete in 812 ms/);
				assert.match(read(folder, 'digest_errors.txt'), /\[WARNING\] \[Fixture\]/);
				// The collector's own checks, in the grammar the analyser marks.
				assert.match(steps, /^collector_checks\s+exit=0$/m);
				const own = read(folder, 'collector_checks.txt');
				for (const id of ['input_access', 'luajit_runtime', 'daemon_unit'])
					assert.match(
						own,
						new RegExp(`^check=${id} verdict=(pass|fail|skip) codes=[a-z0-9_,]+$`, 'm')
					);
				assert.match(own, /^check=daemon_unit verdict=fail codes=enabled_systemctl_fixture/m);
				// No daemon runs in the fixture: the field run says so and the rest goes on.
				assert.match(read(folder, 'field_run.txt'), /^field_run=(no_daemon|unresolved)$/m);
				assert.match(steps, /^field_run\s+exit=[01]$/m);
				// The analysis reads the scrubbed copy and marks every verdict.
				assert.match(steps, /^analysis\s+exit=0$/m);
				const analysis = JSON.parse(read(folder, 'analysis.json'));
				assert.equal(analysis.performance.find((row) => row.metric === 'boot.total').max, 812);
				assert.equal(analysis.errors.find((group) => group.module === 'injector').count, 1);
				assert.doesNotMatch(read(folder, 'analysis.md'), /TYPEDCANARY/);
				assert.match(result.stdout, /✅ check network: pass/);
				assert.match(result.stdout, /❌ check daemon_unit: fail/);
				assert.match(result.stdout, /Check verdicts summary: ✅ \d+ pass, ❌ \d+ fail, /);
				// The machine facts, the timing and the live progress (2026-11-17).
				for (const name of [
					'instances_start',
					'remappers',
					'permissions',
					'environment',
					'service_state',
					'app_folders',
					'instances_before_run',
					'instances_end',
					'idle_cpu'
				])
					assert.match(steps, new RegExp(`^${name}\\s+exit=\\d+$`, 'm'), `step ${name}`);
				assert.match(steps, /^facts\s+exit=0$/m);
				assert.match(result.stdout, /^\[field-report\] ▶ step 1\/\d+ versions$/m, 'step k/N');
				assert.match(result.stdout, /^\[field-report\] {3}✅ versions \(\d+ s\)$/m);
				assert.match(
					result.stdout,
					/^\[field-report\] {3}\.\.\. idle_cpu still running \(\d+ s\)/m,
					'heartbeat'
				);
				assert.match(result.stdout, /waiting for you: keep your hands off the keyboard/);
				assert.match(read(folder, 'instances_start.txt'), /^fact\tsample\tphase=start\tt=\d+$/m);
				assert.match(
					read(folder, 'permissions.txt'),
					/^fact\tpermission\tname=uinput_write\tstate=(granted|denied)\t/m
				);
				const env = JSON.parse(read(folder, 'env.json'));
				assert.equal(env.os, 'linux');
				assert(env.environment.arch, 'the environment facts reach env.json');
				assert.match(read(folder, 'timeline.txt'), /^## Slowest steps$/m);
				assert.match(read(folder, 'step_times.tsv'), /^versions\tcollector\t\d+\t\d+\t\d+\t30$/m);
				assert.match(read(folder, 'step_times.tsv'), /^field_run\tphase\t/m);
				assert.match(read(folder, 'analysis.md'), /^## Slowest steps$/m);
				const layout = read(folder, 'keyboard_layout.txt');
				assert.match(layout, /VC Keymap: fr in ~\/keymaps for <user>/);
				assert(!layout.includes(paths.home), 'the home folder is masked');
				const committed = git(paths.clone, 'show', '--name-only', '--format=', 'HEAD').split('\n');
				assert(
					committed.every((file) => file.startsWith(`${names.folder}/`)),
					committed.join(', ')
				);
				assert(
					committed.some((file) => file.endsWith(`/${dayLog}`)),
					'the ignored log is committed'
				);
				for (const name of ['analysis.md', 'analysis.json'])
					assert(
						committed.some((file) => file.endsWith(`/${name}`)),
						`${name} is committed`
					);
				assert.match(
					git(paths.clone, 'log', '-1', '--format=%s'),
					/^docs\(field\): Linux field report .* on dev$/
				);
				assert.equal(
					git(paths.origin, 'rev-parse', expected),
					git(paths.clone, 'rev-parse', 'HEAD'),
					'the field branch is pushed'
				);
				assert.equal(git(paths.clone, 'status', '--porcelain', '--untracked-files=no'), '');
			}
		);

		check(
			'on its field branch a later run keeps the recorded base and brings its new commit from origin',
			async () => {
				const paths = fixture('recorded-base', { start: 'feature/x' });
				const first = await runCollector(paths);
				assert.equal(first.status, 0, `${first.stdout}\n${first.stderr}`);
				const expected = `${names.branch_prefix}linux-${today()}-feature-x`;
				assert.equal(git(paths.clone, 'branch', '--show-current'), expected);
				// Someone pushes to the base meanwhile.
				const other = path.join(paths.base, 'other');
				git(paths.base, 'clone', '-q', '--branch', 'feature/x', `file://${paths.origin}`, other);
				fs.writeFileSync(path.join(other, 'later.txt'), 'later\n');
				// The new commit also changes the collector: the run must use it.
				const script = path.join(other, SCRIPT);
				const source = fs.readFileSync(script, 'utf8');
				const anchor = '\nfield_report_open_folder linux\n';
				assert(source.includes(anchor), 'the collector opens its folder after the update');
				fs.writeFileSync(
					script,
					source.replace(anchor, `${anchor}log "fixture: updated collector"\n`)
				);
				git(other, 'add', 'later.txt', SCRIPT);
				git(other, 'commit', '-q', '-m', 'later');
				git(other, 'push', '-q', 'origin', 'feature/x');
				// A report folder is named to the second: a run in the same one is refused.
				await new Promise((resolve) => setTimeout(resolve, 1100));
				const second = await runCollector(paths);
				assert.equal(second.status, 0, `${second.stdout}\n${second.stderr}`);
				assert.equal(
					git(paths.clone, 'branch', '--show-current'),
					expected,
					'the branch is reused'
				);
				assert(
					fs.existsSync(path.join(paths.clone, 'later.txt')),
					"the base's new commit is merged"
				);
				assert.match(second.stdout, /updated: running the updated collector/);
				assert.match(second.stdout, /fixture: updated collector/, 'the updated collector ran');
				const folders = reportFolders(paths);
				assert.equal(folders.length, 2);
				assert.match(
					read(folders[1], 'base.txt'),
					new RegExp(`^field_branch: ${expected}\nbase: feature/x\n`)
				);
			}
		);

		check('a base that is not on origin is not updated and still reports', async () => {
			const paths = fixture('local-base', { start: 'local/only', localOnly: true });
			const result = await runCollector(paths);
			assert.equal(result.status, 0, `${result.stdout}\n${result.stderr}`);
			assert.match(result.stdout, /local\/only is not a branch on origin/);
			const folders = reportFolders(paths);
			assert.equal(folders.length, 1);
			assert.match(read(folders[0], 'base.txt'), /\nbase: local\/only\n/);
		});

		check('Ctrl-C during a step still commits the evidence, marked interrupted', async () => {
			const paths = fixture('interrupted', { hang: true });
			const result = await runCollector(paths, {
				onStart: (child) => {
					const poll = setInterval(() => {
						if (!fs.existsSync(paths.marker)) return;
						clearInterval(poll);
						// The terminal sends Ctrl-C to the whole foreground group
						process.kill(-child.pid, 'SIGINT');
					}, 100);
					child.on('close', () => clearInterval(poll));
				}
			});
			assert.equal(result.status, 130, `${result.stdout}\n${result.stderr}`);
			const folders = reportFolders(paths);
			assert.equal(folders.length, 1);
			assert.match(read(folders[0], 'steps.txt'), /^collector\s+interrupted$/m);
			assert(fs.existsSync(reportFile(folders[0], 'base.txt')));
			assert.match(git(paths.clone, 'log', '-1', '--format=%s'), /\(interrupted\)$/);
			const committed = git(paths.clone, 'show', '--name-only', '--format=', 'HEAD');
			assert.match(committed, new RegExp(`${LOG_FILES.main}\\d{4}-\\d{2}-\\d{2}\\.log`));
			assert.equal(git(paths.clone, 'status', '--porcelain', '--untracked-files=no'), '');
		});

		check('tracked changes are stashed and the clone reset before the run', async () => {
			const paths = fixture('dirty');
			fs.appendFileSync(path.join(paths.clone, '.gitignore'), '# edit\n');
			const result = await runCollector(paths);
			assert.doesNotMatch(result.stderr, /could not be stashed/);
			assert.match(result.stdout, /Tracked changes found/);
			assert.match(git(paths.clone, 'stash', 'list'), /field-report auto-stash/);
			assert.doesNotMatch(
				fs.readFileSync(path.join(paths.clone, '.gitignore'), 'utf8'),
				/# edit\n$/
			);
		});

		check('without --push the report is only saved and git is left alone', async () => {
			const paths = fixture('local-default');
			// A tracked edit stays: a local run never stashes or resets the clone.
			fs.appendFileSync(path.join(paths.clone, '.gitignore'), '# edit\n');
			const headBefore = git(paths.clone, 'rev-parse', 'HEAD');
			const result = await runCollector(paths, { push: false });
			assert.equal(result.status, 0, `${result.stdout}\n${result.stderr}`);
			assert.equal(git(paths.clone, 'branch', '--show-current'), 'dev', 'no field branch');
			assert.equal(git(paths.clone, 'rev-parse', 'HEAD'), headBefore, 'nothing committed');
			assert.equal(git(paths.clone, 'stash', 'list'), '', 'nothing stashed');
			assert.match(fs.readFileSync(path.join(paths.clone, '.gitignore'), 'utf8'), /# edit\n$/);
			assert.equal(
				git(paths.clone, 'ls-remote', '--heads', 'origin', 'field/*'),
				'',
				'nothing pushed'
			);
			const folders = reportFolders(paths);
			assert.equal(folders.length, 1);
			assert.match(read(folders[0], 'base.txt'), /^field_branch: dev\nbase: dev\ncommit: \w+\n$/);
			assert.match(result.stdout, /Saved locally in .*: nothing was committed or pushed\./);
			assert.match(result.stdout, /Attach that folder .* to an issue/);
		});
	},
	() => fs.rmSync(scratch, { recursive: true, force: true })
);
