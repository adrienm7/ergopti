// tools/test/mutation/tools/mutation-lanes/node-hook.test.js

/**
 * ==============================================================================
 * MODULE: Module Hook of the Node Lane
 * DESCRIPTION:
 * The mutant is served to whoever loads its source, under its name, from
 * wherever a check copied it, and to nothing else.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath, pathToFileURL } from 'node:url';

const HOOK = fileURLToPath(new URL('../../../../mutation/node-hook.cjs', import.meta.url));
const SOURCE = "module.exports = 'real';\n";
const MUTANT = "module.exports = 'mutant';\n";

/** What a process preloading the hook prints for one expression. */
function ask(files, expression, served) {
	const base = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-hook-'));
	try {
		for (const [file, text] of Object.entries(files)) {
			fs.mkdirSync(path.dirname(path.join(base, file)), { recursive: true });
			fs.writeFileSync(path.join(base, file), text);
		}
		const env = { ...process.env, NODE_OPTIONS: '' };
		delete env.ERGOPTI_MUTATION_SERVED;
		if (served) {
			env.ERGOPTI_MUTATION_SERVED = path.join(base, 'served.json');
			fs.writeFileSync(env.ERGOPTI_MUTATION_SERVED, JSON.stringify(served));
		}
		return execFileSync(process.execPath, ['--require', HOOK, '-p', expression], {
			cwd: base,
			env,
			encoding: 'utf8',
			timeout: 20000
		}).trim();
	} finally {
		fs.rmSync(base, { recursive: true, force: true });
	}
}

const SERVED = { name: 'value.js', source: SOURCE, text: MUTANT };

test('a source of that name and text is served mutated, a copy elsewhere too', () => {
	const files = { 'value.js': SOURCE, 'mount/value.js': SOURCE };
	const said = ask(files, "require('./value.js') + require('./mount/value.js')", SERVED);
	assert.equal(said, 'mutantmutant');
});

test('another name or another text is left as it is', () => {
	const files = { 'other.js': SOURCE, 'mount/value.js': "module.exports = 'else';\n" };
	const said = ask(files, "require('./other.js') + require('./mount/value.js')", SERVED);
	assert.equal(said, 'realelse');
});

test('without a mutant to serve every source is its own', () => {
	assert.equal(ask({ 'value.js': SOURCE }, "require('./value.js')"), 'real');
});

test('a module that comes without a source is never replaced', () => {
	const served = { name: 'fs', source: 'null', text: "module.exports = 'mutant';" };
	assert.equal(ask({}, "typeof require('node:fs').readFileSync", served), 'function');
});

test('every script a process loads is written once per load, builtins left out', () => {
	const base = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-hook-log-'));
	try {
		const log = path.join(base, 'loaded');
		const script = path.join(base, 'value.js');
		fs.writeFileSync(script, SOURCE);
		const env = { ...process.env, NODE_OPTIONS: '', ERGOPTI_MUTATION_LOADED: log };
		delete env.ERGOPTI_MUTATION_SERVED;
		const code =
			"require('node:fs'); require('./value.js'); process.stdout.write(`${process.pid}`)";
		const pid = execFileSync(process.execPath, ['--require', HOOK, '-e', code], {
			cwd: base,
			env,
			encoding: 'utf8',
			timeout: 20000
		});
		const rows = fs.readFileSync(log, 'utf8').split('\n').filter(Boolean);
		assert.deepEqual(
			rows.filter((row) => row.includes('value.js')),
			[`${pid}\t${pathToFileURL(fs.realpathSync(script)).href}`]
		);
		assert.ok(rows.every((row) => row.startsWith(`${pid}\tfile:`)));
	} finally {
		fs.rmSync(base, { recursive: true, force: true });
	}
});
