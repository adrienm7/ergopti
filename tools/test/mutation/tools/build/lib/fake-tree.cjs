// tools/test/mutation/tools/build/lib/fake-tree.cjs

/**
 * ==============================================================================
 * MODULE: In-Memory File Tree
 * DESCRIPTION:
 * The node:fs calls the build scripts make, over a map of absolute paths, with
 * a log of every change, and a repo-paths stand-in rooted at /repo that shows
 * which path id and segments a script asked for.
 * ==============================================================================
 */

'use strict';

const path = require('node:path').posix;

const ROOT = '/repo';

/**
 * An in-memory fs.
 * @param {Record<string, string>} [files] Absolute path -> content.
 * @returns {object} The fs stand-in; `files` is its map, `ops` its change log.
 */
function fakeFs(files = {}) {
	const map = new Map(Object.entries(files));
	const ops = [];
	const isDir = (p) => [...map.keys()].some((k) => k.startsWith(`${p}/`)) || made.has(p);
	const made = new Set();
	const missing = (p) => Object.assign(new Error(`ENOENT ${p}`), { code: 'ENOENT' });
	return {
		files: map,
		ops,
		readFileSync(p, encoding) {
			if (!map.has(p)) throw missing(p);
			const value = map.get(p);
			return encoding ? String(value) : Buffer.from(value);
		},
		existsSync: (p) => map.has(p) || isDir(p),
		writeFileSync(p, content, encoding) {
			ops.push(['write', p, encoding]);
			map.set(p, content);
		},
		mkdirSync(p, options) {
			ops.push(['mkdir', p, options]);
			made.add(p);
		},
		readdirSync(p) {
			if (!isDir(p)) throw missing(p);
			const names = new Set();
			for (const key of map.keys())
				if (key.startsWith(`${p}/`)) names.add(key.slice(p.length + 1).split('/')[0]);
			// Reverse order: a caller that needs an order has to sort.
			return [...names].sort().reverse();
		},
		copyFileSync(from, to) {
			if (!map.has(from)) throw missing(from);
			ops.push(['copy', from, to]);
			map.set(to, map.get(from));
		},
		rmSync(p, options) {
			ops.push(['rm', p, options]);
			for (const key of [...map.keys()]) if (key === p || key.startsWith(`${p}/`)) map.delete(key);
		}
	};
}

/** A repo-paths stand-in: abs('a.b', 'c') is /repo/a.b/c. */
const fakeRepoPaths = {
	REPO_ROOT: ROOT,
	abs: (id, ...segments) => path.join(ROOT, id, ...segments),
	rel: (id, ...segments) => [id, ...segments].join('/')
};

/** A ../lib/paths.cjs stand-in over the same root. */
const fakePaths = {
	REPO_ROOT: ROOT,
	shared: (...segments) => path.join(ROOT, 'shared', ...segments),
	sharedRel: (...segments) => ['shared', ...segments].join('/')
};

module.exports = { ROOT, fakeFs, fakePaths, fakeRepoPaths };
