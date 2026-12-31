// tools/ci/local/run-job.cjs

/**
 * ==============================================================================
 * MODULE: Steps Of A CI Job
 * DESCRIPTION:
 * Runs the steps of one job of the workflows in its container, in order, with
 * what GitHub gives them: contexts, the files that carry environment, PATH and
 * outputs from step to step, conditions, limits and results.
 *
 * FEATURES & RATIONALE:
 * 1. A step this host cannot run is recorded with its reason and the later ones
 *    go on. The job is then "partial", which nothing reports as green.
 * 2. A red check does not hide the checks after it: GitHub leaves them out, and each
 *    then waits for its own push. What prepares them still runs, and stops the job when
 *    it is red itself; nothing is uploaded or published after a red check.
 * 3. Everything a step prints goes to the job's log, under the step's name.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { createHash } = require('node:crypto');
const YAML = require('yaml');
const { gitPaths } = require('../../lib/host/git-paths.cjs');
const { holds, interpolate, textOf } = require('./expressions.cjs');
const { TOOLS, actionFor } = require('./actions.cjs');

/** How GitHub starts each shell: with its script as the last word. */
const SHELLS = {
	undefined: ['bash', '-e'],
	bash: ['bash', '--noprofile', '--norc', '-eo', 'pipefail'],
	sh: ['sh', '-e'],
	python: ['python']
};
/** A job without a limit of its own stops after six hours. */
const DEFAULT_MINUTES = 360;
const MINUTE_MS = 60 * 1000;
const RESULT = { passed: 'success', failed: 'failure', left: 'skipped' };

/** The kernel Guidepup's manifest (screenReaders, orca, platformVersion) asks for. */
const GUIDEPUP_ORCA_KERNEL = 7;

/** Read and write for the users who neither own a file nor belong to its group. */
const OTHERS_READ_WRITE = fs.constants.S_IROTH | fs.constants.S_IWOTH;

/** Whether a device is here and every user may read and write it. */
function isOpenToAll(device) {
	return (
		fs.existsSync(device) && (fs.statSync(device).mode & OTHERS_READ_WRITE) === OTHERS_READ_WRITE
	);
}

/** How GitHub begins every token it makes. */
const GITHUB_TOKEN_SHAPE = /^(?:gh[a-z]|github_pat)_/;

/** What a step needs that this host may lack: its trace in the script, a probe and the reason. */
const HOST_NEEDS = [
	{
		trace: /\/dev\/uinput|modprobe uinput|run_uinput_roundtrip\.lua|run_grab_race\.lua/,
		isHere: () => fs.existsSync('/dev/uinput'),
		reason: 'the kernel of this host has no uinput module'
	},
	{
		trace: /run_llm_ipv6_endpoints\.py|run_http_literal_url_receipts\.lua/,
		isHere: () => fs.existsSync('/proc/net/if_inet6'),
		reason: 'the kernel of this host has no IPv6'
	},
	{
		// A host may hold a word its own proxy replaces: GitHub refuses it from a container.
		trace: /run_changelog_live\.lua|run_updater_live\.sh|linux_update_proof\.py/,
		isHere: () => GITHUB_TOKEN_SHAPE.test(process.env.GH_TOKEN ?? ''),
		reason: 'GitHub answers it only with a token, and GH_TOKEN holds none'
	},
	{
		trace: /guidepup install orca|--reader=orca/,
		isHere: () => Number.parseInt(os.release(), 10) >= GUIDEPUP_ORCA_KERNEL,
		reason: `Guidepup's Orca is only made for Linux ${GUIDEPUP_ORCA_KERNEL}`
	},
	{
		// Its container inherits the mode of the device, and an AppImage is mounted by a plain user.
		trace: /appimage-oldest-lts\.sh smoke/,
		isHere: () => isOpenToAll('/dev/fuse'),
		reason: 'an AppImage cannot be mounted: /dev/fuse of this host is not open to every user'
	}
];

/** Whether a step only runs one check of the repository: no other step needs what it leaves. */
function isCheck({ run, id }) {
	return id === undefined && /^npm run test:[^\n&;|<>]+$/.test(run?.trim() ?? '');
}

/** The reason a script cannot run on this host, or null. */
function reasonNotHere(script) {
	return HOST_NEEDS.find(({ trace, isHere }) => trace.test(script) && !isHere())?.reason ?? null;
}

/**
 * The names and values of a file a step appended to: NAME=value, or NAME<<END lines.
 * @param {string} text
 * @returns {Record<string, string>}
 */
function assignmentsOf(text) {
	const found = {};
	const lines = text.split('\n');
	for (let index = 0; index < lines.length; index++) {
		const line = lines[index].replace(/\r$/, '');
		if (line === '') continue;
		const block = /^([^=]+?)<<(.+)$/.exec(line);
		if (block) {
			const end = lines.indexOf(block[2], index + 1);
			if (end === -1) throw new Error(`No end ${block[2]} for ${block[1]}.`);
			found[block[1]] = lines.slice(index + 1, end).join('\n');
			index = end;
			continue;
		}
		const at = line.indexOf('=');
		if (at < 1) throw new Error(`Invalid format '${line}'`);
		found[line.slice(0, at)] = line.slice(at + 1);
	}
	return found;
}

/** GitHub's hashFiles: the hash of the hashes of the tracked files that match. */
function hashFiles(workspace, patterns) {
	const files = gitPaths(workspace, ['ls-files', '-z']).filter((file) =>
		patterns.some((pattern) => path.matchesGlob(file, pattern))
	);
	if (files.length === 0) return '';
	const all = createHash('sha256');
	for (const file of files.sort())
		all.update(
			createHash('sha256')
				.update(fs.readFileSync(path.join(workspace, file)))
				.digest()
		);
	return all.digest('hex');
}

/** The folders of a job on this host, each open to every account of its container. */
function foldersOf(folder) {
	const made = {
		workspace: path.join(folder, 'work'),
		temporary: path.join(folder, 'temp'),
		channel: path.join(folder, 'channel')
	};
	for (const each of Object.values(made)) {
		fs.mkdirSync(each, { recursive: true });
		fs.chmodSync(each, 0o777);
	}
	return made;
}

/** The variables GitHub gives every step. */
function hostedVariables({ workspace, temporary }, { github, runner }, box) {
	return {
		CI: 'true',
		GITHUB_ACTIONS: 'true',
		GITHUB_WORKSPACE: workspace,
		HOME: box.home,
		LANG: 'C.UTF-8',
		LOGNAME: box.user,
		USER: box.user,
		...(box.runtime && { XDG_RUNTIME_DIR: box.runtime }),
		RUNNER_ARCH: runner.arch,
		RUNNER_OS: runner.os,
		RUNNER_NAME: runner.name,
		RUNNER_ENVIRONMENT: 'github-hosted',
		RUNNER_TEMP: temporary,
		RUNNER_TOOL_CACHE: TOOLS,
		// A container a step starts mounts these folders by path.
		TMPDIR: temporary,
		...Object.fromEntries(
			Object.entries(github)
				.filter(([name, value]) => typeof value !== 'object' && name !== 'token')
				.map(([name, value]) => [`GITHUB_${name.toUpperCase()}`, textOf(value)])
		)
	};
}

/** The files a step writes to, by the name of the variable that gives each: emptied before it. */
function openChannel(channel) {
	return Object.fromEntries(
		['env', 'path', 'output', 'step_summary', 'state'].map((name) => {
			const file = path.join(channel, name);
			// Emptied, not removed: a root step and a runner step both append to it.
			fs.writeFileSync(file, '', { flag: 'w' });
			fs.chmodSync(file, 0o666);
			return [name, file];
		})
	);
}

/** A job while its steps run: what they share, and what became of them. */
class JobRun {
	constructor(task, openBox) {
		const { job, folder } = task;
		this.task = task;
		this.folders = foldersOf(folder);
		this.failed = [];
		// Whether a step that is no check failed: nothing runs after it unasked.
		this.isStopped = false;
		this.notHere = [];
		const { workspace, temporary } = this.folders;
		const github = { ...task.contexts.github, workspace, action_path: '' };
		const runner = { os: 'Linux', arch: 'X64', temp: temporary, tool_cache: TOOLS };
		this.contexts = {
			...task.contexts,
			github,
			runner: { ...runner, name: 'ci-local' },
			steps: {},
			job: { status: RESULT.passed }
		};
		this.functions = {
			always: () => true,
			cancelled: () => false,
			failure: () => this.failed.length > 0,
			success: () => this.failed.length === 0,
			hashfiles: (...patterns) => hashFiles(workspace, patterns)
		};
		this.contexts.env = this.read(task.workflowEnv);
		Object.assign(this.contexts.env, this.read(job.env ?? {}));
		const asked = this.read(job.container ?? null) || null;
		this.box = openBox({ container: asked?.image ?? asked });
		this.deadline = Date.now() + this.minutesOf(job) * MINUTE_MS;
		this.shared = {
			path: this.box.path.split(':'),
			env: hostedVariables(this.folders, this.contexts, this.box)
		};
	}

	say(line) {
		fs.writeSync(this.task.log, `${line}\n`);
	}

	/** A value of the workflow with its expressions replaced. */
	read(value, contexts = this.contexts) {
		return interpolate(value, contexts, this.functions);
	}

	/** The time limit of a job or a step. */
	minutesOf({ 'timeout-minutes': limit = DEFAULT_MINUTES }, contexts = this.contexts) {
		return Number(this.read(limit, contexts));
	}

	/** Runs one list of steps: the job's, or those of a local action. */
	async runSteps(steps, scope, prefix) {
		for (const [index, step] of steps.entries()) {
			const named = step.name ?? step.uses ?? step.id ?? `step ${index + 1}`;
			const label = `${prefix}${textOf(this.read(named, scope.contexts))}`;
			const record = { outputs: {}, outcome: RESULT.left, conclusion: RESULT.left };
			if (step.id) scope.contexts.steps[step.id] = record;
			const status = await this.tryStep(step, scope, record, label);
			if (status !== null) this.conclude(step, scope, record, label, status);
		}
	}

	/** The exit code of a step; null when its condition or this host leaves it out. */
	async tryStep(step, scope, record, label) {
		const before = scope.contexts.env;
		const env = { ...before, ...this.read(step.env ?? {}, scope.contexts) };
		scope.contexts.env = env;
		try {
			const functions =
				step.run !== undefined && !this.isStopped
					? { ...this.functions, success: () => true }
					: this.functions;
			if (!holds(step.if, scope.contexts, functions)) return null;
			this.say(`\n##[group] ${label}`);
			return await this.runStep(step, scope, env, record, label);
		} catch (error) {
			this.say(`ci:local: ${error.message}`);
			return 1;
		} finally {
			// What the step wrote to GITHUB_ENV stays, its own `env` does not.
			scope.contexts.env = { ...before, ...scope.added };
		}
	}

	/** Records how a step ended. */
	conclude(step, scope, record, label, status) {
		record.outcome = status === 0 ? RESULT.passed : RESULT.failed;
		const isExcused = textOf(this.read(step['continue-on-error'] ?? false, scope.contexts));
		record.conclusion = isExcused === 'true' ? RESULT.passed : record.outcome;
		if (status !== 0) this.say(`##[error] ${label}: exit ${status}`);
		if (record.conclusion !== RESULT.failed) return;
		this.failed.push(label);
		this.isStopped ||= !isCheck(step);
		this.contexts.job.status = RESULT.failed;
	}

	/** Runs one step; null when this host cannot. */
	async runStep(step, scope, env, record, label) {
		const script = step.run === undefined ? null : textOf(this.read(step.run, scope.contexts));
		const reason = script === null ? null : reasonNotHere(script);
		if (reason) {
			this.notHere.push({ step: label, reason });
			this.say(`Not run here: ${reason}`);
			return null;
		}
		const files = openChannel(this.folders.channel);
		const run = this.runnerOf(step, scope, env, files);
		let status;
		if (script !== null) status = await this.runScript(step, scope, script, run);
		else if (step.uses.startsWith('./'))
			status = await this.runLocalAction(step, scope, record, label);
		else status = await this.runAction(step, scope, record, run);
		this.keepWritten(files, scope, record);
		return status;
	}

	/** What runs a command of a step, with its variables and within its time. */
	runnerOf(step, scope, env, files) {
		const { workspace } = this.folders;
		const variables = () => ({
			...this.shared.env,
			...Object.fromEntries(Object.entries(env).map(([name, value]) => [name, textOf(value)])),
			PATH: this.shared.path.join(':'),
			GITHUB_ACTION_PATH: scope.contexts.github.action_path,
			...Object.fromEntries(
				Object.entries(files).map(([name, file]) => [`GITHUB_${name.toUpperCase()}`, file])
			)
		});
		const limit = this.minutesOf(step, scope.contexts) * MINUTE_MS;
		return async (command, cwd = workspace, as = undefined) => {
			const timeoutMs = Math.min(limit, this.deadline - Date.now());
			if (timeoutMs <= 0) throw new Error('the job is over its time limit');
			const how = { as, cwd, env: variables(), log: this.task.log, timeoutMs };
			const { status, isLate } = await this.box.exec(command, how);
			if (isLate) throw new Error(`stopped at its time limit`);
			return status;
		};
	}

	runScript(step, scope, script, run) {
		const shell = SHELLS[step.shell];
		if (!shell) throw new Error(`ci:local does not know the shell ${step.shell}`);
		const file = path.join(this.folders.channel, 'script.sh');
		fs.writeFileSync(file, script);
		const folder = textOf(this.read(step['working-directory'] ?? '.', scope.contexts));
		return run([...shell, file], path.resolve(this.folders.workspace, folder));
	}

	/** Does what a published action does. */
	runAction(step, scope, record, run) {
		const { folder, shelf, store, owner } = this.task;
		const { workspace } = this.folders;
		const place = {
			...this.shared,
			...{ contexts: scope.contexts, folder, shelf, store, owner, workspace, run },
			home: this.box.home,
			user: this.box.user,
			isPartial: this.notHere.length > 0,
			asRoot: (command) => run(command, workspace, 'root'),
			say: (line) => this.say(line),
			onHost: (inJob) => {
				if (inJob.startsWith(`${folder}/`)) return fs.existsSync(inJob) ? inJob : null;
				const copy = path.join(fs.mkdtempSync(path.join(folder, 'copied-')), 'out');
				return this.box.copyOut(inJob, copy) ? copy : null;
			}
		};
		return actionFor(step.uses)(place, this.read(step.with ?? {}, scope.contexts), record);
	}

	/** Takes what a step wrote for the next ones. */
	keepWritten(files, scope, record) {
		const written = (name) => fs.readFileSync(files[name], 'utf8');
		Object.assign(record.outputs, assignmentsOf(written('output')));
		const added = assignmentsOf(written('env'));
		Object.assign(scope.added, added);
		Object.assign(this.shared.env, added);
		this.shared.path.unshift(...written('path').split('\n').filter(Boolean).reverse());
		const summary = written('step_summary');
		if (summary) this.say(`##[summary]\n${summary}`);
	}

	/** Runs the steps of an action of this repository, with its own inputs and step results. */
	async runLocalAction(step, scope, record, label) {
		const at = path.join(this.folders.workspace, step.uses);
		const action = YAML.parse(fs.readFileSync(path.join(at, 'action.yml'), 'utf8'));
		if (action.runs.using !== 'composite') throw new Error(`${step.uses} is not composite`);
		const given = this.read(step.with ?? {}, scope.contexts);
		const inputs = Object.fromEntries(
			Object.entries(action.inputs ?? {}).map(([name, { default: value }]) => [
				name,
				textOf(given[name] ?? this.read(value ?? '', scope.contexts))
			])
		);
		const github = { ...this.contexts.github, action_path: at };
		const contexts = { ...scope.contexts, github, inputs, steps: {} };
		const failedBefore = this.failed.length;
		await this.runSteps(action.runs.steps, { added: scope.added, contexts }, `${label} › `);
		for (const [name, { value }] of Object.entries(action.outputs ?? {}))
			record.outputs[name] = textOf(this.read(value, contexts));
		const failed = this.failed.splice(failedBefore);
		if (failed.length > 0) this.say(`Red in the action: ${failed.join(', ')}`);
		return failed.length > 0 ? 1 : 0;
	}
}

/**
 * Runs a job.
 * @param {object} task
 * @param {object} task.job The job as its workflow writes it.
 * @param {Record<string, any>} task.contexts github, needs, matrix, strategy, inputs, secrets, vars.
 * @param {Record<string, string>} task.workflowEnv The environment of its workflow.
 * @param {string} task.folder The job's folder on this host.
 * @param {string} task.store The artifacts of the run.
 * @param {string} task.owner The name its artifacts are stored under.
 * @param {string} task.shelf The languages of this host.
 * @param {number} task.log The open log.
 * @param {(settings: {container: string|null}) => object} openBox Starts its container.
 * @returns {Promise<{result: string, outputs: Record<string, string>, notHere: {step: string, reason: string}[], failed: string[]}>}
 */
async function runJob(task, openBox) {
	const run = new JobRun(task, openBox);
	const { failed, notHere, contexts } = run;
	try {
		await run.runSteps(task.job.steps, { contexts, added: {} }, '');
	} finally {
		run.box.stop();
	}
	const outputs = Object.fromEntries(
		Object.entries(task.job.outputs ?? {}).map(([name, value]) => [name, textOf(run.read(value))])
	);
	return { result: failed.length > 0 ? RESULT.failed : RESULT.passed, outputs, notHere, failed };
}

module.exports = { assignmentsOf, runJob };
