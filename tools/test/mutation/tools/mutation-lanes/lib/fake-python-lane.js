// tools/test/mutation/tools/mutation-lanes/lib/fake-python-lane.js

/**
 * ==============================================================================
 * MODULE: Python Lane Over Stand-ins
 * DESCRIPTION:
 * A Python lane whose measures come from a prepared cache, so that no server
 * starts until a test asks for one, and a stand-in interpreter for the answers
 * a real one never gives.
 * ==============================================================================
 */

import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

import host from '../../../../../lib/host/python.cjs';
import { openPythonLane } from '../../../../../mutation/python-lane.cjs';
import { copyTree, write } from './repository.js';

export const skip =
	(process.platform === 'win32' && 'the stand-in interpreter is a shell script') ||
	(spawnSync(host.pythonExecutable(), ['-c', 'import os, sys; os.fork; sys.monitoring']).status !==
		0 &&
		'needs CPython 3.12+');

/** A measure holding one green test, as the server answers it. */
export const measured = (unit = 'u') => ({
	units: [{ name: unit, green: true, ms: 5, lines: {} }],
	lines: {},
	ms: 1,
	library: []
});

const FILES = { 'mod.py': 'LIMIT = 3\n', 'test_a.py': 'import mod\n' };

/** A temporary tree, its copy and a lane on them; `dispose` removes everything. */
export async function lane({ cached = measured(), files = FILES } = {}) {
	const base = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-fake-py-')));
	const tree = path.join(base, 'real');
	write(tree, files);
	const root = copyTree(tree, path.join(base, 'w0'));
	const options = {
		tree,
		files: Object.keys(files),
		roots: [root],
		tests: () => true,
		cache: { get: () => cached, set: () => {} },
		each: async (items, job) => {
			for (const item of items) await job(item, 0);
		}
	};
	let made = null;
	const dispose = () => {
		made?.dispose();
		fs.rmSync(base, { recursive: true, force: true });
	};
	try {
		made = await openPythonLane(options);
	} catch (error) {
		dispose();
		throw error;
	}
	return { made, base, tree, root, options, dispose };
}

/**
 * Runs a body with an interpreter that answers the probe of the host, then does
 * what the shell lines say with the arguments it was given.
 */
export async function withInterpreter(lines, body) {
	const folder = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-python-')));
	const file = path.join(folder, 'python');
	const probe = `case "$2" in *python_implementation*) printf '{"executable":"%s"}' "$0"; exit 0 ;; esac`;
	fs.writeFileSync(file, `#!/bin/sh\n${probe}\n${lines}\n`, { mode: 0o755 });
	const saved = process.env.PYTHON;
	try {
		process.env.PYTHON = file;
		return await body(file);
	} finally {
		if (saved === undefined) delete process.env.PYTHON;
		else process.env.PYTHON = saved;
		fs.rmSync(folder, { recursive: true, force: true });
	}
}
