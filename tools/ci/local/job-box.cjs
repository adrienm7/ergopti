// tools/ci/local/job-box.cjs

/**
 * ==============================================================================
 * MODULE: Job Container
 * DESCRIPTION:
 * The container one CI job runs in on this host: the hosted Ubuntu runner as
 * runner-image/ubuntu.dockerfile rebuilds it, or the image the job itself asks for.
 *
 * FEATURES & RATIONALE:
 * 1. The job's folder is mounted under the path it has on this host. A step that
 *    starts a container of its own mounts its files by path, and the Docker
 *    server resolves that path here.
 * 2. A host whose network checks certificates against its own authority
 *    (NODE_EXTRA_CA_CERTS, what a company proxy sets) hands that authority to the
 *    job and, through a `docker` command of its own, to the containers a step starts.
 * 3. Every container carries a label with the run, so an interrupted run leaves
 *    nothing it cannot find again.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawn, spawnSync } = require('node:child_process');
const { bashExecutable } = require('../../lib/host/git-bash.cjs');

/** The Ubuntu release behind each label of a hosted runner. */
const UBUNTU = Object.freeze({
	'ubuntu-latest': '26.04',
	'ubuntu-26.04': '26.04',
	'ubuntu-24.04': '24.04',
	'ubuntu-22.04': '22.04'
});
const IMAGE_FOLDER = path.join(__dirname, 'runner-image');
/** With an extension: the record of what the checks read knows a file by its own. */
const IMAGE_FILE = path.join(IMAGE_FOLDER, 'ubuntu.dockerfile');
const LABEL = 'ergopti-ci-local';
const BUS_FOLDER = '/run/dbus';
const SYSTEM_BUS = 'dbus-daemon --system --fork';
const DOCKER_SOCKET = '/var/run/docker.sock';
/** The account of the hosted runner, for a host that runs ci:local as root. */
const HOSTED_UID = 1001;
const AUTHORITY_FILE = '/etc/ci-local-authority.pem';
/** The `docker` of a job on such a host, and where a step finds it, sudo or not. */
const DOCKER_WITH_AUTHORITY = path.join(__dirname, 'docker-with-authority.sh');
const DOCKER_IN_JOB = '/usr/local/bin/docker';

/**
 * Runs the Docker client and returns what it printed.
 * @param {string[]} args
 * @param {object} [options] spawnSync options.
 * @returns {string}
 */
function docker(args, options = {}) {
	const done = spawnSync('docker', args, {
		encoding: 'utf8',
		maxBuffer: 64 * 1024 * 1024,
		...options
	});
	if (done.error) throw new Error(`docker did not start: ${done.error.message}`);
	if (done.status !== 0)
		throw new Error(`docker ${args[0]} failed (${done.status}): ${done.stderr || done.stdout}`);
	return done.stdout;
}

/** The authority of this host, or null when it uses the public ones. */
function hostAuthority(environment = process.env) {
	const file = environment.NODE_EXTRA_CA_CERTS;
	return file && fs.existsSync(file) ? fs.realpathSync(file) : null;
}

/** An image that also trusts the authority of this host. */
function withAuthority(image, authority) {
	if (!authority) return image;
	const done = spawnSync(bashExecutable(), [DOCKER_WITH_AUTHORITY, 'complete-image', image], {
		encoding: 'utf8',
		env: { ...process.env, CI_LOCAL_AUTHORITY: authority }
	});
	if (done.status !== 0) throw new Error(`The image ${image} took no authority: ${done.stderr}`);
	return done.stdout.trim();
}

/** The account the steps of a hosted job run as: the caller's, so it owns the files. */
function runnerUid() {
	return process.getuid() || HOSTED_UID;
}

/**
 * Builds the image of a hosted runner, from the layers Docker already holds.
 * @param {string} label The `runs-on` of the job.
 * @returns {string} The image's name.
 */
function runnerImage(label) {
	const release = UBUNTU[label];
	if (!release) throw new Error(`No Ubuntu release is known for the runner ${label}.`);
	const name = `${LABEL}:${release}-${runnerUid()}`;
	docker([
		'build',
		'--quiet',
		'--file',
		IMAGE_FILE,
		'--build-arg',
		`UBUNTU=${release}`,
		'--build-arg',
		`RUNNER_UID=${runnerUid()}`,
		'--tag',
		name,
		IMAGE_FOLDER
	]);
	return name;
}

/**
 * Removes the containers the steps of a job left running: one that outlives a step stopped at
 * its time limit takes the processors from every job after it. They are known by what they
 * mount, a file of the job's folder.
 * @param {string} folder The job's folder on this host.
 */
function removeStrays(folder) {
	const running = docker(['ps', '--quiet']).split('\n').filter(Boolean);
	if (!running.length) return;
	const format =
		'{{.Id}} [{{range $at, $one := .Mounts}}{{if $at}},{{end}}{{json $one.Source}}{{end}}]';
	// One may end by itself meanwhile: Docker then tells the others and fails.
	const { stdout } = spawnSync('docker', ['inspect', '--format', format, ...running], {
		encoding: 'utf8'
	});
	for (const line of stdout.split('\n').filter(Boolean)) {
		const [, id, sources] = /^(\S+) (.*)$/.exec(line);
		if (JSON.parse(sources).some((source) => source.startsWith(`${folder}${path.sep}`)))
			spawnSync('docker', ['rm', '--force', '--volumes', id]);
	}
}

/** The arguments that start the container of a job. */
function startArguments({ name, run, folder, mounts, image, authority }) {
	const authorityMounts = authority
		? [`${authority}:${AUTHORITY_FILE}:ro`, `${DOCKER_WITH_AUTHORITY}:${DOCKER_IN_JOB}:ro`]
		: [];
	const volumes = [
		`${folder}:${folder}`,
		`${DOCKER_SOCKET}:${DOCKER_SOCKET}`,
		...mounts.map(({ from, to, writable }) => `${from}:${to}${writable ? '' : ':ro'}`),
		...authorityMounts
	];
	return [
		...['run', '--detach', '--init', '--privileged', '--name', name],
		...['--label', `${LABEL}=${run}`],
		...['--group-add', String(fs.statSync(DOCKER_SOCKET).gid)],
		...['--shm-size', '1g'],
		...volumes.flatMap((volume) => ['-v', volume]),
		...['--entrypoint', '/bin/sh', image, '-c', 'while :; do sleep 3600; done']
	];
}

/** The started container of a job. */
class Box {
	constructor({ name, user, folder, isHosted }) {
		Object.assign(this, { name, user, folder });
		const print = (text) => docker(['exec', '-u', user, name, 'sh', '-c', `printf %s "${text}"`]);
		this.home = isHosted ? print('$HOME') : path.join(folder, 'home');
		/** The private folder a login gives an account; a job's own image has none. */
		this.runtime = isHosted ? `/run/user/${runnerUid()}` : null;
		if (this.runtime)
			docker([
				...['exec', '-u', 'root', name, 'install', '--directory', '--mode=700'],
				...[`--owner=${user}`, `--group=${user}`, this.runtime]
			]);
		/** The PATH a step starts with. */
		this.path = print('$PATH');
	}

	/**
	 * Runs a command in the job, its output appended to a file.
	 * @param {string[]} command
	 * @param {{as?: string, cwd: string, env?: Record<string, string>, log: number, timeoutMs?: number}} how
	 * @returns {Promise<{status: number, isLate: boolean}>}
	 */
	exec(command, { as = this.user, cwd, env = {}, log, timeoutMs }) {
		// By name: a value may hold a new line, which no --env-file can carry.
		const names = Object.keys(env).flatMap((key) => ['-e', key]);
		return new Promise((resolve, reject) => {
			const child = spawn(
				'docker',
				['exec', '-u', as, '-w', cwd, ...names, this.name, ...command],
				{ env: { ...process.env, ...env }, stdio: ['ignore', log, log] }
			);
			let isLate = false;
			const stop = () => {
				isLate = true;
				docker(['kill', this.name]);
			};
			const timer = timeoutMs && setTimeout(stop, timeoutMs);
			child.on('error', reject);
			child.on('close', (status) => {
				clearTimeout(timer);
				resolve({ status: status ?? 1, isLate });
			});
		});
	}

	/** Copies a path of the job to this host; false when it is not there. */
	copyOut(from, to) {
		const copied = spawnSync('docker', ['cp', `${this.name}:${from}`, to], { encoding: 'utf8' });
		return copied.status === 0;
	}

	stop() {
		docker(['rm', '--force', '--volumes', this.name]);
		removeStrays(this.folder);
	}
}

/**
 * Starts the container of a job.
 * @param {object} job
 * @param {string} job.id The job, for the container's name.
 * @param {string} job.run The run it belongs to.
 * @param {string} job.runner Its `runs-on`.
 * @param {string|null} job.container The image it asks for.
 * @param {string} job.folder Its folder on this host.
 * @param {{from: string, to: string, writable?: boolean}[]} job.mounts More folders it sees.
 * @returns {Box}
 */
function openBox({ id, run, runner, container, folder, mounts }) {
	const authority = hostAuthority();
	const image = withAuthority(container ?? runnerImage(runner), authority);
	fs.mkdirSync(path.join(folder, 'home'), { recursive: true });
	const name = `${LABEL}-${run}-${id}`.toLowerCase();
	// An interrupted run left it.
	spawnSync('docker', ['rm', '--force', '--volumes', name]);
	docker(startArguments({ name, run, folder, mounts, image, authority }));
	// The machine GitHub starts has a system bus, and Flatpak installs nothing without one.
	if (!container)
		docker(['exec', '-u', 'root', name, 'sh', '-c', `mkdir -p ${BUS_FOLDER} && ${SYSTEM_BUS}`]);
	// A job's own image has no account of the runner: GitHub runs its steps as root too.
	return new Box({ name, user: container ? 'root' : 'runner', folder, isHosted: !container });
}

/** Empties a job's folder: what its container wrote may belong to another account. */
function emptyFolder(folder) {
	const parent = path.dirname(folder);
	docker(['run', '--rm', '-v', `${parent}:${parent}`, 'alpine:3', 'rm', '-rf', folder]);
}

module.exports = { docker, emptyFolder, openBox };
