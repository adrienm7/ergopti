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
 * 2. Everything a step prints goes to the job's log, under the step's name.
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

/** What a step needs that this host may lack: its trace in the script, a probe and the reason. */
const HOST_NEEDS = [
	{
		trace: /\/dev\/uinput|modprobe uinput/,
		isHere: () => fs.existsSync('/dev/uinput'),
		reason: 'the kernel of this host has no uinput module'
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
	const { job, folder, log } = task;
	const workspace = path.join(folder, 'work');
	const temporary = path.join(folder, 'temp');
	const channel = path.join(folder, 'channel');
	for (const made of [workspace, temporary, channel]) {
		fs.mkdirSync(made, { recursive: true });
		fs.chmodSync(made, 0o777);
	}
	const say = (line) => fs.writeSync(log, `${line}\n`);
	const github = { ...task.contexts.github, workspace, action_path: '' };
	const contexts = {
		...task.contexts,
		github,
		runner: { os: 'Linux', arch: 'X64', temp: temporary, tool_cache: TOOLS, name: 'ci-local' },
		steps: {},
		job: { status: RESULT.passed }
	};
	const functionsWith = (hasFailed) => ({
		always: () => true,
		cancelled: () => false,
		failure: () => hasFailed(),
		success: () => !hasFailed(),
		hashfiles: (...patterns) => hashFiles(workspace, patterns)
	});
	const state = { failed: [], notHere: [] };
	const functions = functionsWith(() => state.failed.length > 0);
	contexts.env = interpolate(task.workflowEnv, contexts, functions);
	Object.assign(contexts.env, interpolate(job.env ?? {}, contexts, functions));
	const wanted = interpolate(job.container ?? null, contexts, functions) || null;
	const image = wanted && typeof wanted === 'object' ? wanted.image : wanted;
	const box = openBox({ container: image || null });
	const deadline =
		Date.now() +
		Number(interpolate(job['timeout-minutes'] ?? DEFAULT_MINUTES, contexts, functions)) * MINUTE_MS;
	const shared = {
		path: box.path.split(':'),
		env: {
			CI: 'true',
			GITHUB_ACTIONS: 'true',
			GITHUB_WORKSPACE: workspace,
			HOME: box.home,
			LANG: 'C.UTF-8',
			LOGNAME: box.user,
			USER: box.user,
			RUNNER_ARCH: contexts.runner.arch,
			RUNNER_OS: contexts.runner.os,
			RUNNER_NAME: contexts.runner.name,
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
		}
	};

	/** Runs one list of steps: the job's, or those of a local action. */
	async function runSteps(steps, scope, prefix) {
		for (const [index, step] of steps.entries()) {
			const record = { outputs: {}, outcome: RESULT.left, conclusion: RESULT.left };
			const before = scope.contexts.env;
			const label = `${prefix}${textOf(
				interpolate(step.name ?? step.uses ?? step.id ?? `step ${index + 1}`, scope.contexts, {
					...functions
				})
			)}`;
			if (step.id) scope.contexts.steps[step.id] = record;
			const env = { ...before, ...interpolate(step.env ?? {}, scope.contexts, functions) };
			scope.contexts.env = env;
			let isRun = false;
			let status = 0;
			try {
				isRun = holds(step.if, scope.contexts, functions);
				if (isRun) {
					say(`\n##[group] ${label}`);
					status = await runStep(step, scope, env, record, label);
				}
			} catch (error) {
				isRun = true;
				status = 1;
				say(`ci:local: ${error.message}`);
			} finally {
				// What the step wrote to GITHUB_ENV stays, its own `env` does not.
				scope.contexts.env = { ...before, ...scope.added };
			}
			if (!isRun || status === null) continue;
			record.outcome = status === 0 ? RESULT.passed : RESULT.failed;
			const isExcused = textOf(
				interpolate(step['continue-on-error'] ?? false, scope.contexts, functions)
			);
			record.conclusion = isExcused === 'true' ? RESULT.passed : record.outcome;
			if (status !== 0) say(`##[error] ${label}: exit ${status}`);
			if (record.conclusion === RESULT.failed) {
				state.failed.push(label);
				contexts.job.status = RESULT.failed;
			}
		}
	}

	/** Runs one step; null when this host cannot. */
	async function runStep(step, scope, env, record, label) {
		const files = Object.fromEntries(
			['env', 'path', 'output', 'step_summary', 'state'].map((name) => {
				const file = path.join(channel, name);
				// Emptied, not removed: a root step and a runner step both append to it.
				fs.writeFileSync(file, '', { flag: 'w' });
				fs.chmodSync(file, 0o666);
				return [name, file];
			})
		);
		const variables = () => ({
			...shared.env,
			...Object.fromEntries(Object.entries(env).map(([name, value]) => [name, textOf(value)])),
			PATH: shared.path.join(':'),
			GITHUB_ACTION_PATH: scope.contexts.github.action_path,
			...Object.fromEntries(
				Object.entries(files).map(([name, file]) => [`GITHUB_${name.toUpperCase()}`, file])
			)
		});
		const minutes = Number(
			interpolate(step['timeout-minutes'] ?? DEFAULT_MINUTES, scope.contexts, functions)
		);
		const run = async (command, cwd = workspace, as = undefined) => {
			const timeoutMs = Math.min(minutes * MINUTE_MS, deadline - Date.now());
			if (timeoutMs <= 0) throw new Error('the job is over its time limit');
			const { status, isLate } = await box.exec(command, {
				as,
				cwd,
				env: variables(),
				log,
				timeoutMs
			});
			if (isLate) throw new Error(`stopped at its time limit`);
			return status;
		};
		let status;
		if (step.run !== undefined) {
			const script = textOf(interpolate(step.run, scope.contexts, functions));
			const reason = reasonNotHere(script);
			if (reason) {
				state.notHere.push({ step: label, reason });
				say(`Not run here: ${reason}`);
				return null;
			}
			const shell = SHELLS[step.shell];
			if (!shell) throw new Error(`ci:local does not know the shell ${step.shell}`);
			const file = path.join(channel, 'script.sh');
			fs.writeFileSync(file, script);
			const cwd = path.resolve(
				workspace,
				textOf(interpolate(step['working-directory'] ?? '.', scope.contexts, functions))
			);
			status = await run([...shell, file], cwd);
		} else if (step.uses.startsWith('./')) {
			status = await runLocalAction(step, scope, record, label);
		} else {
			const input = interpolate(step.with ?? {}, scope.contexts, functions);
			const place = {
				...shared,
				contexts: scope.contexts,
				folder,
				home: box.home,
				user: box.user,
				run,
				asRoot: (command) => run(command, workspace, 'root'),
				say,
				shelf: task.shelf,
				store: task.store,
				owner: task.owner,
				workspace,
				onHost: (inJob) => {
					if (inJob.startsWith(`${folder}/`)) return fs.existsSync(inJob) ? inJob : null;
					const copy = path.join(fs.mkdtempSync(path.join(folder, 'copied-')), 'out');
					return box.copyOut(inJob, copy) ? copy : null;
				}
			};
			status = await actionFor(step.uses)(place, input, record);
		}
		Object.assign(record.outputs, assignmentsOf(fs.readFileSync(files.output, 'utf8')));
		const added = assignmentsOf(fs.readFileSync(files.env, 'utf8'));
		Object.assign(scope.added, added);
		Object.assign(shared.env, added);
		shared.path.unshift(
			...fs.readFileSync(files.path, 'utf8').split('\n').filter(Boolean).reverse()
		);
		const summary = fs.readFileSync(files.step_summary, 'utf8');
		if (summary) say(`##[summary]\n${summary}`);
		return status;
	}

	/** Runs the steps of an action of this repository, with its own inputs and step results. */
	async function runLocalAction(step, scope, record, label) {
		const at = path.join(workspace, step.uses);
		const action = YAML.parse(fs.readFileSync(path.join(at, 'action.yml'), 'utf8'));
		if (action.runs.using !== 'composite') throw new Error(`${step.uses} is not composite`);
		const given = interpolate(step.with ?? {}, scope.contexts, functions);
		const inputs = Object.fromEntries(
			Object.entries(action.inputs ?? {}).map(([name, { default: value }]) => [
				name,
				textOf(given[name] ?? interpolate(value ?? '', scope.contexts, functions))
			])
		);
		const inner = {
			added: scope.added,
			contexts: {
				...scope.contexts,
				github: { ...github, action_path: at },
				inputs,
				steps: {}
			}
		};
		const failedBefore = state.failed.length;
		await runSteps(action.runs.steps, inner, `${label} › `);
		for (const [name, { value }] of Object.entries(action.outputs ?? {}))
			record.outputs[name] = textOf(interpolate(value, inner.contexts, functions));
		const failed = state.failed.splice(failedBefore);
		if (failed.length > 0) say(`Red in the action: ${failed.join(', ')}`);
		return failed.length > 0 ? 1 : 0;
	}

	try {
		await runSteps(job.steps, { contexts, added: {} }, '');
	} finally {
		box.stop();
	}
	const outputs = Object.fromEntries(
		Object.entries(job.outputs ?? {}).map(([name, value]) => [
			name,
			textOf(interpolate(value, contexts, functions))
		])
	);
	return {
		result: state.failed.length > 0 ? RESULT.failed : RESULT.passed,
		outputs,
		notHere: state.notHere,
		failed: state.failed
	};
}

module.exports = { assignmentsOf, reasonNotHere, runJob };
