// tools/test/mutation/tools/mutation-site/bundle.test.js

/**
 * ==============================================================================
 * MODULE: The Bundle Of A Page
 * DESCRIPTION:
 * A page is built from the sources as they are at that moment. A build is kept for
 * the next page that asks for the same, and never answers for a file that changed,
 * went away or joined a glob.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { bundle } from '../../../../mutation/modules/svelte-site/bundle.mjs';
import { cacheFile } from '../../../../mutation/modules/svelte-site/compile.mjs';
import { ROOT, SITE } from '../../../../mutation/modules/svelte-site/paths.mjs';
import { namedStubs } from '../../../../mutation/modules/svelte-site/stubs.mjs';
import { writeFiles } from '../mutation-ahk/lib/suite.js';
import { rootFolder } from './lib/root-folder.js';

const FOLDER = rootFolder({
	'a.js': 'export const said = Object.keys(import.meta.glob("./parts/*.js"));\nimport "./b.js";',
	'b.js': 'window.b = "first b";',
	'parts/one.js': 'export default 1;'
});

/** The files of a page made of some modules of the folder. */
const built = ({ modules = ['a.js'], stubs = {}, env = {}, ...rest } = {}) =>
	bundle({
		modules: modules.map((name) => path.join(FOLDER, name)),
		stubs: namedStubs(stubs),
		env,
		...rest
	});
/** Runs some work, and tells how many builds it kept. */
async function builds(work) {
	const { renameSync } = fs;
	let count = 0;
	fs.renameSync = (from, to) => {
		if (fs.readFileSync(from, 'utf8').startsWith('{"inputs"')) count += 1;
		return renameSync(from, to);
	};
	try {
		await work();
	} finally {
		fs.renameSync = renameSync;
	}
	return count;
}

test('a page is built once for all that ask the same, again after any edit', async () => {
	const first = await built();
	assert.equal(first['entry.js'].encoding, 'utf8');
	assert.match(first['entry.js'].content, /window\.b = "first b"/, 'as it is read');
	const next = async (change) => {
		change();
		let files;
		const count = await builds(async () => (files = await built()));
		return [count, files['entry.js'].content];
	};
	const [again, same] = await next(() => {});
	assert.deepEqual([again, same], [0, first['entry.js'].content]);
	const edited = await next(() => writeFiles(FOLDER, { 'b.js': 'window.b = "second b";' }));
	assert.equal(edited[0], 1);
	assert.match(edited[1], /second b/);
	const joined = await next(() => writeFiles(FOLDER, { 'parts/two.js': 'export default 2;' }));
	assert.equal(joined[0], 1, 'a new file joins the glob');
	assert.match(joined[1], /parts\/two\.js/);
	const left = await next(() => fs.rmSync(path.join(FOLDER, 'parts/two.js')));
	assert.equal(left[0], 1);
	assert.doesNotMatch(left[1], /parts\/two\.js/);
	assert.equal((await next(() => {}))[0], 0);
	fs.rmSync(path.join(FOLDER, 'b.js'));
	const { error } = console;
	const said = [];
	console.error = (line) => said.push(line);
	try {
		await assert.rejects(built(), /b\.js/);
	} finally {
		console.error = error;
	}
	assert.match(said.join(), /Build failed/);
	writeFiles(FOLDER, { 'b.js': 'window.b = "first b";' });
	assert.equal((await next(() => {}))[0], 1);
});

test('another component, variable, stub or list of modules is another build', async () => {
	const COMPONENT = {
		source:
			'<script>import { env } from "$env/dynamic/public"; import own from "own";</script>{env.A} {own}'
	};
	const asked = {
		component: COMPONENT,
		modules: [],
		// No earlier run of this test asked for the same.
		env: { A: 'x', FOLDER },
		stubs: { own: { default: 1 } }
	};
	const all = [
		asked,
		{ ...asked, component: { source: `${COMPONENT.source}!` } },
		{ ...asked, env: { A: 'y', FOLDER } },
		{ ...asked, stubs: { own: { default: 2 } } },
		{ ...asked, stubs: { ...asked.stubs, other: { default: 2 } } },
		{ ...asked, modules: ['b.js'] }
	];
	const made = await builds(async () => {
		for (const one of all) await built(one);
	});
	assert.equal(made, all.length);
	assert.equal(
		await builds(async () => {
			for (const one of all) await built(one);
		}),
		0
	);
});

test('a script is text, any other file is kept byte for byte', async () => {
	const bytes = Buffer.from([0, 255, 137, 80]);
	writeFiles(FOLDER, {
		'styled.js': 'import "./styled.css"; import "./plain.css";',
		'styled.css': 'p { background: url("./dots.bin#a"); color: red }',
		'plain.css': 'b { color: blue }'
	});
	fs.writeFileSync(path.join(FOLDER, 'dots.bin'), Buffer.concat([bytes, Buffer.alloc(9000, 7)]));
	const files = await built({ modules: ['styled.js'] });
	assert.deepEqual(
		Object.keys(files).filter((name) => name.endsWith('.js')),
		['entry.js']
	);
	for (const [name, { encoding, content }] of Object.entries(files)) {
		if (/\.(?:js|css)$/.test(name)) assert.equal(encoding, 'utf8', name);
		else {
			assert.equal(encoding, 'base64', name);
			assert.deepEqual(Buffer.from(content, 'base64').subarray(0, 4), bytes);
		}
	}
});

test('a file that is refused is said by the name of what refused it', async () => {
	writeFiles(FOLDER, { 'wrong.js': 'import.meta.glob("nowhere/*.js");' });
	await assert.rejects(built({ modules: ['wrong.js'] }), ({ message }) => {
		assert.match(message, /svelte-site-mutation/);
		assert.match(message, /Invalid glob: "nowhere/);
		return true;
	});
});

test('a part loaded later has no style of its own, and no file is written', async () => {
	writeFiles(FOLDER, {
		'later.js': 'import "./plain.css"; export const later = () => import("./part.js");',
		'part.js': 'import "./styled.css"; export default 1;'
	});
	const written = path.join(ROOT, 'dist');
	const stamp = () => (fs.existsSync(written) ? fs.statSync(written).mtimeMs : null);
	const before = stamp();
	const files = await built({ modules: ['later.js'] });
	assert.equal(stamp(), before);
	assert.equal(Object.keys(files).filter((name) => name.endsWith('.css')).length, 1);
});

test('the files of the site a page is made of are told, built or kept', async () => {
	const component = 'lib/components/site/Bar.svelte';
	for (const turn of ['built', 'kept']) {
		const told = new Set();
		globalThis.__siteTrace = (file) => told.add(file);
		try {
			await built({ component, modules: [] });
		} finally {
			delete globalThis.__siteTrace;
		}
		assert.ok(told.has(path.join(SITE, component)), turn);
		assert.ok([...told].every((file) => file.startsWith(SITE + path.sep)));
	}
});

test('what is kept is the page, each of its sources and what its globs matched', async () => {
	await built();
	const modules = [path.join(FOLDER, 'a.js')];
	const kept = JSON.parse(
		fs.readFileSync(cacheFile('bundle', JSON.stringify([null, modules, {}, []])), 'utf8')
	);
	assert.deepEqual(Object.keys(kept), ['inputs', 'globs', 'files']);
	const own = Object.keys(kept.inputs).filter((name) => name.startsWith('reports'));
	const names = own.map((name) => path.basename(name)).sort();
	assert.deepEqual(names, ['a.js', 'b.js', 'one.js']);
	assert.ok(Object.keys(kept.inputs).every((name) => !name.includes('node_modules')));
	assert.ok(Object.values(kept.inputs).every((hash) => /^[0-9a-f]{64}$/.test(hash)));
	const root = path.relative(path.resolve(FOLDER, '../..'), FOLDER);
	assert.deepEqual(kept.globs, {
		[path.join(root, 'a.js')]: [path.join(root, 'parts', 'one.js')]
	});
});
