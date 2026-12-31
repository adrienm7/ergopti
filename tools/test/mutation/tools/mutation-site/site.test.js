// tools/test/mutation/tools/mutation-site/site.test.js

/**
 * ==============================================================================
 * MODULE: The Site A Test Opens In Node
 * DESCRIPTION:
 * What openSite() gives a test: the modules of the site with its page, its base, its
 * variables and its stubs, the markup of a component, and what was called.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';
import { pathToFileURL } from 'node:url';

import { ROOT, SITE } from '../../../../mutation/modules/svelte-site/paths.mjs';
import {
	componentStub,
	openSite,
	recorder,
	snippet,
	svelteStub
} from '../../../../mutation/modules/svelte-site/index.mjs';

/** The text a component of some script and markup renders. */
const shown = async (site, script, markup, ...given) =>
	(await site.render({ source: `<script>${script}</script>${markup}` }, ...given)).html;
/** What an expression of the site's code is, once some imports are made. */
async function valueOf(site, imports, expression) {
	const text = await shown(site, imports, `{JSON.stringify(${expression})}`);
	return JSON.parse(text.replaceAll('&lt;', '<').replaceAll('&amp;', '&'));
}
const PAGE = 'import { page, navigating, updated } from "$app/state";';

test('a page nobody described is the home page, a described one keeps the rest', async () => {
	const all =
		'{ ...page, url: page.url.href, error: page.error, form: page.form ?? "none", ' +
		'data: page.data, params: page.params, route: page.route, state: page.state, status: page.status }';
	const home = {
		data: {},
		error: null,
		form: 'none',
		params: {},
		route: { id: '/' },
		state: {},
		status: 200,
		url: 'https://site.test/'
	};
	assert.deepEqual(await valueOf(openSite(), PAGE, all), home);
	const page = {
		data: { a: 1 },
		error: { message: 'gone' },
		form: { sent: true },
		params: { lang: 'fr' },
		route: { id: '/[lang]' },
		state: { open: true },
		status: 404
	};
	const site = openSite({ page: { ...page, url: '/fr?b#c' } });
	assert.deepEqual(await valueOf(site, PAGE, all), { ...page, url: 'https://site.test/fr?b#c' });
	site.setPage({ url: 'https://other.test/d', status: 500 });
	assert.deepEqual(await valueOf(site, PAGE, all), {
		...home,
		status: 500,
		url: 'https://other.test/d'
	});
	assert.deepEqual(await valueOf(site, PAGE, '[navigating, updated.current]'), [
		{ from: null, to: null, type: null, willUnload: null, delta: null },
		false
	]);
});

test('no new version is ever found', async () => {
	const { updated } = await openSite().import('$app/state');
	assert.equal(await updated.check(), false);
});

test('the flags are those of a published build, in the browser when the site is one', async () => {
	const flags = { building: false, dev: false, version: 'test' };
	const { ...node } = await openSite().import('$app/environment');
	assert.deepEqual(node, { ...flags, browser: false });
	const { ...client } = await openSite({ client: true }).import('$app/environment');
	assert.deepEqual(client, { ...flags, browser: true });
});

test('an address starts at the base of the site', async () => {
	const paths = await openSite({ base: '/dev' }).import('$app/paths');
	assert.deepEqual([paths.base, paths.assets], ['/dev', '']);
	assert.equal(paths.asset('/a/b.png'), '/dev/a/b.png');
	assert.equal(paths.asset('a/b.png'), '/dev/a/b.png');
	assert.equal(paths.resolve('/a/[b]/[...c]', { b: 'd', c: 'e/f' }), '/dev/a/d/e/f');
	assert.equal(paths.resolve('/a'), '/dev/a');
	assert.equal(paths.resolve('a'), '/dev/a');
	assert.throws(() => paths.resolve('/[a]'), { message: 'Missing parameters for route /[a]' });
	assert.equal((await openSite().import('$app/paths')).asset('a'), '/a');
});

test('what the site asks of the router is noted', async () => {
	const site = openSite();
	const { goto, replaceState } = await site.import('$app/navigation');
	assert.equal(await goto('/a', { noScroll: true }), undefined);
	assert.ok(goto('/b') instanceof Promise);
	assert.equal(replaceState('/c', {}), undefined);
	assert.deepEqual(site.calls, [
		{ name: 'goto', args: ['/a', { noScroll: true }] },
		{ name: 'goto', args: ['/b'] },
		{ name: 'replaceState', args: ['/c', {}] }
	]);
	assert.deepEqual(openSite().calls, []);
});

test('the variables of the build are the ones given, each site its own', async () => {
	const imports =
		'import { PUBLIC_A } from "$env/static/public"; import { env } from "$env/dynamic/private";';
	const read = (value) =>
		valueOf(openSite({ env: { PUBLIC_A: value } }), imports, '[PUBLIC_A, env]');
	assert.deepEqual(await read('x'), ['x', { PUBLIC_A: 'x' }]);
	assert.deepEqual(await read('y'), ['y', { PUBLIC_A: 'y' }]);
});

test('a component is rendered with its props, its children, its context and its head', async () => {
	const site = openSite();
	const source =
		'<script>import { getContext } from "svelte"; let { a, onpick, children } = $props();' +
		'const said = onpick("b", 2);</script><svelte:head><title>t</title></svelte:head>' +
		'<p>{a} {said} {getContext("c")}</p>{@render children()}<style>p { top: 0; }</style>';
	const props = { a: 1, onpick: recorder('pick', 'ok'), children: snippet('<b>d</b>') };
	const { html, head, raw } = await site.render({ source }, props, { context: { c: 'e' } });
	assert.deepEqual([html, head], ['<p>1 ok e</p><b>d</b>', '<title>t</title>']);
	assert.match(raw, /<!--.*class="svelte-/s, 'the raw markup keeps what Svelte adds');
	assert.deepEqual(site.calls, [{ name: 'pick', args: ['b', 2] }]);
	assert.equal(await shown(site, '', 'plain'), 'plain');
	await assert.rejects(openSite({ client: true }).render({ source }), {
		message: 'render() needs a site opened without client: true'
	});
});

test('a component of the site is rendered by its name', async () => {
	const { html } = await openSite().render('lib/components/site/Bar.svelte', {
		name: 'A',
		share: 40,
		value: '4'
	});
	assert.match(html, /--share: 40%/);
});

const LINK = 'lib/js/tryLink.js';

test('a stub answers for a module, however the site names it', async () => {
	const forms = [
		[LINK, '#lib/js/tryLink.js'],
		[`#${LINK}`, './lib/js/tryLink.js'],
		[LINK, './routes/../lib/js/tryLink.js'],
		[`${LINK}?raw`, './lib/js/tryLink.js?raw'],
		[`${LINK}?raw`, '#lib/js/tryLink.js?raw'],
		['#lib/_generated/none.js', './lib/_generated/none.js'],
		['./facts.json', './facts.json'],
		['some.svelte', 'some.svelte'],
		['some-package/part', 'some-package/part'],
		['$app/forms', '$app/forms']
	];
	for (const [name, asked] of forms) {
		const site = openSite({ stubs: { [name]: { default: 'stubbed' } } });
		assert.equal(await valueOf(site, `import own from "${asked}";`, 'own'), 'stubbed', asked);
	}
	const other = openSite({ stubs: { [`${LINK}?raw`]: { default: 'stubbed' } } });
	const word = 'import { TRY_DEFAULT_LAYOUT as own } from "#lib/js/tryLink.js";';
	assert.equal(await valueOf(other, word, 'own'), 'ergopti', 'the module itself is not the text');
});

test('a stub of a package is for the site, never for the modules that stand for SvelteKit', async () => {
	const onMount = () => {
		throw new Error('the stub');
	};
	const site = openSite({ stubs: { svelte: { onMount } } });
	const { afterNavigate } = await site.import('$app/navigation');
	assert.doesNotThrow(() => afterNavigate(() => {}));
	const source = '<script>import { onMount } from "svelte"; onMount(() => {});</script>';
	await assert.rejects(site.render({ source }), { message: 'the stub' });
});

test('a stub is a table, a source, a component or a recorder', async () => {
	const live = { default: () => 'live', pick: recorder('pick', 7) };
	const site = openSite({
		stubs: {
			one: live,
			two: 'export default "code";',
			three: svelteStub('<i>three</i>'),
			four: componentStub('four')
		}
	});
	const script =
		'import one, { pick } from "one"; import two from "two"; import Three from "three"; import Four from "four";';
	assert.equal(
		await shown(site, script, '{one()} {two} {pick("a")} <Three /><Four b={1}>c</Four>'),
		'live code 7 <i>three</i><site-stub data-stub="four" data-props="{&quot;b&quot;:1}">c</site-stub>'
	);
	assert.deepEqual(site.calls, [{ name: 'pick', args: ['a'] }]);
	assert.equal((await site.import('two')).default, 'code', 'a test may import it too');
});

test('a module of the site has a state of its own in each site', async () => {
	const [first, second] = [openSite(), openSite()];
	const [one, again, two] = [
		await first.import(LINK),
		await first.import(`#${LINK}`),
		await second.import(LINK)
	];
	assert.equal(one.layoutSrc, again.layoutSrc);
	assert.notEqual(one.layoutSrc, two.layoutSrc);
	const direct = await import(pathToFileURL(path.join(SITE, LINK)).href);
	assert.notEqual(direct.layoutSrc, one.layoutSrc);
	assert.equal(direct.TRY_DEFAULT_LAYOUT, 'ergopti');
	const read = await first.import(`${LINK}?raw`);
	assert.match(read.default, /^\/\/ .*tryLink\.js\n/);
	const root = path.relative(ROOT, SITE).split(path.sep).join('/');
	assert.equal(
		(await first.import(path.posix.join('static', 'favicon.ico?url'))).default,
		`/@site/${root}/static/favicon.ico`
	);
});

test('a site for the browser runs the browser side of its packages', async () => {
	const count = {
		source:
			'<script module>import { flushSync } from "svelte"; let a = $state(1); let seen = [];' +
			'export const run = () => { const stop = $effect.root(() => { $effect(() => { seen.push(a); }); });' +
			' flushSync(); a = 2; flushSync(); stop(); return seen; };</script>'
	};
	const stubs = { counting: svelteStub(count.source) };
	assert.deepEqual((await openSite({ client: true, stubs }).import('counting')).run(), [1, 2]);
});
