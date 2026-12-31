// tools/mutation/node-sandbox.cjs

/**
 * ==============================================================================
 * MODULE: Sandboxes of the Node Mutation Lane
 * DESCRIPTION:
 * Turns a copy of the checkout into a place where a mutated script can run: a
 * Git repository of its own, its own packages folder, home and temporary
 * folder, and an environment without any credential.
 *
 * FEATURES & RATIONALE:
 * 1. Many checks ask Git for the tree, so the copy gets the same commits,
 *    branches and index, borrowed from the real repository and never written.
 *    It has no remote: a mutated script cannot push.
 * 2. A mutated generator writes wrong files. After each mutant Git tells what
 *    changed and puts it back, or the next mutants would die of it.
 * 3. The caches some tools keep in node_modules/.cache are not the real ones: a
 *    mutant would leave its wrong facts there under a valid key.
 * ==============================================================================
 */

'use strict';

const { spawn, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { isolatedGitEnv } = require('../test/lib/isolated-git-env.cjs');
const { isolated } = require('./isolate.cjs');
const { stopTree } = require('./process-tree.cjs');
const { openFolders, removeTree, temporaryFolder } = require('./sandbox.cjs');

const MODULES = 'node_modules';
const CACHE = '.cache';
const HOOK = path.join(__dirname, 'node-hook.cjs');
const HEAP_MB = 2048;
const OUTPUT_BYTES = 256 * 1024 * 1024;
// Everything else stays out: tokens above all.
const INHERITED =
	/^(?:PATH|LANG|LC_\w+|USER|LOGNAME|SHELL|TERM|TZ|DISPLAY|NODE_PATH|PLAYWRIGHT_BROWSERS_PATH|SystemRoot|COMSPEC|PATHEXT)$/i;
// A closed port: nothing a mutant sends leaves the host.
const NO_NETWORK = 'http://127.0.0.1:9';

/** Runs Git and returns what it wrote; a refusal is an error. */
function runGit(folder, args) {
	const result = spawnSync('git', args, {
		cwd: folder,
		// A hook's GIT_DIR would send these commands to the real repository.
		env: isolatedGitEnv(),
		encoding: 'utf8',
		maxBuffer: OUTPUT_BYTES
	});
	if (result.error) throw result.error;
	if (result.status !== 0) throw new Error(`git ${args[0]} in ${folder}: ${result.stderr}`);
	return result;
}

/** Runs Git and returns its output. */
const git = (folder, args) => runGit(folder, args).stdout;

/** Gives a copy of the checkout the commits, the branches and the index of the real one. */
function openRepository(source, root) {
	const common = path.resolve(source, git(source, ['rev-parse', '--git-common-dir']).trim());
	git(root, ['init', '-q']);
	const own = path.join(root, '.git');
	fs.writeFileSync(
		path.join(own, 'objects', 'info', 'alternates'),
		`${path.join(common, 'objects')}\n`
	);
	const shallow = path.join(common, 'shallow');
	if (fs.existsSync(shallow)) fs.copyFileSync(shallow, path.join(own, 'shallow'));
	git(root, ['update-ref', '--no-deref', 'HEAD', git(source, ['rev-parse', 'HEAD']).trim()]);
	const refs = git(source, ['for-each-ref', '--format=create %(refname) %(objectname)']);
	const updated = spawnSync('git', ['update-ref', '--stdin'], {
		cwd: root,
		env: isolatedGitEnv(),
		input: refs.replace(/^create (\S+) (\S+)$/gm, 'update $1 $2'),
		encoding: 'utf8'
	});
	if (updated.status !== 0) throw new Error(`git update-ref in ${root}: ${updated.stderr}`);
	fs.appendFileSync(path.join(own, 'info', 'exclude'), `/${MODULES}\n`);
	// The copy kept every file's time: with these settings the real index still
	// describes it, and only the files changed since the commit are read again.
	git(root, ['config', 'core.checkStat', 'minimal']);
	git(root, ['config', 'core.trustctime', 'false']);
	const index = git(source, ['rev-parse', '--git-path', 'index']).trim();
	fs.copyFileSync(path.resolve(source, index), path.join(own, 'index'));
	git(root, ['add', '-A']);
}

/** Replaces the link to the packages by a folder of links with its own cache. */
function openModules(source, root) {
	const real = path.join(source, MODULES);
	const own = path.join(root, MODULES);
	fs.rmSync(own, { force: true, recursive: true });
	if (!fs.existsSync(real)) return;
	fs.mkdirSync(path.join(own, CACHE), { recursive: true });
	for (const name of fs.readdirSync(real)) if (name !== CACHE) linkPackage(real, own, name);
}

/**
 * Links one entry of the packages. A scope gets a folder of its own: what a
 * mutant removes or writes in a linked scope would be the checkout's packages.
 */
function linkPackage(real, own, name) {
	const from = path.join(real, name);
	const to = path.join(own, name);
	if (!name.startsWith('@')) return fs.symlinkSync(from, to);
	fs.mkdirSync(to);
	for (const inside of fs.readdirSync(from))
		fs.symlinkSync(path.join(from, inside), path.join(to, inside));
	return undefined;
}

/** Ends what an ended check left in its group. */
function stopGroup(id) {
	try {
		process.kill(-id, 'SIGKILL');
	} catch (error) {
		if (error.code !== 'ESRCH') throw error;
	}
}

/** One worker's copy of the checkout. */
class NodeSandbox {
	/**
	 * @param {string} source The real checkout.
	 * @param {string} root Its copy.
	 */
	constructor(source, root) {
		Object.assign(this, { source, root });
		this.home = `${root}-home`;
		this.temporary = `${root}-tmp`;
		openRepository(source, root);
		openModules(source, root);
		this.clean();
	}

	/** The environment of a check: no credential, no network, its own folders. */
	environment(extra) {
		const inherited = Object.entries(process.env).filter(([name]) => INHERITED.test(name));
		const own = { HOME: this.home, USERPROFILE: this.home, ...temporaryFolder(this.temporary) };
		return {
			...Object.fromEntries(inherited),
			...own,
			HTTP_PROXY: NO_NETWORK,
			HTTPS_PROXY: NO_NETWORK,
			NO_PROXY: 'localhost,127.0.0.1',
			NODE_OPTIONS: `--require ${JSON.stringify(HOOK)} --max-old-space-size=${HEAP_MB}`,
			...extra
		};
	}

	/**
	 * Runs one check; its whole process group ends with it. It can signal what it started,
	 * and never every process of the user (isolate.cjs).
	 * @returns {Promise<{status: number|null, timedOut: boolean, ms: number}>}
	 */
	run(args, extra, timeoutMs) {
		return new Promise((resolve, reject) => {
			const started = Date.now();
			const [program, ...rest] = isolated([process.execPath, ...args]);
			const child = spawn(program, rest, {
				cwd: this.root,
				env: this.environment(extra),
				detached: true,
				stdio: 'ignore'
			});
			let timedOut = false;
			const timer = setTimeout(() => {
				timedOut = true;
				stopTree(child.pid);
			}, timeoutMs);
			// Nothing started: the time limit must not fire on a process that never was.
			child.on('error', (error) => {
				clearTimeout(timer);
				reject(error);
			});
			child.on('exit', (status) => {
				clearTimeout(timer);
				stopGroup(child.pid);
				resolve({ status, timedOut, ms: Date.now() - started });
			});
		});
	}

	/** Puts back every file a check or a mutant changed. */
	clean() {
		for (const folder of [this.home, this.temporary, path.join(this.root, MODULES, CACHE)]) {
			removeTree(folder);
			fs.mkdirSync(folder, { recursive: true });
		}
		const read = () => runGit(this.root, ['status', '--porcelain', '--ignored']);
		let status = read();
		// Git only warns about a folder it may not open, and then neither lists,
		// restores nor removes what is inside.
		const closed = status.stderr.includes('Permission denied');
		if (closed) {
			openFolders(this.root);
			status = read();
		}
		// The packages folder alone is kept, not a file whose name starts like it.
		const packages = `!! ${MODULES}/`;
		const changed = status.stdout
			.split('\n')
			.some((row) => row !== '' && row !== packages && !/^[MARCD] {2}/.test(row));
		if (changed) git(this.root, ['checkout-index', '-f', '-a']);
		// Git status never lists an empty folder a check made: only clean removes it.
		git(this.root, ['clean', '-ffdxq', '-e', MODULES]);
	}
}

module.exports = { NodeSandbox };
