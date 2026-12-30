// tools/test/mutation/tools/mutation-site/page.test.js

/**
 * ==============================================================================
 * MODULE: The Page A Test Opens In Chromium
 * DESCRIPTION:
 * A component or some scripts of the site run in a page that asks nothing of the
 * network: its props, its events, its router and its answers are the test's.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import {
	componentStub,
	openSite,
	recorder,
	snippet,
	svelteStub
} from '../../../../mutation/modules/svelte-site/index.mjs';
import { HARNESS } from '../../../../mutation/modules/svelte-site/paths.mjs';
import { skip } from './lib/browser-here.js';
import { ranInPage } from './lib/page-coverage.js';
import { rootFolder } from './lib/root-folder.js';

if (!skip)
	ranInPage(
		fs.readdirSync(path.join(HARNESS, 'app')).map((name) => path.join(HARNESS, 'app', name))
	);

/** Gives some work a view, closed once it is done. */
async function withView(opening, work) {
	const view = await opening;
	try {
		return await work(view);
	} finally {
		await view.close();
	}
}

const COUNTER = {
	source:
		'<script>let { count = $bindable(0), more, onpick, ...rest } = $props();' +
		'const keys = $derived(Object.keys(rest).join()); let button;</script>' +
		'<button bind:this={button} onclick={(event) => { count += 1; more = 5; onpick?.(event, button, () => 1, [button], { a: event }, count, null, new Date(0)); }}>' +
		'{count} {keys} {"rest" in rest} {more}</button>'
};

test('the props of a component live, and what it binds comes back', { skip }, () =>
	withView(
		openSite().mount(COUNTER, { count: 1, rest: true, more: 2, onpick: recorder('pick') }),
		async (view) => {
			assert.equal(await view.html(), '<button>1 rest true 2</button>');
			await view.page.click('button');
			assert.equal(await view.html(), '<button>2 rest true 5</button>');
			assert.deepEqual(await view.calls('pick'), [
				[
					'[Event click]',
					'[Node button]',
					'[Function]',
					['[Node button]'],
					{ a: '[Event click]' },
					2,
					null,
					new Date(0)
				]
			]);
			assert.deepEqual(await view.props(), { count: 2, more: 2, rest: true, onpick: '[Function]' });
			await view.update({ count: 7, other: 1 });
			assert.equal(await view.html(), '<button>7 rest,other true 2</button>');
			assert.deepEqual(await view.calls('none'), []);
			assert.equal((await view.calls())[0].name, 'pick');
			await view.unmount();
			assert.equal(await view.html(), '');
		}
	)
);

test('a component is mounted where the test says, with its context and children', { skip }, () => {
	const source =
		'<script>import { getContext } from "svelte"; let { children } = $props(); const { a } = getContext("own");</script>{a.b}{@render children()}';
	return withView(
		openSite().mount(
			{ source },
			{ children: snippet('<b>c</b>') },
			{ html: '<main><i></i></main>', target: 'main', context: { own: { a: { b: 'd' } } } }
		),
		async (view) => {
			assert.equal(await view.html(), '<i></i>d<b>c</b>');
			assert.equal(await view.html('i'), '');
			assert.equal(await view.html('#site-root'), '');
		}
	);
});

test('a recorder gives its result, a stub stands in the page', { skip }, () => {
	const site = openSite({
		env: { PUBLIC_A: 'x' },
		base: '/dev',
		stubs: {
			'lib/js/tryLink.js': { TRY_DEFAULT_LAYOUT: 'stubbed', pick: recorder('pick', 7) },
			'#lib/components/site/Bar.svelte': componentStub('bar'),
			own: svelteStub('<i>own</i>'),
			'$app/forms': { enhance: (a) => a * 2 }
		}
	});
	const source = `<script>
	import { TRY_DEFAULT_LAYOUT as a, pick } from './lib/js/tryLink.js';
	import { TRY_DEFAULT_LAYOUT as b } from '#lib/js/tryLink.js';
	import Bar from '#lib/components/site/Bar.svelte';
	import Own from 'own';
	import { enhance } from '$app/forms';
	import { PUBLIC_A } from '$env/static/public';
	import { env } from '$env/dynamic/public';
	import { asset } from '$app/paths';
	import { browser } from '$app/environment';
	import text from './params.js?raw';
</script>{a} {b} {pick(1)} {enhance(4)} {PUBLIC_A} {env.PUBLIC_A} {asset('z')} {browser} {text.length > 9}<Bar c={1} /><Own />`;
	return withView(site.mount({ source }), async (view) => {
		assert.equal(
			await view.html(),
			'stubbed stubbed 7 8 x x /dev/z true true<site-stub data-stub="bar" data-props="{&quot;c&quot;:1}"></site-stub><i>own</i>'
		);
		assert.deepEqual(await view.calls('pick'), [[1]]);
	});
});

test('the router of a page plays the moves of the test', { skip }, () => {
	const source = `<script>
	import { page } from '$app/state';
	import { afterNavigate, goto } from '$app/navigation';
	let seen = $state([]);
	afterNavigate(({ type, to, willUnload }) => { window.heard = [...(window.heard ?? []), willUnload]; seen = [...seen, type + ' ' + (to?.route?.id ?? to?.status)]; });
</script><button onclick={() => goto('/x')}>{page.route.id} {page.url.pathname} {page.status}</button>{seen.join()}`;
	const site = openSite({ page: { url: '/a', route: { id: '/[a]' }, status: 201 } });
	return withView(site.mount({ source }), async (view) => {
		assert.equal(await view.html(), '<button>/[a] /a 201</button>enter /[a]');
		assert.equal(view.page.url(), 'https://site.test/a');
		await view.navigate({ type: 'link', to: { status: 3 } });
		await view.setPage({ url: '/b', status: 404 });
		assert.equal(await view.html(), '<button>/[a] /b 404</button>enter /[a],link 3');
		await view.setPage({ route: { id: '/c' } });
		assert.match(await view.html(), /^<button>\/c \/a 201</, 'the page the site was opened on');
		await view.page.click('button');
		assert.deepEqual(await view.calls('goto'), [['/x']]);
		await view.navigate({ type: 'none' }, 'beforeNavigate');
		await view.unmount();
		await view.navigate({ type: 'link', to: null });
		assert.equal(await view.html(), '');
		// It left with the component: the first arrival and one move are all it heard.
		assert.deepEqual(await view.page.evaluate(() => window.heard), [false, undefined]);
	});
});

test('the page of a site without a router takes a move and a page too', { skip }, () =>
	withView(openSite().mount({ source: '<p>a</p>' }), async (view) => {
		await view.navigate({ type: 'link' });
		await view.setPage({ status: 404 });
		assert.equal(await view.html(), '<p>a</p>');
	})
);

test('scripts run in the page in their order, their exports in reach', { skip }, () => {
	const folder = rootFolder({
		'first.js':
			'window.order = ["first"]; export const a = document.querySelector("p").textContent;',
		'second.js': 'window.order.push("second"); export default 2;'
	});
	const modules = [`${folder}/first.js`, `${folder}/second.js`];
	return withView(openSite().open({ modules, html: '<p>b</p>' }), async (view) => {
		assert.deepEqual(
			await view.page.evaluate(
				(names) => [
					window.order,
					window.__site.modules[names[0]].a,
					window.__site.modules[names[1]].default,
					window.__site.component,
					document.title,
					document.documentElement.lang,
					document.compatMode,
					document.characterSet
				],
				modules
			),
			[['first', 'second'], 'b', 2, null, 'test', 'en', 'CSS1Compat', 'UTF-8']
		);
		assert.match(await view.html(), /^<p>b<\/p><script /);
	});
});

const ASKS = `(async (names) => {
	const said = {};
	for (const name of names) {
		const got = await fetch(name, { method: name.includes('post') ? 'POST' : 'GET' }).catch(() => null);
		said[name] = got && [got.status, got.headers.get('content-type'), await got.text()];
	}
	return said;
})`;

test('the test answers each address, and any other is not found', { skip }, () => {
	const routes = {
		'/text': 'a text',
		'/json': { json: { a: 1 } },
		'/null': { json: null, status: 201, contentType: 'text/x' },
		'/body': { status: 418, contentType: 'text/css', body: 'p {}' },
		'/asked?a=1': 'never by its query',
		'https://site.test/whole?b=2': 'by its whole address',
		'/called/post': async (request) => ({ json: request.method() }),
		'/word': () => 'a word',
		'/gone': () => 'abort',
		'/abort': 'abort',
		'https://other.test/x': { body: 'elsewhere', headers: { 'access-control-allow-origin': '*' } }
	};
	const asked = [
		'/text',
		'/json',
		'/null',
		'/body',
		'/asked?a=1',
		'/text?c',
		'/whole?b=2',
		'/called/post',
		'/word',
		'/gone',
		'/abort',
		'/@bundle/none.js',
		'https://other.test/x'
	];
	return withView(openSite().open({ routes }), async (view) => {
		assert.deepEqual(view.requests, [], 'the page itself is no request');
		const said = await view.page.evaluate(`${ASKS}(${JSON.stringify(asked)})`);
		assert.deepEqual(said, {
			'/text': [200, null, 'a text'],
			'/json': [200, 'application/json', '{"a":1}'],
			'/null': [201, 'text/x', 'null'],
			'/body': [418, 'text/css', 'p {}'],
			'/asked?a=1': [404, null, 'Not found'],
			'/text?c': [200, null, 'a text'],
			'/whole?b=2': [200, null, 'by its whole address'],
			'/called/post': [200, 'application/json', '"POST"'],
			'/word': [200, null, 'a word'],
			'/gone': null,
			'/abort': [200, null, 'abort'],
			'/@bundle/none.js': [404, null, 'Not found'],
			'https://other.test/x': [200, null, 'elsewhere']
		});
		assert.deepEqual(view.requests[0], { method: 'GET', url: 'https://site.test/text' });
		assert.deepEqual(view.requests[7], { method: 'POST', url: 'https://site.test/called/post' });
		assert.equal(view.requests.length, asked.length - 1);
	});
});

test('a page may answer for its own address, and lead to another', { skip }, () => {
	const routes = {
		'/a': {
			contentType: 'text/html',
			body: '<script>window.__site = { modules: {} };</script><p>own</p>'
		}
	};
	return withView(openSite().open({ url: '/a', routes }), async (view) => {
		assert.equal(await view.html('p'), 'own');
		const answer = await view.page.goto('https://site.test/other');
		assert.equal(answer.status(), 404);
	});
});

test('a page is set up before its scripts: clock, globals and browser', { skip }, () =>
	withView(
		openSite().open({
			init: () => (window.early = typeof window.__siteHosts),
			clock: new Date('2020-02-03T04:05:06Z'),
			timeout: 1500,
			browser: { viewport: { width: 321, height: 200 }, locale: 'fr-FR' }
		}),
		async (view) => {
			assert.deepEqual(
				await view.page.evaluate(() => [
					window.early,
					new Date().getUTCFullYear(),
					innerWidth,
					navigator.language
				]),
				['object', 2020, 321, 'fr-FR']
			);
			await assert.rejects(view.page.click('#none'), /Timeout 1500ms exceeded/);
		}
	)
);

test('the page is told the active mutant of the process', { skip }, async () => {
	const name = '__STRYKER_ACTIVE_MUTANT__';
	const before = process.env[name];
	process.env[name] = '41';
	try {
		await withView(openSite().open(), async (view) => {
			assert.deepEqual(await view.page.evaluate(() => window.__stryker__), { activeMutant: '41' });
		});
	} finally {
		if (before === undefined) delete process.env[name];
		else process.env[name] = before;
	}
});

test('a page has nothing the test did not give it', { skip }, () =>
	withView(openSite().open(), async (view) => {
		assert.match(await view.html(), /^<script type="module"/);
		assert.deepEqual(
			await view.page.evaluate(() => [...document.querySelectorAll('link')].map(({ rel }) => rel)),
			['icon'],
			'the empty icon alone, for which Chrome asks nobody'
		);
		await view.close();
		assert.ok(view.page.isClosed());
	})
);

test('a stub of Svelte is for the site, never for what opens the page', { skip }, () => {
	const stubs = { svelte: { onMount: () => 'stubbed' } };
	const source = '<script>import { onMount } from "svelte";</script>{onMount()}';
	return withView(openSite({ stubs }).mount({ source }), async (view) => {
		assert.equal(await view.html(), 'stubbed');
	});
});

test('a file only a build writes may be stubbed by its place', { skip }, () => {
	const site = openSite({
		stubs: {
			'lib/_generated/none.js': { default: 'code' },
			'lib/_generated/none.txt?raw': { default: 'text' },
			'./facts.json': { default: 'facts' }
		}
	});
	const source =
		'<script>import a from "./lib/_generated/none.js"; import b from "./lib/_generated/none.txt?raw"; import c from "./facts.json";</script>{a} {b} {c}';
	return withView(site.mount({ source }), async (view) => {
		assert.equal(await view.html(), 'code text facts');
	});
});

test('a page is English and at the hour of Greenwich unless the test says so', { skip }, () =>
	withView(openSite().open(), async (view) => {
		const here = () => [
			navigator.language,
			Intl.DateTimeFormat().resolvedOptions().timeZone,
			typeof window.__stryker__,
			window.__siteHosts[0].client
		];
		assert.deepEqual(await view.page.evaluate(here), ['en-US', 'UTC', 'undefined', true]);
	})
);

test('a style of the site reaches the page, with the files it names', { skip }, () => {
	const folder = rootFolder({
		'a.css': 'p { color: rgb(1, 2, 3); background: url(./big.svg), url(./big.json) }',
		'a.js':
			'import "./a.css"; import "./b.css"; import picture from "./b.png"; export default picture;',
		'b.css': '',
		'b.png': 'x',
		'big.json': JSON.stringify('x'.repeat(9000)),
		'big.svg': `<svg xmlns="http://www.w3.org/2000/svg">${'<g/>'.repeat(3000)}</svg>`
	});
	const modules = [`${folder}/a.js`];
	return withView(openSite().open({ modules, html: '<p>b</p>' }), async (view) => {
		const picture = await view.page.evaluate(
			(name) => window.__site.modules[name].default,
			modules[0]
		);
		assert.match(picture, /^\/@site\/reports\/site-harness-[^/]+\/b\.png$/);
		assert.equal(
			await view.page.evaluate(() => getComputedStyle(document.querySelector('p')).color),
			'rgb(1, 2, 3)'
		);
		const served = await view.page.evaluate(async () => {
			const names = performance.getEntriesByType('resource').map(({ name }) => name);
			const answers = await Promise.all(names.map((name) => fetch(name)));
			return answers.map(({ status, headers, url }) => [
				url.replace(/-[^-]*\./, '.').replace(/.*\//, ''),
				status,
				headers.get('content-type')
			]);
		});
		assert.deepEqual(served.sort(), [
			['big.json', 200, 'application/json'],
			['big.svg', 200, 'image/svg+xml'],

			['entry.js', 200, 'text/javascript'],
			['style.css', 200, 'text/css']
		]);
	});
});

test('an error of a page fails its test, unless it is expected', { skip }, async () => {
	const folder = rootFolder({ 'broken.js': 'throw new Error("at once");' });
	const modules = [`${folder}/broken.js`];
	await assert.rejects(openSite().open({ modules }), ({ message, cause }) => {
		assert.equal(message, 'The scripts of the page did not run to their end');
		assert.equal(cause.message, 'at once');
		return true;
	});
	const view = await openSite().open({ modules, allowErrors: true });
	assert.deepEqual(
		view.errors.map(({ message }) => message),
		['at once']
	);
	await view.close();
	await view.close();
	const late = await openSite().open();
	const thrown = late.page.waitForEvent('pageerror');
	await late.page.evaluate(() => {
		setTimeout(() => {
			throw new Error('late');
		});
	});
	await thrown;
	await assert.rejects(late.close(), ({ message, cause }) => {
		assert.equal(message, 'The page threw 1 uncaught error(s)');
		assert.equal(cause.message, 'late');
		return true;
	});
	await late.close();
});
