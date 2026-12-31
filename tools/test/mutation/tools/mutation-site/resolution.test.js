// tools/test/mutation/tools/mutation-site/resolution.test.js

/**
 * ==============================================================================
 * MODULE: Where An Import Of The Site Leads
 * DESCRIPTION:
 * The names the site's files use, the files a test names and the stubs it gives:
 * each has to lead to one file, or be refused.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import islands from '../../../../build/site/build-site-islands.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import {
	aliased,
	ASSET,
	fileAddress,
	HARNESS,
	inSite,
	KIT_ROUTING_FILE,
	ROOT,
	SITE,
	siteFile,
	splitQuery
} from '../../../../mutation/modules/svelte-site/paths.mjs';
import {
	envModule,
	liveStub,
	namedStubs,
	specialFile,
	stubModule
} from '../../../../mutation/modules/svelte-site/stubs.mjs';
import {
	componentStub,
	recorder,
	snippet
} from '../../../../mutation/modules/svelte-site/values.mjs';

test('the site, the harness and the router of SvelteKit are where they are looked for', () => {
	assert.equal(SITE, path.join(ROOT, repoPaths.rel('site')));
	assert.ok(fs.existsSync(path.join(SITE, 'app.html')));
	assert.ok(fs.existsSync(path.join(HARNESS, 'paths.mjs')));
	assert.match(fs.readFileSync(KIT_ROUTING_FILE, 'utf8'), /export function resolve_route\b/);
});

test('a name is cut at its first question mark', () => {
	assert.deepEqual(splitQuery('./a.html?raw&b?c'), ['./a.html', '?raw&b?c']);
	assert.deepEqual(splitQuery('./a.html'), ['./a.html', '']);
	assert.deepEqual(splitQuery('?raw'), ['', '?raw']);
});

test('a file of the site is named from its folder, with its query', () => {
	const file = path.join(SITE, 'lib', 'a.js');
	for (const name of ['lib/a.js', '#lib/a.js', file]) assert.equal(siteFile(name), file);
	assert.equal(siteFile('#lib/a.js?raw'), `${file}?raw`);
	assert.equal(siteFile('routes/#lib/a'), path.join(SITE, 'routes', '#lib', 'a'));
	assert.deepEqual([file, SITE, `${SITE}-other/a.js`, path.join(SITE, '..', 'a.js')].map(inSite), [
		true,
		false,
		false,
		false
	]);
});

test('an alias leads to its folder or its file, a name of a package is left to Node', () => {
	assert.equal(aliased('#lib'), path.join(SITE, 'lib'));
	assert.equal(aliased('#lib/a/b.js'), path.join(SITE, 'lib', 'a', 'b.js'));
	for (const [name, target] of Object.entries(islands.aliases())) {
		assert.equal(aliased(name), target);
		assert.equal(aliased(`${name}/x`), path.join(target, 'x'));
	}
	for (const name of [
		'#library/a.js',
		'#manifest/paths.json',
		'#site-seo/a.js',
		'./lib/a.js',
		'svelte'
	])
		assert.equal(aliased(name), undefined, name);
});

test('the address of a file is the same in every copy of the repository', () => {
	const at = (...parts) => fileAddress(path.join(ROOT, ...parts));
	assert.equal(at('a', 'b.png'), '/@site/a/b.png');
	assert.equal(at('node_modules', 'x', 'b.png'), '/@site/node_modules/x/b.png');
	assert.equal(
		fileAddress(path.join('/elsewhere', 'node_modules', 'x', 'node_modules', 'y', 'b.png')),
		'/@site/node_modules/y/b.png'
	);
	assert.equal(fileAddress('/node_modules/x.png'), '/@site/node_modules/x.png');
});

test('an image, a font or a download is served by its address, a source is not', () => {
	for (const name of ['a.png', 'a.jpg', 'a.jpeg', 'a.woff2', 'a.keylayout', 'a.ahk'])
		assert.ok(ASSET.test(name), name);
	for (const name of ['a.js', 'a.svelte', 'png', 'a.png.js', 'a.json'])
		assert.ok(!ASSET.test(name), name);
});

test('a stub stands under the file or the name an import resolves to', () => {
	const named = (name) => [...namedStubs({ [name]: 'code' })];
	const link = path.join(SITE, 'lib', 'js', 'tryLink.js');
	for (const name of ['lib/js/tryLink.js', '#lib/js/tryLink.js'])
		assert.deepEqual(named(name), [[link, 'code']]);
	assert.deepEqual(named('lib/js/tryLink.js?raw'), [[`${link}?raw`, 'code']]);
	assert.deepEqual(named('svelte'), [['svelte', 'code']]);
	assert.deepEqual(named('./near.js'), [['./near.js', 'code']]);
	assert.deepEqual(named('#lib/_generated/none.js'), [
		[path.join(SITE, 'lib', '_generated', 'none.js'), 'code']
	]);
	for (const folder of ['lib', '#lib', 'routes', 'static', 'content'])
		assert.throws(() => named(`${folder}/none.js`), {
			message: `Stub of no file: ${folder}/none.js`
		});
});

test('each module of SvelteKit has a stand-in or asks for a stub', () => {
	const stand = (name) => path.join(HARNESS, 'app', name);
	assert.equal(specialFile('$app/environment'), stand('environment.js'));
	assert.equal(specialFile('$app/navigation'), stand('navigation.js'));
	assert.equal(specialFile('$app/paths'), stand('paths.js'));
	assert.equal(specialFile('$app/state'), stand('state.svelte.js'));
	for (const name of ['environment', 'navigation', 'paths', 'state'])
		assert.ok(fs.existsSync(specialFile(`$app/${name}`)));
	assert.throws(() => specialFile('$app/forms'), {
		message: '$app/forms has no stand-in: give openSite() a stub of it'
	});
	assert.equal(specialFile('#lib/a.js'), path.join(SITE, 'lib', 'a.js'));
	assert.equal(specialFile('svelte'), undefined);
});

/** What a module's source exports. */
const exported = (code) => import(`data:text/javascript,${encodeURIComponent(code)}`);

test('the variables of the build are those the test sets', async () => {
	const env = { PUBLIC_A: 'x"y', B: '' };
	const dynamic = await exported(envModule('$env/dynamic/public', env));
	assert.deepEqual({ ...dynamic }, { env });
	const fixed = envModule('$env/static/private', env);
	assert.deepEqual({ ...(await exported(fixed)) }, env);
	assert.equal(fixed.split('\n').length, 2);
	assert.equal(envModule('$environment', env), undefined);
	assert.equal(envModule('./a.js', env), undefined);
});

test('a stub is a module of its exports, read from this process or written out', async () => {
	const stub = { default: 5, 'not a name': 6, list: [1, { a: 2 }] };
	delete stub['not a name'];
	const written = stubModule(stub, null);
	assert.equal(written.svelte, false);
	assert.deepEqual({ ...(await exported(written.code)) }, stub);
	globalThis.stubTable = { default: () => 7, list: stub.list };
	const live = await exported(stubModule(stub, 'globalThis.stubTable').code);
	assert.equal(live.default(), 7);
	assert.equal(live.list, stub.list, 'the very object of the test');
	assert.deepEqual(stubModule('export {};', null), { code: 'export {};', svelte: false });
	const component = componentStub('a');
	assert.deepEqual(stubModule(component, 'table'), { code: component.source, svelte: true });
});

test('the recorders of a stub are functions in this process, its other exports what they are', () => {
	const record = ({ name }) => `made ${name}`;
	const children = snippet('<b/>');
	assert.deepEqual(liveStub({ a: recorder('pick'), b: children, c: 1 }, record), {
		a: 'made pick',
		b: children,
		c: 1
	});
	const component = componentStub('a');
	assert.equal(liveStub(component, record), component);
	assert.equal(liveStub('code', record), 'code');
});
