// tools/test/mutation/tools/mutation-site/compile.test.js

/**
 * ==============================================================================
 * MODULE: The JavaScript A File Of The Site Becomes
 * DESCRIPTION:
 * A component, a runes module, a text, an image, a table or a type file has to be
 * served as the build serves it, from what stands on the disk at that moment.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import {
	CACHE,
	cacheFile,
	compileFile,
	SCOPE_CLASS,
	sha,
	writeCache
} from '../../../../mutation/modules/svelte-site/compile.mjs';
import { fileAddress, ROOT } from '../../../../mutation/modules/svelte-site/paths.mjs';
import { writeFiles } from '../mutation-ahk/lib/suite.js';
import { rootFolder } from './lib/root-folder.js';

const FOLDER = rootFolder();
const at = (name) => path.join(FOLDER, name);

/** What a file with this text becomes. */
function compiled(name, text, { query = '', client = false } = {}) {
	writeFiles(FOLDER, { [name]: text });
	return compileFile(at(name), query, { client });
}
/** What a module's source exports. */
const exported = async (code) => ({
	...(await import(`data:text/javascript,${encodeURIComponent(code)}`))
});

test('a cached result is kept by all that it depends on, and is whole once it is there', () => {
	const file = cacheFile('a', 'b');
	assert.equal(path.dirname(path.dirname(file)), CACHE);
	assert.equal(path.basename(path.dirname(file)), path.basename(file).slice(0, 2));
	assert.match(path.basename(file), /^[0-9a-f]{64}$/);
	const others = [cacheFile('ab'), cacheFile('a', 'c'), cacheFile('b', 'a'), cacheFile('a')];
	assert.equal(new Set([file, ...others]).size, 5);
	assert.equal(cacheFile('a', 'b'), file);
	const own = at(path.join('deep', 'er', 'kept'));
	writeCache(own, 'first');
	writeCache(own, 'second');
	assert.equal(fs.readFileSync(own, 'utf8'), 'second');
	assert.deepEqual(fs.readdirSync(path.dirname(own)), ['kept'], 'no draft is left');
	assert.equal(sha('a'), 'ca978112ca1bbdcafac231b39a23dc4da786eff8147c4e72b9807785afee48bb');
	assert.equal(
		path.relative(ROOT, CACHE),
		path.join('node_modules', '.cache', 'svelte-site-mutation')
	);
});

test('no result is kept from another harness, nor from other compilers', () => {
	const module = new URL('../../../../mutation/modules/svelte-site/compile.mjs', import.meta.url);
	/** The name of a cached result once a file whose path ends so is another one. */
	const nameWith = (changed) => {
		const script = `import fs from 'node:fs';
const { readFileSync } = fs;
fs.readFileSync = (file, ...rest) => {
	const read = readFileSync(file, ...rest);
	return String(file).endsWith(${JSON.stringify(changed)}) ? read + ' ' : read;
};
const { cacheFile } = await import(${JSON.stringify(module.href)});
console.log(cacheFile('a'));`;
		const { stdout } = spawnSync(process.execPath, ['--input-type=module', '-e', script], {
			encoding: 'utf8'
		});
		return stdout.trim();
	};
	const names = [
		'nothing',
		path.join('svelte-site', 'glob.mjs'),
		path.join('app', 'host.js'),
		...['svelte', 'typescript', 'vite'].map((name) =>
			path.join('node_modules', name, 'package.json')
		)
	].map(nameWith);
	assert.equal(names[0], cacheFile('a'));
	assert.equal(new Set(names).size, names.length);
});

test('a text, an address or a style is a default export', async () => {
	const text = 'a "b"\n`c`';
	const { code, files } = compiled('a.html', text, { query: '?raw' });
	assert.deepEqual([await exported(code), files], [{ default: text }, []]);
	const address = { default: fileAddress(at('a.html')) };
	assert.deepEqual(await exported(compiled('a.html', text, { query: '?url' }).code), address);
	assert.deepEqual(await exported(compiled('a.png', 'x').code), {
		default: fileAddress(at('a.png'))
	});
	assert.deepEqual(await exported(compiled('a.css', 'p {}').code), { default: '' });
	assert.equal(compiled('a.css', 'p {}', { query: '?raw' }).code, 'export default "p {}";');
	for (const [name, query] of [
		['none.png', ''],
		['none.html', '?url']
	])
		assert.throws(() => compileFile(at(name), query, { client: false }), {
			message: `No file ${at(name)}`
		});
});

test('a table is its value, and each key that can be a name', async () => {
	const table = { a: 1, _b: [2], $c: null, 'd-e': 3, '1f': 4, class: 5, await: 6, let: 7, g1: 8 };
	const { code } = compiled('a.json', JSON.stringify(table));
	assert.deepEqual(await exported(code), { default: table, a: 1, _b: [2], $c: null, g1: 8 });
	for (const value of [null, [1, 2], 'text', 5])
		assert.deepEqual(await exported(compiled('b.json', JSON.stringify(value)).code), {
			default: value
		});
});

test('types are left out, the modules stay modules', async () => {
	const text =
		'class A { constructor(readonly a: number) {} }\nexport const b: number = new A(4).a ?? 5;';
	const first = compiled('a.ts', text);
	assert.deepEqual([await exported(first.code), first.files], [{ b: 4 }, []]);
	assert.match(first.code, /\?\? 5/, 'nothing is written for an older engine');
	assert.deepEqual(compiled('b.ts', text), first);
	assert.deepEqual(await exported(compiled('a.ts', 'export const c: string = "d";').code), {
		c: 'd'
	});
	// A kept result is the one that is served.
	fs.writeFileSync(cacheFile('types', text), 'export const kept = 1;');
	assert.equal(compiled('a.ts', text).code, 'export const kept = 1;');
	fs.rmSync(cacheFile('types', text));
});

const COMPONENT =
	'<script>let { a } = $props();</script><enhanced:img src="b.png" alt="c" />' +
	'<enhanced:imgs>{a}</enhanced:imgs><p>d</p><style>p { color: red; }</style>';

test('a component is compiled for the side that asks, its style with it in a page', () => {
	const server = compiled('A.svelte', COMPONENT).code;
	const client = compiled('A.svelte', COMPONENT, { client: true }).code;
	assert.match(server, /svelte\/internal\/server/);
	assert.match(client, /svelte\/internal\/client/);
	assert.match(client, /color: ?red/);
	assert.doesNotMatch(server, /color: ?red/);
	for (const code of [server, client]) {
		assert.match(code, /<img src="b\.png" alt="c"/);
		assert.match(code, /enhanced:imgs/, 'another element keeps its name');
		const name = path.relative(ROOT, at('A.svelte')).split(path.sep).join('/');
		assert.deepEqual([...new Set(code.match(SCOPE_CLASS))], [`svelte-${sha(name).slice(0, 8)}`]);
		assert.doesNotMatch(code, /add_locations|FILENAME/, 'nothing of a development build');
	}
});

test('a component is compiled once, whoever asks', () => {
	const text = '<p>once</p>';
	const own = compiled('Once.svelte', text).code;
	const name = path.relative(ROOT, at('Once.svelte')).split(path.sep).join('/');
	const kept = cacheFile('server', name, text);
	assert.equal(fs.readFileSync(kept, 'utf8'), own);
	fs.writeFileSync(kept, 'export const kept = 1;');
	assert.equal(compiled('Once.svelte', text).code, 'export const kept = 1;');
	fs.rmSync(kept);
});

test('a module of runes is compiled too, a plain one only for its globs', () => {
	const runes = compiled('a.svelte.js', 'let a = $state(1);\nexport const b = () => a++;', {
		client: true
	});
	assert.match(runes.code, /svelte\/internal\/client/);
	for (const name of ['a.js', 'a.mjs', 'a.txt'])
		assert.equal(compiled(name, 'export const a = 1;'), null, name);
	assert.equal(compiled('b.txt', 'import.meta.glob("./a.js")'), null);
	for (const name of ['b.js', 'b.mjs'])
		assert.deepEqual(compiled(name, 'export const a = import.meta.glob("./a.js");').files, [
			at('a.js')
		]);
	const inside = compiled('b.svelte.js', 'export const a = import.meta.glob("./a.js");');
	assert.deepEqual(inside.files, [at('a.js')]);
});

test('a source that stands for no file is taken as it is given', () => {
	const given = (name, source) => compileFile(at(name), '', { client: false, source });
	assert.deepEqual(given('none.js', 'export const a = 1;'), {
		code: 'export const a = 1;',
		files: []
	});
	assert.deepEqual(given('none.js', ''), { code: '', files: [] });
	assert.deepEqual(given('none.js', 'import.meta.glob("./a.js")').files, [at('a.js')]);
	assert.match(given('None.svelte', '<p>given</p>').code, /<p>given<\/p>/);
});
