// tools/test/mutation/tools/lib/mount-world.js

/**
 * ==============================================================================
 * MODULE: Fake Mount World
 * DESCRIPTION:
 * A repository for backport-mount-edits.cjs held in memory: the working tree,
 * the files at the base revision, a fake git and a journal of every write.
 * ==============================================================================
 */

import path from 'node:path';

import { load, tool, fakeProcess, fakeConsole } from './load-source.js';

const SOURCE = tool('dev', 'coordinator', 'backport-mount-edits.cjs');
const ROOT = '/r';

/** The git answers: the changed names, the base blobs and merge-file. */
function fakeGit({ tree, base, changed, untracked, merge, answers }, calls) {
	const ok = (text) => ({ status: 0, stdout: Buffer.from(text) });
	return (command, args, options) => {
		calls.push([command, args, options]);
		const forced = answers?.(args);
		if (forced) return forced;
		if (args[0] === 'diff') return ok(changed.map((f) => `${f}\0`).join(''));
		if (args[0] === 'ls-files') return ok(untracked.map((f) => `${f}\0`).join(''));
		if (args[0] === 'cat-file') {
			const file = args[2].slice(args[2].indexOf(':') + 1);
			return Object.hasOwn(base, file) ? ok(base[file]) : { status: 128, stdout: Buffer.alloc(0) };
		}
		return merge(args.slice(2).map((file) => tree.get(file).toString()));
	};
}

/** The in-memory working tree, keys absolute. */
function treeFs(tree, journal) {
	let temps = 0;
	return {
		existsSync: (p) => tree.has(p),
		readFileSync: (p) => tree.get(p),
		writeFileSync: (p, bytes) => {
			journal.push(['write', p, bytes.toString()]);
			tree.set(p, bytes);
		},
		mkdtempSync: (prefix) => {
			journal.push(['mkdtemp', prefix]);
			return `/tmp/m${++temps}`;
		},
		mkdirSync: (p, how) => journal.push(['mkdir', p, how]),
		rmSync: (p, how) => journal.push(['rm', p, how]),
		chmodSync: (p, mode) => journal.push(['chmod', p, mode]),
		statSync: (p) => ({ mode: `mode of ${p}` })
	};
}

/**
 * Builds the world. Files are `{relative path: text}`.
 * @param {{work?: object, base?: object, pairs?: object[], mounts?: object[],
 *   changed?: string[], untracked?: string[], merge?: function, answers?: function,
 *   argv?: string[], main?: boolean}} [options] `pairs` are every mount file and
 *   its source; a generated mount lists its own in `files`.
 */
function mountWorld(options = {}) {
	const { work = {}, base = {}, pairs = [], mounts = [], changed = [], untracked = [] } = options;
	const tree = new Map(
		Object.entries(work).map(([file, text]) => [path.join(ROOT, file), Buffer.from(text)])
	);
	const journal = [];
	const calls = [];
	const spawnSync = fakeGit(
		{
			tree,
			base,
			changed,
			untracked,
			merge: options.merge || (() => ({ status: 0, stdout: Buffer.from('merged') })),
			answers: options.answers
		},
		calls
	);
	const console_ = fakeConsole();
	const process_ = fakeProcess({ argv: ['node', 'x', ...(options.argv || [])] });
	const loadIt = () =>
		load(SOURCE, {
			main: options.main,
			console: console_,
			process: process_,
			fakes: {
				fs: treeFs(tree, journal),
				os: { tmpdir: () => '/tmp' },
				path,
				child_process: { spawnSync },
				'../../lib/repo-paths.cjs': { REPO_ROOT: ROOT },
				'../../build/mounts/build-module-mounts.cjs': {
					mountList: () => mounts,
					// The plan asks for every mount's files, then for the generated mounts' only.
					mountFiles: (list) =>
						list.every((m) => m.generated) ? list.flatMap((m) => m.files || []) : pairs,
					writeMounts: (...args) => journal.push(['mounts', ...args])
				}
			}
		});
	return { load: loadIt, journal, calls, tree, console: console_, process: process_ };
}

export { mountWorld, ROOT };
