// tools/test/ci_readers/support/false_greens_run.cjs

/**
 * ==============================================================================
 * MODULE: False-Green Command Over Small Trees
 * DESCRIPTION:
 * Runs the command of find-false-greens.cjs over three trees a test plants and a baseline it
 * writes, and keeps what it prints.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const Finder = require('../../find-false-greens.cjs');

const BASELINE = path.join(__dirname, '../../false-greens-baseline.json');
const COUNTS = JSON.parse(fs.readFileSync(BASELINE, 'utf8'));
const EXTENSIONS = { windows: '.ahk', macos: '.lua', linux: '.lua' };

/**
 * Runs the command over three small trees of one test each, and a baseline of its own.
 * @param {{args?: string[], baseline?: string|null, windows?: string|null, macos?: string|null,
 *   linux?: string|null}} [options] The arguments, the baseline's text, null for none, and the
 *   text of the test of each tree, null for none.
 * @returns {{status: number, output: string, written: string|null}}
 */
function run({ args = [], baseline = JSON.stringify(COUNTS), ...texts } = {}) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-false-greens-'));
	const trees = Finder.TREES.map((tree) => ({ ...tree }));
	const [read, exists, write] = [fs.readFileSync, fs.existsSync, fs.writeFileSync];
	const kept = [console.log, console.error];
	const lines = [];
	let written = null;
	try {
		for (const tree of Finder.TREES) {
			tree.dir = path.join(root, tree.name);
			fs.mkdirSync(tree.dir);
			const { [tree.name]: text = '\n' } = texts;
			if (text !== null) write(path.join(tree.dir, `test_a${EXTENSIONS[tree.name]}`), text);
		}
		fs.readFileSync = (file, ...rest) => {
			if (file !== BASELINE) return read(file, ...rest);
			if (baseline === null) throw Object.assign(new Error('no such file'), { code: 'ENOENT' });
			return baseline;
		};
		fs.existsSync = (file) => (file === BASELINE ? baseline !== null : exists(file));
		fs.writeFileSync = (file, text, ...rest) => {
			if (file !== BASELINE) return write(file, text, ...rest);
			written = text;
		};
		console.log = (text) => lines.push(text);
		console.error = (text) => lines.push(text);
		const status = Finder.main(args);
		return { status, output: lines.join('\n'), written };
	} finally {
		[fs.readFileSync, fs.existsSync, fs.writeFileSync] = [read, exists, write];
		[console.log, console.error] = kept;
		Finder.TREES.forEach((tree, at) => Object.assign(tree, trees[at]));
		fs.rmSync(root, { recursive: true, force: true });
	}
}

module.exports = { COUNTS, run };
