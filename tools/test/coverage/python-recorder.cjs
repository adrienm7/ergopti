// tools/test/coverage/python-recorder.cjs

/**
 * ==============================================================================
 * MODULE: Python Coverage Recorder
 * DESCRIPTION:
 * Gives a check a Python that writes the lines it executes, with the recorder the
 * mutation tool has (python_coverage.py), and reads what it wrote.
 *
 * FEATURES & RATIONALE:
 * 1. The recorder is loaded by the environment itself, so an interpreter a script
 *    starts with a cleared environment is recorded as long as it is this Python.
 * 2. A source is known by its digest: a copy in a temporary folder counts.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const paths = require('../../lib/repo-paths.cjs');

const RECORDER = 'python_coverage';
const OUTPUT_BYTES = 256 * 1024 * 1024;

/** Runs a command and returns what it wrote, or fails with its words. */
function output(command, args, input) {
	const options = { encoding: 'utf8', input, maxBuffer: OUTPUT_BYTES, cwd: paths.REPO_ROOT };
	const { error, status, stdout, stderr } = spawnSync(command, args, options);
	if (error) throw error;
	if (status !== 0) throw new Error(`${command} ${args[0]}: ${stderr}`);
	return stdout;
}

/** The units of the Python sources, by file. */
function pythonUnits(python, files) {
	const script = path.join(__dirname, 'python_units.py');
	return JSON.parse(output(python, ['-I', '-B', script], files.join('\0')));
}

/** One recording Python: a virtual environment that serves one check at a time. */
class PythonRecorder {
	/**
	 * @param {string} python The ordinary interpreter.
	 * @param {string} folder Where to make the environment.
	 * @param {{file: string, units: object}[]} sources What to record.
	 */
	constructor(python, folder, sources) {
		output(python, ['-m', 'venv', '--without-pip', '--system-site-packages', folder]);
		const [version] = fs.readdirSync(path.join(folder, 'lib'));
		this.site = path.join(folder, 'lib', version, 'site-packages');
		this.bin = path.join(folder, 'bin');
		this.byDigest = Map.groupBy(sources, ({ file }) =>
			createHash('sha256')
				.update(fs.readFileSync(path.join(paths.REPO_ROOT, file)))
				.digest('hex')
		);
		fs.writeFileSync(path.join(this.site, 'coverage-index'), [...this.byDigest.keys()].join('\n'));
		fs.copyFileSync(
			paths.abs('tools', 'mutation', `${RECORDER}.py`),
			path.join(this.site, `${RECORDER}.py`)
		);
		fs.writeFileSync(path.join(this.site, `${RECORDER}.pth`), `import ${RECORDER}\n`);
	}

	/** Sends what the next check executes to a file, and gives the variables it needs. */
	begin(target) {
		fs.writeFileSync(path.join(this.site, 'coverage-target'), target);
		return {
			PYTHON: path.join(this.bin, 'python3'),
			PATH: `${this.bin}${path.delimiter}${process.env.PATH}`
		};
	}

	/** Adds the units the lines written to a file reach. */
	read(target, ran) {
		if (!fs.existsSync(target)) return;
		const lines = new Map();
		for (const row of fs.readFileSync(target, 'utf8').split('\n').filter(Boolean)) {
			const [digest, line] = row.split('\t');
			if (!lines.has(digest)) lines.set(digest, new Set());
			lines.get(digest).add(Number(line));
		}
		for (const [digest, executed] of lines)
			for (const { file, units } of this.byDigest.get(digest) || [])
				ran.set(file, reached(units, executed));
	}
}

/** The units some executed lines reach. */
function reached(units, executed) {
	const indexes = (list, runs) =>
		new Set(list.flatMap((unit, index) => (runs(unit) ? [index] : [])));
	return {
		lines: indexes(units.lines, (line) => executed.has(line)),
		functions: indexes(units.functions, ([, inside]) => inside.some((line) => executed.has(line))),
		branches: indexes(units.branches, ([, first]) => executed.has(first))
	};
}

module.exports = { PythonRecorder, pythonUnits, reached };
