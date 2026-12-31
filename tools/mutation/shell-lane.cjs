// tools/mutation/shell-lane.cjs

/**
 * ==============================================================================
 * MODULE: Shell Mutation Lane
 * DESCRIPTION:
 * Runs the checks a module lists against one mutant of a shell script. A check
 * judges a script when its text names the script and it goes red once the
 * script stops on its first line: a check that only reads the text stays green
 * and judges nothing. The quickest runs first.
 *
 * FEATURES & RATIONALE:
 * 1. A mutated installer must not reach this machine. Each check runs in its
 *    own namespaces, as the normal user: it sees and signals only its own
 *    processes; /home is read-only; /run, /tmp,
 *    /var/tmp and /dev/shm are its own and empty, save for the worker's copy;
 *    the only network is its own loopback. HOME and TMPDIR are the worker's,
 *    and stubs refuse systemctl, udevadm, loginctl, sudo and pkexec where a
 *    check does not fake them itself (systemctl still answers about a root in
 *    /tmp).
 * 2. The lane refuses to start as root, or where no such namespace can be made,
 *    rather than run a mutant unguarded.
 * 3. A check red without any mutant is left out and named.
 * 4. No coverage yet: every check naming the script judges each of its mutants.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const { spawn, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { pythonExecutable } = require('../lib/host/python.cjs');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { Confirmations, outcomeOf } = require('./confirm.cjs');
const { fixturesNamedBy, withFixtures } = require('./fixtures.cjs');
const { applyMutant } = require('./mutants.cjs');
const { NodeSandbox } = require('./node-sandbox.cjs');

const BARRED = ['systemctl', 'udevadm', 'loginctl', 'sudo', 'pkexec'];
const REFUSAL = 126;
const MIN_TIMEOUT_MS = 20000;
const TIMEOUT_FACTOR = 5;
// The longest a check may take unmutated.
const BASELINE_MS = 900000;
const PROBE_STATUS = 97;
// Run inside the outer namespaces: protect the machine, then become the user
// again. Its arguments: the ids, how many folders to keep, them, the command.
const GUARD = `set -e
ip link set lo up
mount --rbind /home /home
mount -o remount,bind,ro /home
mount -t tmpfs none /run
user=$1 group=$2 count=$3
shift 3
kept=()
while [ "\${#kept[@]}" -lt "$count" ]; do
	mkdir -p "/run/kept/\${#kept[@]}"
	mount --rbind "$1" "/run/kept/\${#kept[@]}"
	kept+=("$1")
	shift
done
for shared in /tmp /var/tmp /dev/shm; do
	[ ! -d "$shared" ] || mount -t tmpfs none "$shared"
done
for index in "\${!kept[@]}"; do
	mkdir -p "\${kept[$index]}"
	mount --rbind "/run/kept/$index" "\${kept[$index]}"
	umount -l "/run/kept/$index"
	rmdir "/run/kept/$index"
done
[ "$count" = 0 ] || rmdir /run/kept
exec unshare --user --map-user="$user" --map-group="$group" -- "$@"`;
// Folders under these are hidden by the private ones, unless kept.
const PRIVATE = ['/tmp/', '/var/tmp/', '/dev/shm/'];

/** The interpreter and arguments that run one check file. */
function commandOf(file) {
	if (file.endsWith('.sh')) return [bashExecutable(), file];
	if (file.endsWith('.py')) return [pythonExecutable(), file];
	if (file.endsWith('.ps1')) return ['pwsh', '-NoProfile', '-NonInteractive', '-File', file];
	return [process.execPath, file];
}

/**
 * The `unshare` command line running another command behind the guard.
 * @param {string[]} command What to run.
 * @param {string[]} [folders] What must stay visible though the shared folders are private.
 */
function guarded(command, folders = []) {
	const kept = folders.filter((folder) => PRIVATE.some((shared) => folder.startsWith(shared)));
	const given = [process.getuid(), process.getgid(), kept.length].map(String);
	const guard = [bashExecutable(), '-c', GUARD, 'guard', ...given, ...kept, ...command];
	// Its own processes too: a mutant's kill or pkill finds nothing of this machine.
	return ['unshare', ['-Urmnp', '--fork', '--kill-child', '--mount-proc', '--', ...guard]];
}

/** Refuses a host where a check could not be kept off the machine. */
function requireGuard() {
	if (process.platform !== 'linux' || process.getuid() === 0)
		throw new Error('the shell lane runs as a normal user on Linux: a mutant must not run as root');
	const [program, args] = guarded(['true']);
	const probe = spawnSync(program, args, { encoding: 'utf8' });
	if (probe.status !== 0)
		throw new Error(`the shell lane needs unprivileged namespaces and iproute2: ${probe.stderr}`);
}

// A check may ask systemd about units it planted: that reads its own folder only.
const OFFLINE =
	'for argument in "$@"; do case "$argument" in --root=/tmp/?*) exec /usr/bin/systemctl "$@" ;; esac; done\n';

/** Writes the commands that refuse to act on the machine. */
function refusals(folder) {
	fs.mkdirSync(folder, { recursive: true });
	for (const name of BARRED)
		fs.writeFileSync(
			path.join(folder, name),
			`#!/bin/sh\n${name === 'systemctl' ? OFFLINE : ''}` +
				`echo "mutation: ${name} is not available" >&2\nexit ${REFUSAL}\n`,
			{ mode: 0o755 }
		);
}

/** The script stopping before it does anything. */
function stopped(source) {
	const after = source.startsWith('#!') ? source.indexOf('\n') + 1 : 0;
	return `${source.slice(0, after)}exit ${PROBE_STATUS}\n${source.slice(after)}`;
}

/** The shell checks of a module, in the sandboxes. */
class ShellLane {
	constructor({ files, tree, roots, tests, minTimeoutMs = MIN_TIMEOUT_MS }) {
		Object.assign(this, { tree, roots, minTimeoutMs });
		this.sandboxes = roots.map((root) => new NodeSandbox(tree, root));
		this.barred = `${path.dirname(roots[0])}/barred`;
		refusals(this.barred);
		this.checks = new Map(
			files.filter(tests).map((file) => [file, fs.readFileSync(path.join(tree, file), 'utf8')])
		);
		this.fixturesOf = fixturesNamedBy(tree, files);
		// Set by measure(): the green checks and what each may take.
		this.limits = new Map();
		this.order = [];
		this.running = new Map();
		// Read by run.cjs too: a kept kill of an earlier tool was not confirmed.
		this.confirmations = new Confirmations();
	}

	hashOf(file) {
		const own = createHash('sha256')
			.update(fs.readFileSync(path.join(this.tree, file)))
			.digest('hex')
			.slice(0, 16);
		return withFixtures(own, this.fixturesOf([file]));
	}

	/** The checks proven to run the script, quickest first. */
	select(paths) {
		return this.order.filter((check) => this.running.get(paths[0])?.has(check));
	}

	/** Whether a check notices that the script no longer runs. */
	async probe(script, file, worker) {
		const sandbox = this.sandboxes[worker];
		const target = path.join(sandbox.root, script);
		fs.writeFileSync(target, stopped(fs.readFileSync(path.join(this.tree, script), 'utf8')));
		try {
			const { status } = await this.run(worker, file, this.limits.get(file).limit);
			if (status === 0) return;
			if (!this.running.has(script)) this.running.set(script, new Set());
			this.running.get(script).add(file);
		} finally {
			sandbox.clean();
		}
	}

	loads(texts) {
		return texts.map((input) => spawnSync(bashExecutable(), ['-n'], { input }).status === 0);
	}

	/**
	 * Runs one check in a worker's sandbox; its whole process group ends with it.
	 * @param {string[]} [folders] What else must stay visible to it.
	 * @param {Record<string, string>} [variables] What else it finds in its environment.
	 */
	run(worker, file, timeoutMs, folders = [], variables = {}) {
		const sandbox = this.sandboxes[worker];
		const [program, args] = guarded(commandOf(file), [
			this.tree,
			sandbox.root,
			sandbox.home,
			sandbox.temporary,
			this.barred,
			...folders
		]);
		const env = sandbox.environment({
			NODE_OPTIONS: '',
			PATH: `${this.barred}${path.delimiter}${process.env.PATH}`,
			...variables
		});
		return new Promise((resolve, reject) => {
			const started = Date.now();
			const child = spawn(program, args, {
				cwd: sandbox.root,
				env,
				detached: true,
				stdio: 'ignore'
			});
			let timedOut = false;
			const stop = () => {
				try {
					process.kill(-child.pid, 'SIGKILL');
				} catch (error) {
					if (error.code !== 'ESRCH') throw error;
				}
			};
			const timer = setTimeout(() => {
				timedOut = true;
				stop();
			}, timeoutMs);
			// A run that is interrupted must not leave a mutant looping on the machine.
			process.once('exit', stop);
			const settle = () => {
				clearTimeout(timer);
				process.off('exit', stop);
			};
			// Nothing started: the time limit must not fire on a process that never was.
			child.on('error', (error) => {
				settle();
				reject(error);
			});
			child.on('exit', (status) => {
				settle();
				stop();
				resolve({ status, timedOut, ms: Date.now() - started });
			});
		});
	}

	/** Runs a check unmutated: its time sets its limit, and a red one is left out. */
	async measure(file, worker) {
		const { status, ms } = await this.run(worker, file, BASELINE_MS);
		this.sandboxes[worker].clean();
		if (status !== 0) console.log(`  red without any mutant, left out: ${file}`);
		else this.limits.set(file, { ms, limit: Math.max(this.minTimeoutMs, ms * TIMEOUT_FACTOR) });
	}

	/**
	 * Runs a mutant already written to the worker's sandbox. A check passed without any
	 * mutant to be selected, so a second failure confirms the first.
	 */
	async judge(worker, checks, _expected, mutant) {
		const attack = async (file) =>
			outcomeOf(await this.run(worker, file, this.limits.get(file).limit));
		try {
			for (const file of checks) {
				if ((await attack(file)) === 'survived') continue;
				const again = () => {
					this.sandboxes[worker].clean();
					const text = applyMutant(mutant.source, mutant);
					for (const copy of mutant.paths ?? [mutant.file])
						fs.writeFileSync(path.join(this.roots[worker], copy), text);
					return attack(file);
				};
				const state = await this.confirmations.confirm(file, again, () => true);
				if (state) return { state, tests: [file] };
			}
			return { state: 'survived', tests: checks };
		} finally {
			this.sandboxes[worker].clean();
		}
	}

	dispose() {}
}

/**
 * Prepares the lane: runs each listed check once unmutated, then once per
 * script it names with that script stopped.
 * @param {{tests: (file: string) => boolean, mutated: string[], files: string[], roots: string[], each: Function, tree?: string, minTimeoutMs?: number}} options `tree` is the checkout the sandboxes copy.
 * @returns {Promise<ShellLane>}
 */
async function openShellLane(options) {
	requireGuard();
	const lane = new ShellLane({ tree: REPO_ROOT, ...options });
	const names = options.mutated.map((file) => path.posix.basename(file));
	const useful = [...lane.checks].filter(([, text]) => names.some((name) => text.includes(name)));
	if (useful.length === 0) throw new Error('no check of the shell lane names a mutated script');
	await options.each(
		useful.map(([file]) => file),
		(file, worker) => lane.measure(file, worker)
	);
	if (lane.limits.size === 0) throw new Error('no check of the shell lane is green');
	lane.order = [...lane.limits]
		.sort((left, right) => left[1].ms - right[1].ms)
		.map(([file]) => file);
	const pairs = options.mutated.flatMap((script) =>
		lane.order
			.filter((file) => lane.checks.get(file).includes(path.posix.basename(script)))
			.map((file) => ({ script, file }))
	);
	await options.each(pairs, ({ script, file }, worker) => lane.probe(script, file, worker));
	for (const script of options.mutated) {
		const found = lane.select([script]);
		console.log(`  ${script}: ${found.length} check(s) run it`);
	}
	return lane;
}

module.exports = { guarded, openShellLane, requireGuard, ShellLane };
