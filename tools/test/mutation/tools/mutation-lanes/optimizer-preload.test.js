// tools/test/mutation/tools/mutation-lanes/optimizer-preload.test.js

/**
 * ==============================================================================
 * MODULE: What The Optimizer's Tests Run With
 * DESCRIPTION:
 * The preload gives a test the mutated source behind a mounted copy, notes the
 * mutants it reaches, and ends it at its first failure: each is seen from the
 * script it is loaded before.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { inTree, PATHS, REPO_PATHS } from './lib/harness-tree.js';

const MOUNT = 'lab.ui/layout_optimizer';
const FILES = {
	[REPO_PATHS]: PATHS,
	[`${MOUNT}/common.js`]: 'mounted',
	[`${MOUNT}/web.js`]: 'mounted',
	[`${MOUNT}/alone.js`]: 'mounted alone',
	[`${MOUNT}/data.json`]: 'mounted data',
	[`${MOUNT}/deep/web.js`]: 'mounted deeper',
	'optimizer/src/common/common.js': 'source of common',
	'optimizer/src/common/data.json': 'source of data',
	'optimizer/src/web/web.js': 'source of web é'
};

/** Runs a script after the preload, from the root of a tree. */
const preloaded = (script, { files = {}, env = {}, name = 'script.cjs' } = {}) =>
	inTree('optimizer.preload.cjs', { ...FILES, ...files, [name]: script }, ({ base, copy }) => {
		const { __STRYKER_ACTIVE_MUTANT__: _, NODE_TEST_CONTEXT: __, ...own } = process.env;
		const reached = path.join(base, 'reached');
		const variables = Object.fromEntries(
			Object.entries(env).map(([key, value]) => [key, value.replace('<reached>', reached)])
		);
		const { status, stdout, stderr } = spawnSync(process.execPath, ['--require', copy, name], {
			cwd: base,
			env: { ...own, ...variables },
			encoding: 'utf8'
		});
		const noted = fs.existsSync(reached) ? fs.readFileSync(reached, 'utf8') : null;
		return { status, stdout, stderr, noted };
	});

const READS = `const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const at = (name) => path.resolve('${MOUNT}', name);
const said = {
	common: fs.readFileSync(at('common.js'), 'utf8'),
	web: fs.readFileSync(at('web.js'), { encoding: 'utf8' }),
	address: fs.readFileSync(pathToFileURL(at('web.js')), 'utf8'),
	relative: fs.readFileSync('${MOUNT}/web.js', 'utf8'),
	bytes: fs.readFileSync(at('web.js')).toString('hex'),
	alone: fs.readFileSync(at('alone.js'), 'utf8'),
	data: fs.readFileSync(at('data.json'), 'utf8'),
	deeper: fs.readFileSync(at('deep/web.js'), 'utf8'),
	open: fs.readFileSync(fs.openSync(at('web.js')), 'utf8')
};
console.log(JSON.stringify(said));
`;

test('a mounted script is read from its package, and nothing else is', () => {
	const { stdout, stderr } = preloaded(READS);
	assert.equal(stderr, '');
	assert.deepEqual(JSON.parse(stdout), {
		common: 'source of common',
		web: 'source of web é',
		address: 'source of web é',
		relative: 'source of web é',
		bytes: Buffer.from('source of web é').toString('hex'),
		alone: 'mounted alone',
		data: 'mounted data',
		deeper: 'mounted deeper',
		open: 'mounted'
	});
});

/** A source as Stryker writes it: what it calls tells the mutants it reaches. */
const instrumented = (end) => `function stryNS_9fa48() { return {}; }
function stryCov_9fa48() {
	globalThis.counted = [...(globalThis.counted ?? []), ...arguments];
}
stryCov_9fa48('4');
stryCov_9fa48('4', '5');
${end}`;
const COVERED = {
	files: {
		[`${MOUNT}/script.js`]: 'mounted',
		'optimizer/src/web/script.js': instrumented('globalThis.counted;'),
		'module.mjs': instrumented('export const counted = globalThis.counted;')
	}
};
const REACHES = `const fs = require('node:fs');
const vm = require('node:vm');
const source = fs.readFileSync('${MOUNT}/script.js', 'utf8');
const alone = vm.runInNewContext(source, {});
const inPage = vm.runInNewContext(source, { process });
import('./module.mjs').then(({ counted }) => console.log(JSON.stringify({ alone, inPage, counted })));
`;

test('the mutants a test reaches are noted, from its pages and from its modules', () => {
	const { stdout, stderr, noted } = preloaded(REACHES, {
		...COVERED,
		env: { MUTATION_COVERAGE: '<reached>' }
	});
	assert.equal(stderr, '');
	assert.deepEqual(
		JSON.parse(stdout),
		{ alone: ['4', '4', '5'] },
		'a page without process counts as it did'
	);
	assert.equal(noted, ',4,5,4,5');
});

test('a test that reaches none notes nothing, and no one is asked without the dry run', () => {
	const none = preloaded('', { env: { MUTATION_COVERAGE: '<reached>' } });
	assert.deepEqual([none.status, none.noted], [0, '']);
	const { stdout, noted } = preloaded(REACHES, COVERED);
	const all = ['4', '4', '5'];
	assert.deepEqual(JSON.parse(stdout), { alone: all, inPage: all, counted: all });
	assert.equal(noted, null);
});

const FAILS = `const test = require('node:test');
const { basename } = require('node:path');
test('first', async () => console.log(basename('a/first')));
test('second', { timeout: 5000 }, async () => {
	await null;
	throw new Error('noticed');
});
test('third', () => console.log('third'));
test.after(() => console.log('after'));
`;

test('under a mutant the first failure ends the file, and says why', () => {
	const { status, stdout, stderr } = preloaded(FAILS, { env: { __STRYKER_ACTIVE_MUTANT__: '4' } });
	assert.equal(status, 1);
	assert.match(stderr, /^Error: noticed\n {4}at /);
	assert.match(stdout, /^first$/m);
	assert.doesNotMatch(stdout, /third|after/);
});

test('without one, or without a failure, every test runs', () => {
	const plain = preloaded(FAILS);
	assert.equal(plain.status, 1);
	assert.match(plain.stdout, /third[^]*after/);
	const passing = FAILS.replace("throw new Error('noticed');", '');
	const green = preloaded(passing, { env: { __STRYKER_ACTIVE_MUTANT__: '4' } });
	assert.equal(green.status, 0);
	assert.match(green.stdout, /^first$[^]*^third$[^]*^after$/m);
});

test('a test keeps the context it is given', () => {
	const script = `require('node:test')('one', (t) => console.log('named ' + t.name + ' ' + (this === globalThis)));`;
	const { stdout } = preloaded(script, { env: { __STRYKER_ACTIVE_MUTANT__: '4' } });
	assert.match(stdout, /^named one false$/m);
});
