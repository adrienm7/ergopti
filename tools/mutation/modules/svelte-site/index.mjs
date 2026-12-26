// tools/mutation/modules/svelte-site/index.mjs

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness
 * DESCRIPTION:
 * Runs the site's real sources (the path id `site`) in plain `node` tests, so
 * Stryker can measure them: it instruments `.js`, `.svelte.js` and `.svelte`
 * files, and this harness compiles what stands on the disk and switches the
 * active mutant on, in Node and in Chromium.
 *
 * A test is `<group>/<name>.test.mjs` in the svelte-site folder of the tools' tests:
 *
 *   import assert from 'node:assert/strict';
 *   import { run, openSite, snippet, recorder, componentStub, elements }
 *     from '../mutation/modules/svelte-site/index.mjs';
 *
 *   await run('site bar', async () => {
 *     // 1. A module. Aliases, runes, ?raw, ?url and import.meta.glob work.
 *     const site = openSite();
 *     const { trySrc } = await site.import('lib/js/tryLink.js');
 *     assert.equal(trySrc('/p', '', ''), '/p?lang=fr');
 *
 *     // 2. A component's markup, without a browser (the fast way: prefer it).
 *     const { html, head } = await site.render('lib/components/site/Bar.svelte',
 *       { name: 'A', share: 40, value: '4' });
 *     assert.equal(elements(html, 'span')[2].attributes.style, '--share: 40%');
 *
 *     // 3. A component in Chromium: effects, events, focus, layout.
 *     const view = await site.mount('lib/components/site/Section.svelte',
 *       { id: 'a', children: snippet('<p>Hi</p>'), onpick: recorder('pick') });
 *     await view.page.click('button');          // the Playwright page
 *     assert.deepEqual(await view.calls('pick'), [['a']]);
 *     await view.update({ id: 'b' });           // new props, DOM up to date
 *     assert.equal(await view.html(), '…');     // the markup of the component
 *   });
 *
 * run(label, body) opens and closes everything, prints the verdict and sets the
 * exit code: a test that never reaches its end fails.
 *
 * openSite(options), all optional:
 * - page: `{ url, params, route: { id }, data, form, status, error, state }`,
 *   merged over a home page at https://site.test/: what `$app/state` gives.
 * - base: the base path of `$app/paths`. env: the variables of `$env/…`.
 * - client: true compiles for a browser what import() loads in Node, so
 *   `$state`, `$derived` and `$effect` are live there (use flushSync and
 *   `$effect.root` of the site's svelte: `await site.import('svelte')`).
 * - stubs: `{ '<module as named in an import, or a path of the site>': stub }`.
 *   A stub is an object of exports, a module's source text, svelteStub(source),
 *   or componentStub(name) for a child component. Only imports made by the
 *   site's files are stubbed. In a page an exported function is sent as its
 *   source, so it must use nothing of the test around it.
 * The site it returns: import(path), render(component, props, { context }),
 * mount(component, props, pageOptions), open(pageOptions), setPage(page),
 * navigate(navigation) for the `$app/navigation` callbacks, and calls: what
 * recorders and `$app/navigation` (goto…) noted in Node, `{ name, args }`.
 * A component is a path of the site, or `{ source: '<script>import X from
 * "#lib/…"</script><X>…</X>' }` to wrap one (slots, bind:, context).
 *
 * open({ modules, html }) runs plain page scripts (the site's public js/*.js) on markup;
 * see browser.mjs for the page options and the view. Each openSite() has its
 * own instance of every module of the site: open a new one for a fresh state.
 *
 * Bounds: `<enhanced:img>` is a plain `<img>`; an imported image or `?url` is
 * `/@site/<path>`; the addresses of `$app/paths` are absolute. In `html`, the
 * comments and the scope classes of Svelte are left out (`raw` keeps them).
 * ==============================================================================
 */

import { pathToFileURL } from 'node:url';
import { cleanHtml } from './markup.mjs';
import { SITE, siteFile } from './paths.mjs';
import { addStub, addVirtual, sites } from './hooks.mjs';
import { liveStub, namedStubs } from './stubs.mjs';
import { kindOf } from './values.mjs';
import { InfrastructureError } from './infrastructure.mjs';

export { snippet, recorder, svelteStub, componentStub } from './values.mjs';
export { InfrastructureError } from './infrastructure.mjs';
export { cleanHtml, elements } from './markup.mjs';

globalThis.__siteHosts = {};
globalThis.__siteStubs = {};
let opened = 0;
const closers = new Set();

/** The page a test did not describe. */
function pageOf(given = {}) {
	return {
		data: {},
		error: null,
		form: undefined,
		params: {},
		route: { id: '/' },
		state: {},
		status: 200,
		...given,
		url: new URL(given.url ?? '/', 'https://site.test')
	};
}

/**
 * Opens an instance of the site's modules.
 * @param {object} [options] See the header.
 * @returns {object} The site.
 */
export function openSite({ stubs = {}, page, base = '', env = {}, client = false } = {}) {
	return setUp(String((opened += 1)), { stubs, page, base, env, client });
}

/** The markup of a component rendered in Node: what render() of a site answers. */
async function renderMarkup({ componentOf, record }, component, props, { context } = {}) {
	const [{ render }, { createRawSnippet }] = await Promise.all([
		import('svelte/server'),
		import('svelte')
	]);
	const given = Object.fromEntries(
		Object.entries(props).map(([name, value]) => {
			if (kindOf(value) === 'snippet')
				return [name, createRawSnippet(() => ({ render: () => value.html }))];
			return [name, kindOf(value) === 'recorder' ? record(value) : value];
		})
	);
	const { body, head } = render(await componentOf(component), {
		props: given,
		...(context && { context: new Map(Object.entries(context)) })
	});
	return { html: cleanHtml(body), head: cleanHtml(head), raw: body };
}

function setUp(id, { stubs, page, base, env, client }) {
	const calls = [];
	const host = { base, calls, client, env, page: pageOf(page) };
	const named = namedStubs(stubs);
	const record =
		({ name, result }) =>
		(...args) => {
			calls.push({ name, args });
			return result;
		};
	globalThis.__siteHosts[id] = host;
	globalThis.__siteStubs[id] = Object.fromEntries(
		[...named].map(([key, stub]) => [key, liveStub(stub, record)])
	);
	sites.set(id, {
		client,
		host,
		stubs: named,
		stubAddress: (key) => addStub(key, named.get(key), id)
	});
	let wrappers = 0;

	const addressOf = (name) =>
		/^(?:#lib|lib|routes|static|content)\/|^(?:hooks\.server|params)\.js$/.test(name)
			? pathToFileURL(siteFile(name).split('?')[0]).href +
				`?${[siteFile(name).split('?')[1], `site=${id}`].filter(Boolean).join('&')}`
			: name;
	/** An import made as if by a file of the site, so its aliases and stubs apply. */
	const load = async (name) => {
		const bridge = addVirtual(
			`import_${id}_${(wrappers += 1)}.js`,
			`export default () => import(${JSON.stringify(addressOf(name))});`,
			id
		);
		return (await import(bridge)).default();
	};
	const componentOf = async (component) =>
		typeof component === 'string'
			? (await load(component)).default
			: (await import(addVirtual(`wrapper_${id}_${(wrappers += 1)}.svelte`, component.source, id)))
					.default;

	return {
		calls,
		import: load,
		async render(component, props = {}, options) {
			if (client) throw new Error('render() needs a site opened without client: true');
			return renderMarkup({ componentOf, record }, component, props, options);
		},
		setPage(next) {
			host.page = pageOf(next);
			host.onPage?.(host.page);
		},
		navigate(navigation, moment = 'afterNavigate') {
			for (const listener of host.listeners?.[moment] ?? []) listener(navigation);
		},
		async open(pageOptions = {}) {
			const { openPage } = await import('./browser.mjs');
			const view = await openPage({ stubs: named, base, env, page: host.page }, pageOptions);
			closers.add(view.close);
			return view;
		},
		mount(component, props = {}, pageOptions = {}) {
			return this.open({ ...pageOptions, component, props });
		}
	};
}

// A test may also import a file of the site directly: that is site 0.
setUp('0', { stubs: {}, base: '', env: {}, client: false });

/**
 * Runs one test file.
 * @param {string} label Its name in the output.
 * @param {() => Promise<void> | void} body The assertions.
 */
export async function run(label, body) {
	// Failed until the end is reached: a promise that never settles is no success.
	const earlier = process.exitCode || 0;
	process.exitCode = 1;
	let failure;
	try {
		await body();
		for (const close of closers) await close();
	} catch (error) {
		failure = error;
	}
	if (globalThis.__siteBrowser) await globalThis.__siteBrowser.close();
	if (failure) {
		console.error(`FAIL ${label}`);
		console.error(failure);
		if (failure instanceof InfrastructureError) process.exitCode = InfrastructureError.EXIT_CODE;
		return;
	}
	console.log(`PASS ${label}`);
	// A later pass does not take back an earlier failure of the same file.
	process.exitCode = earlier;
}

/** The site's source folder, for a test that reads its data files. */
export { SITE };
