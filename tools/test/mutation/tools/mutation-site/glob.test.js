// tools/test/mutation/tools/mutation-site/glob.test.js

/**
 * ==============================================================================
 * MODULE: The Files A Glob Of The Site Loads
 * DESCRIPTION:
 * A module that calls `import.meta.glob` gets the table Vite would write: the right
 * files, under the right keys, loaded at once or on demand. Under a mutant of its
 * arguments, it gets the table of the mutated call.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { pathToFileURL } from 'node:url';

import { expandGlobs } from '../../../../mutation/modules/svelte-site/glob.mjs';
import { ROOT, SITE } from '../../../../mutation/modules/svelte-site/paths.mjs';
import { rootFolder } from './lib/root-folder.js';

const module = (name) => `export default 'default of ${name}'; export const word = '${name}';`;
const FOLDER = rootFolder({
	'lib/a.js': module('a'),
	'lib/b.js': module('b'),
	'lib/b.test.js': module('b.test'),
	'lib/.hidden.js': module('hidden'),
	'lib/deep/c.js': module('c'),
	'lib/deep/er/d.js': module('d'),
	'lib/deep/er/folder.js/e.js': module('e'),
	'lib/note.md': 'a note',
	'other/f.js': module('f'),
	'other/a+b.js': module('a+b'),
	'other/a-b.js': module('a-b'),
	'lib/.deep/g.js': module('g')
});
const FROM_ROOT = `/${path.relative(ROOT, FOLDER).split(path.sep).join('/')}`;
const IMPORTER = path.join(FOLDER, 'lib', 'x.js');

/** The module that some code becomes, run with some names in reach. */
async function run(code, names = {}) {
	const file = path.join(
		FOLDER,
		`run_${Object.keys(names).length}_${(run.count = (run.count ?? 0) + 1)}.mjs`
	);
	globalThis.globNames = names;
	const head = Object.keys(names).map((name) => `const ${name} = globalThis.globNames.${name};`);
	fs.writeFileSync(file, `${head.join('')}${expandGlobs(code, IMPORTER).code}`);
	return import(pathToFileURL(file).href);
}

/** What `import.meta.glob(…)` gives for some arguments, each file by what it loads. */
async function loaded(args) {
	const { table } = await run(`export const table = import.meta.glob(${args});`);
	const values = await Promise.all(
		Object.entries(table).map(async ([key, value]) => [
			key,
			typeof value === 'function' ? await value() : value
		])
	);
	return Object.fromEntries(values);
}
const keys = async (globs) => Object.keys(await loaded(globs));

test('the files of a pattern are named from the module that asks, in order', async () => {
	assert.deepEqual(await keys("'./*.js'"), ['./a.js', './b.js', './b.test.js']);
	assert.deepEqual(await keys("'./**/*.js'"), [
		'./a.js',
		'./b.js',
		'./b.test.js',
		'./deep/c.js',
		'./deep/er/d.js',
		'./deep/er/folder.js/e.js'
	]);
	assert.deepEqual(await keys("'../other/*.js'"), [
		'../other/a+b.js',
		'../other/a-b.js',
		'../other/f.js'
	]);
	assert.deepEqual(await keys("['../other/f.js', './a.js', './*a.js']"), [
		'./a.js',
		'../other/f.js'
	]);
	assert.deepEqual(await keys("'./none/*.js'"), []);
	assert.deepEqual(await keys("'./.hidden.js'"), ['./.hidden.js'], 'a hidden file is named whole');
});

test('as soon as one is not, they are all named from the root', async () => {
	const root = (...names) => names.map((name) => `${FROM_ROOT}/${name}`);
	assert.deepEqual(await keys(`'${FROM_ROOT}/lib/deep/*.js'`), root('lib/deep/c.js'));
	assert.deepEqual(
		await keys(`['./a.js', '${FROM_ROOT}/other/f.js']`),
		root('lib/a.js', 'other/f.js')
	);
	const source = path.relative(ROOT, SITE).split(path.sep).join('/');
	const { code, files } = expandGlobs(
		"export const table = import.meta.glob('#lib/js/tryLink.js');",
		IMPORTER
	);
	assert.match(code, new RegExp(`"/${source}/lib/js/tryLink\\.js": \\(\\) => import`));
	assert.deepEqual(files, [path.join(SITE, 'lib', 'js', 'tryLink.js')]);
	const anywhere = `**/${path.basename(FOLDER)}/other/f.js`;
	assert.deepEqual(await loaded(`'${anywhere}', { eager: true, import: 'word' }`), {
		[`${FROM_ROOT}/other/f.js`]: 'f'
	});
});

test('a pattern that excludes takes its files away, and nothing else', async () => {
	const without = async (...excluded) =>
		(await keys(JSON.stringify(['./**/*.js', ...excluded.map((one) => `!${one}`)]))).map((key) =>
			path.basename(key, '.js')
		);
	const all = ['a', 'b', 'b.test', 'c', 'd', 'e'];
	const but = (...names) => all.filter((name) => !names.includes(name));
	assert.deepEqual(await without('./*.test.js'), but('b.test'));
	assert.deepEqual(await without('**/?.js'), ['b.test']);
	assert.deepEqual(await without('./?.js'), but('a', 'b'));
	assert.deepEqual(await without('./deep/*'), but('c'));
	assert.deepEqual(await without('./deep/**'), but('c', 'd', 'e'));
	assert.deepEqual(await without('./**/d.js'), but('d'));
	assert.deepEqual(await without('./deep/**/c.js'), but('c'));
	assert.deepEqual(await without('./bxtest.js', './b.test', './.js'), all, 'a dot is a dot');
	assert.deepEqual(await keys("['../other/*.js', '!../other/a+b.js']"), [
		'../other/a-b.js',
		'../other/f.js'
	]);
});

test('a file is loaded on demand or at once, whole or by one of its names', async () => {
	const { table } = await run("export const table = import.meta.glob('./a.js');");
	assert.equal(typeof table['./a.js'], 'function');
	assert.equal((await table['./a.js']()).word, 'a');
	const eager = await run("export const table = import.meta.glob('./*.js', { eager: true });");
	assert.equal(eager.table['./b.js'].word, 'b');
	assert.deepEqual(await loaded("'./?.js', { import: 'default' }"), {
		'./a.js': 'default of a',
		'./b.js': 'default of b'
	});
	assert.deepEqual(await loaded("'./a.js', { eager: true, import: 'word' }"), { './a.js': 'a' });
});

/** The names a call's files are imported by. */
const imported = (args) =>
	[...expandGlobs(`import.meta.glob(${args})`, IMPORTER).code.matchAll(/import\("([^"]+)"\)/g)].map(
		([, name]) => path.posix.relative(FOLDER.split(path.sep).join('/'), name)
	);

test('a query goes with each file, however it is written', () => {
	for (const query of ["'?raw'", "'raw'", "{ raw: '' }"])
		assert.match(imported(`'./note.md', { query: ${query} }`)[0], /^lib\/note\.md\?raw=?$/);
	assert.deepEqual(imported("'./a.js', { query: { a: 1, b: 'c' } }"), ['lib/a.js?a=1&b=c']);
	assert.deepEqual(imported("'./a.js', { query: '' }"), ['lib/a.js']);
	assert.deepEqual(imported("'./a.js'"), ['lib/a.js']);
	assert.deepEqual(imported("'./note.md', { query: '?url' }"), ['lib/note.md?url']);
	for (const query of ["'?rawer'", "''", "'?a&raw'"])
		assert.throws(
			() => imported(`'./note.md', { query: ${query} }`),
			/^Error: No loader for \.\/note\.md/
		);
});

test('a module without a glob is left alone, and one with several has each', async () => {
	const spaced = await run("export const table = import.meta.glob ('./a.js');");
	assert.deepEqual(Object.keys(spaced.table), ['./a.js']);
	assert.deepEqual(expandGlobs('let a = `broken', IMPORTER), {
		code: 'let a = `broken',
		files: []
	});
	const code = `// import.meta.glob is read by the build.
export const own = { glob: (name) => name };
export const said = own.glob('./a.js');
export const first = Object.keys(import.meta.glob('./deep/*.js', { eager: true }));
export const second = import.meta.glob('./?.js', { eager: true, import: 'word' });
export const both = import.meta.glob('./a.js', { eager: true, import: 'word' });`;
	const { said, first, second, both } = await run(code);
	assert.deepEqual([said, first], ['./a.js', ['./deep/c.js']]);
	assert.deepEqual([second, both], [{ './a.js': 'a', './b.js': 'b' }, { './a.js': 'a' }]);
	assert.deepEqual(
		expandGlobs(code, IMPORTER).files,
		['a.js', 'b.js', path.join('deep', 'c.js')].map((name) => path.join(FOLDER, 'lib', name))
	);
});

test('a pattern that leads nowhere is refused as Vite refuses it', () => {
	for (const [args, pattern] of [
		["'a.js'", 'a.js'],
		["['./a.js', '!a.js']", 'a.js'],
		["''", '']
	])
		assert.throws(() => expandGlobs(`import.meta.glob(${args})`, IMPORTER), {
			message: `Invalid glob: "${pattern}" (it must start with '/', './', '../' or an alias)`
		});
	assert.throws(() => expandGlobs('import.meta.glob()', IMPORTER), TypeError);
});

test('each mutant of the arguments has its own table, and fails only as it runs', async () => {
	const switched = (id, mutated, original) =>
		`stryMutAct_9fa48("${id}") ? ${mutated} : (stryCov_9fa48("${id}"), ${original})`;
	const call = `import.meta.glob(${switched(1, '""', '"./*.js"')}, {
		eager: ${switched(2, 'false', 'true')}, // at once
		import: ${switched(3, '""', '"word"')}
		// the end
	} // and this
	)`;
	const under = async (active) => {
		const { made } = await run(`export const made = () => ${call};`, {
			stryMutAct_9fa48: (id) => id === active,
			stryCov_9fa48: () => true
		});
		return made;
	};
	const all = { './a.js': 'a', './b.js': 'b', './b.test.js': 'b.test' };
	assert.deepEqual((await under(undefined))(), all);
	assert.deepEqual((await under('7'))(), all, 'the mutant of another place');
	assert.throws(await under('1'), /Invalid glob: ""/);
	assert.equal(await (await under('2'))()['./a.js'](), 'a');
	assert.equal((await under('3'))()['./a.js'].default, 'default of a');
});
