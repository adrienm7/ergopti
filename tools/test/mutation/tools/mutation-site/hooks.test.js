// tools/test/mutation/tools/mutation-site/hooks.test.js

/**
 * ==============================================================================
 * MODULE: What Node Imports With The Harness
 * DESCRIPTION:
 * The hook resolves and loads the files Vite knows and Node does not, says what is
 * missing as Node says it, and leaves the installed packages alone.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { getCompileCacheDir } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import { pathToFileURL } from 'node:url';

import { CACHE } from '../../../../mutation/modules/svelte-site/compile.mjs';
import { fileAddress, SITE } from '../../../../mutation/modules/svelte-site/paths.mjs';
import '../../../../mutation/modules/svelte-site/index.mjs';
import { rootFolder } from './lib/root-folder.js';

const FOLDER = rootFolder({
	'plain.js': 'export default "plain";',
	'typed.ts': 'export const a: string = "typed"; export default a;',
	'both.js': 'export default "js";',
	'both.ts': 'export default "ts";',
	'folder/index.js': 'export default "index";',
	'data.json': '{"a":1}',
	'page.html': '<p>é</p>',
	'style.css': 'p {}',
	'image.png': '',
	'broken.js': 'import "./nowhere.js";',
	'package/node_modules/one/package.json': '{"name":"one","exports":{".":"./a.js","./*":"./*"}}',
	'package/node_modules/one/a.js': 'export default typeof import.meta.glob;',
	'package/node_modules/one/style.css': 'p {}',
	'package/node_modules/one/data.json': '{"a":1}'
});
let runs = 0;
/** What a module of the folder exports by default after an import. */
async function imported(specifier, { attributes = '', from = '.', names = 'own' } = {}) {
	const file = path.join(FOLDER, from, `run_${(runs += 1)}.js`);
	fs.writeFileSync(
		file,
		`import ${names} from ${JSON.stringify(specifier)}${attributes};\nexport default own;`
	);
	return (await import(pathToFileURL(file).href)).default;
}

test('an ending is found as Vite finds it, the file named first', async () => {
	assert.equal(await imported('./plain'), 'plain');
	assert.equal(await imported('./typed'), 'typed');
	assert.equal(await imported('./typed.js'), 'typed', 'TypeScript names the file it becomes');
	assert.equal(await imported('./both'), 'js');
	assert.equal(await imported('./both.js'), 'js');
	assert.equal(await imported('./folder'), 'index');
	assert.equal(await imported('../plain', { from: 'folder' }), 'plain');
	assert.equal(await imported(path.join(FOLDER, 'plain')), 'plain');
});

test('what is missing is said by the name the file gave', async () => {
	const { message } = await imported('./nowhere').catch((error) => error);
	assert.match(message, /Cannot find module '.*[/\\]nowhere' imported from/);
	await assert.rejects(imported('./broken'), /nowhere\.js/);
	await assert.rejects(imported('no-such-package'), { code: 'ERR_MODULE_NOT_FOUND' });
	const inside = imported('one/hidden/none', { from: 'package' });
	await assert.rejects(inside, { code: 'ERR_MODULE_NOT_FOUND' });
	await assert.rejects(imported('#hotstrings-catalogue/index.json'), {
		code: 'ERR_PACKAGE_IMPORT_NOT_DEFINED'
	});
});

test('a text, a table, a style or an image is a module', async () => {
	assert.equal(await imported('./page.html?raw'), '<p>é</p>');
	assert.equal(await imported('./image.png'), fileAddress(path.join(FOLDER, 'image.png')));
	assert.equal(await imported('./style.css'), '');
	assert.deepEqual(await imported('./data.json'), { a: 1 });
	assert.equal(await imported('./data.json', { names: '{ a as own }' }), 1);
	const attributes = " with { type: 'json' }";
	assert.deepEqual(await imported('./data.json', { attributes }), { a: 1 });
	await assert.rejects(imported('./data.json', { attributes, names: '{ a as own }' }), SyntaxError);
});

test('an installed package runs as it is, but for what Node does not know', async () => {
	const from = 'package';
	assert.equal(await imported('one', { from }), 'undefined');
	assert.equal(await imported('one/style.css', { from }), '');
	assert.equal(await imported('one/data.json?raw', { from }), '{"a":1}');
	await assert.rejects(imported('one/data.json', { from }), {
		code: 'ERR_IMPORT_ATTRIBUTE_MISSING'
	});
});

test('the files of the site are told to who notes them, no other', async () => {
	const told = [];
	globalThis.__siteTrace = (file) => told.push(file);
	try {
		const link = path.join(SITE, 'lib', 'js', 'comparerLink.js');
		assert.equal(typeof (await imported(link, { names: '{ comparerSrc as own }' })), 'function');
		await imported('./plain.js');
		assert.ok(told.includes(link));
		assert.ok(told.every((file) => file.startsWith(SITE + path.sep)));
	} finally {
		delete globalThis.__siteTrace;
	}
});

test('what V8 compiles is kept beside what Svelte compiles', () => {
	assert.ok(getCompileCacheDir().startsWith(path.join(CACHE, 'v8')));
});
