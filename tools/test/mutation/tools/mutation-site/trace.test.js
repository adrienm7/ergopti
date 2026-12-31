// tools/test/mutation/tools/mutation-site/trace.test.js

/**
 * ==============================================================================
 * MODULE: The Files Of The Site A Test Uses
 * DESCRIPTION:
 * A mutant only meets the tests that used its file: one that is read or imported in
 * any way has to be noted, or its mutants would survive unseen.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { pathToFileURL } from 'node:url';

import { HARNESS, ROOT, SITE } from '../../../../mutation/modules/svelte-site/paths.mjs';
import { inFolder } from '../mutation-ahk/lib/suite.js';

const FILES = fs
	.globSync('lib/js/*.js', { cwd: SITE })
	.sort()
	.map((name) => path.join(SITE, name));

/** What a process that runs a script notes. */
const traced = (script) =>
	inFolder((folder) => {
		const trace = pathToFileURL(path.join(HARNESS, 'trace.mjs')).href;
		const { status, stderr } = spawnSync(
			process.execPath,
			[`--import=${trace}`, '--input-type=module', '-e', script],
			{
				cwd: ROOT,
				encoding: 'utf8',
				env: { ...process.env, SITE_TRACE_FOLDER: folder, COPIES: path.join(folder, 'copies') }
			}
		);
		assert.equal(status, 0, stderr);
		const [name, ...others] = fs.readdirSync(folder).filter((file) => file.endsWith('.json'));
		assert.deepEqual(others, []);
		assert.match(name, /^\d+\.json$/);
		return JSON.parse(fs.readFileSync(path.join(folder, name), 'utf8'));
	});
const named = (files) => files.map((file) => path.relative(ROOT, file)).sort();

test('a file is noted however it is read', async () => {
	const ways = [
		'fs.readFileSync(at(0));',
		'fs.readFile(at(1), () => {});',
		'fs.createReadStream(at(2)).resume();',
		"fs.copyFileSync(at(3), process.env.COPIES + '3');",
		"fs.cpSync(at(4), process.env.COPIES + '4');",
		'await fs.promises.readFile(at(5));',
		'readFileSync(at(6));',
		'await readFile(at(7));',
		'fs.readFileSync(pathToFileURL(at(8)));',
		'fs.readFileSync(path.relative(process.cwd(), at(9)));',
		'fs.readFileSync(at(0));'
	];
	const script = `import fs, { readFileSync } from 'node:fs';
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
const files = ${JSON.stringify(FILES)};
const at = (index) => files[index];
${ways.join('\n')}`;
	assert.ok(FILES.length > 9);
	assert.deepEqual((await traced(script)).sort(), named(FILES.slice(0, 10)));
});

test('a file that is imported, or told by the harness, is noted too', async () => {
	const [first, second] = FILES;
	const script = `import { registerHooks } from 'node:module';
await import(${JSON.stringify(`${pathToFileURL(first).href}?site=0`)}).catch(() => {});
globalThis.__siteTrace(${JSON.stringify(second)});`;
	assert.deepEqual((await traced(script)).sort(), named([first, second]));
});

test('what is outside the site, or no name, is not', async () => {
	const outside = JSON.stringify(path.join(ROOT, 'package.json'));
	const script = `import fs from 'node:fs';
const held = fs.openSync(${outside});
if (fs.readFileSync(${outside}, 'utf8') !== fs.readFileSync(held, 'utf8')) process.exit(3);
await import('node:os');
await import('data:text/javascript,');`;
	assert.deepEqual(await traced(script), []);
});
