// tools/test/mutation/tools/mutation-lanes/lib/fake-go.js

/**
 * ==============================================================================
 * MODULE: A Stand-In For The Go Toolchain
 * DESCRIPTION:
 * A command named `go` that answers at once: it lists what a test says, compiles a
 * binary that passes or fails as planned, and notes each thing it was asked. What the
 * lane gives Go, and what it makes of the answers, then shows without any compiler.
 * ==============================================================================
 */

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

import hostBash from '../../../../../lib/host/git-bash.cjs';
import { write } from './repository.js';

/** Why no stand-in can run here, or false. */
export const skip =
	process.platform === 'win32' && 'a script without an ending is no command there';

const TOOL = `#!${process.execPath}
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const args = process.argv.slice(2);
const own = path.dirname(__dirname);
const plan = JSON.parse(fs.readFileSync(path.join(own, 'plan.json'), 'utf8'));
const system = process.env.ERGOPTI_MUTATION_SYSTEM;
const overlay = args.find((arg) => arg.startsWith('-overlay='))?.slice('-overlay='.length);
const texts = overlay && Object.entries(JSON.parse(fs.readFileSync(overlay, 'utf8')).Replace)
	.map(([file, copy]) => [file, fs.readFileSync(copy, 'utf8')]);
const { ERGOPTI_MUTATION_CGO: cgo } = process.env;
fs.appendFileSync(path.join(own, 'asked'), JSON.stringify({ args, cwd: process.cwd(), system, cgo, texts }) + '\\n');
if (plan.broken === args[0]) {
	console.error('no such thing');
	process.exit(1);
}
if (args[0] === 'run') process.stdout.write(JSON.stringify(plan.lists[path.basename(args[2])][system || 'host'] ?? { mutants: [], files: [] }));
if (args[0] === 'test') fs.copyFileSync(path.join(__dirname, 'binary'), args[args.indexOf('-o') + 1]);
if (args[0] === 'tool') process.stdout.write(spawnSync(args[2], args.slice(3), { encoding: 'utf8' }).stdout);
`;

const BINARY = `#!${process.execPath}
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const own = process.env.FAKE_GO;
const args = process.argv.slice(2);
const plan = JSON.parse(fs.readFileSync(path.join(own, 'plan.json'), 'utf8'));
const { tests } = plan;
if (args[0] === '-test.list') {
	console.log(Object.keys(tests).filter((name) => tests[name].folder === process.cwd() || !tests[name].folder).join('\\n') + '\\nok');
	process.exit();
}
const { ERGOPTI_MUTATION_ACTIVE: active, ERGOPTI_MUTATION_REACHED: reached } = process.env;
const limit = spawnSync(${JSON.stringify(hostBash.bashExecutable())}, ['-c', 'ulimit -v'], { encoding: 'utf8' }).stdout.trim();
const scratch = { folder: os.tmpdir(), held: fs.readdirSync(os.tmpdir()) };
fs.appendFileSync(path.join(own, 'ran'), JSON.stringify({ binary: path.basename(process.argv[1]), args, cwd: process.cwd(), active, scratch, limit }) + '\\n');
// A test that gives its scratch file a fixed name, and leaves it.
if (scratch.held.length === 0) fs.writeFileSync(path.join(scratch.folder, 'fixed'), '');
const names = Object.keys(tests).filter((name) => new RegExp(args[0].slice('-test.run='.length)).test(name));
const sites = names.map((name) => tests[name].sites ?? '').join('');
// As the woven code does: a test that reaches nothing writes no file.
if (reached && sites) fs.appendFileSync(reached, sites);
const times = fs.readFileSync(path.join(own, 'ran'), 'utf8').split('\\n').filter((line) => line.includes(args[0].replaceAll('\\\\', '\\\\\\\\'))).length;
const red = names.some((name) => (tests[name].red ?? []).includes(times));
if (red) console.log('red at ' + times);
process.exit(red ? 1 : 0);
`;

/**
 * Gives some work a stand-in: `plan(…)` says what it answers, `asked()` and `ran()` give
 * what the tool and its binaries were asked since the last call.
 * @param {(tool: {folder: string, plan: Function, asked: Function, ran: Function}) => Promise<T>} work
 * @returns {Promise<T>}
 * @template T
 */
export async function withGo(work) {
	const folder = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-fake-go-')));
	write(folder, { 'bin/go': TOOL, 'bin/binary': BINARY, asked: '', ran: '' });
	for (const name of ['go', 'binary']) fs.chmodSync(path.join(folder, 'bin', name), 0o755);
	const before = process.env.PATH;
	process.env.PATH = [path.join(folder, 'bin'), before].join(path.delimiter);
	process.env.FAKE_GO = folder;
	const taken = (name) => () => {
		const text = fs.readFileSync(path.join(folder, name), 'utf8');
		fs.writeFileSync(path.join(folder, name), '');
		return text
			.split('\n')
			.filter(Boolean)
			.map((line) => JSON.parse(line));
	};
	const plan = (content) =>
		fs.writeFileSync(path.join(folder, 'plan.json'), JSON.stringify(content));
	try {
		return await work({ folder, plan, asked: taken('asked'), ran: taken('ran') });
	} finally {
		process.env.PATH = before;
		delete process.env.FAKE_GO;
		fs.rmSync(folder, { recursive: true, force: true });
	}
}
