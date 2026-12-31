// tools/test/svelte-site/server/site-routes-hooks.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Server Hooks
 * DESCRIPTION:
 * How each prerendered document is rewritten: the unknown-address page, the
 * language of a translation and the forwarding script of a former address.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadSite } from '../support/site-routes-loader.mjs';

const CHARSET = '<meta charset="utf-8" />';

const { handle } = await loadSite('hooks.server.js', {
	'#lib/js/siteNavigation.js': {
		formerAddress: (id, { lang, slug } = {}) => {
			const address = id === '/(former)/blog/[[slug]]' ? `${lang ?? ''}/blog/${slug}` : id;
			return ['/old', '/blog/a', 'fr/blog/a'].includes(address) ? address : undefined;
		},
		legacyForwardScript: (from) => `<script>${from}</script>`
	}
});

/** Runs the hook; `transform` is what it asked the renderer to apply, if anything. */
async function run(id, { pathname = '/', params } = {}) {
	const event = { route: { id }, url: { pathname }, params };
	const calls = [];
	const answer = await handle({
		event,
		resolve: (...args) => (calls.push(args), 'response')
	});
	assert.equal(answer, 'response');
	assert.equal(calls.length, 1);
	const [given, options, ...rest] = calls[0];
	assert.equal(given, event);
	assert.equal(rest.length, 0);
	if (!options) return { args: calls[0].length };
	assert.deepEqual(Object.keys(options), ['transformPageChunk']);
	return {
		args: calls[0].length,
		transform: (html, done = false) => options.transformPageChunk({ html, done })
	};
}

test('the unknown-address page names its files from the root of the site', async () => {
	const html = `<a href="./a"></a><i src='./b'></i>url(./c) x ./d "../e" "./f"`;
	const rooted = (root) =>
		`<a href="${root}/a"></a><i src='${root}/b'></i>url(${root}/c) x ./d "../e" "${root}/f"`;
	for (const [pathname, root] of [
		['/404', ''],
		['/dev/404', '/dev']
	]) {
		const { transform } = await run('/(site)/404', { pathname, params: { lang: 'fr' } });
		assert.equal(transform(html), rooted(root));
	}
});

test('a translated page says its language on the document', async () => {
	const { transform } = await run('/new', { params: { lang: 'fr' } });
	assert.equal(transform(`<html lang="en">${CHARSET}`), `<html lang="fr">${CHARSET}`);
});

test('any other page is left as rendered', async () => {
	for (const [id, params] of [
		['/new', undefined],
		['/404x', {}],
		[null, undefined],
		['toString', { lang: '' }]
	])
		assert.deepEqual(await run(id, { params }), { args: 1 }, String(id));
});

test('a former address forwards from right after the charset, once', async () => {
	const { transform } = await run('/old', { params: {} });
	assert.equal(transform('<head>'), '<head>');
	assert.equal(transform(`a${CHARSET}b`), `a${CHARSET}<script>/old</script>b`);
	assert.equal(transform(CHARSET), CHARSET);
	assert.equal(transform('end', true), 'end');
});

test('a former address of the blog forwards in its language', async () => {
	const route = '/(former)/blog/[[slug]]';
	for (const [params, lang, from] of [
		[{ slug: 'a' }, 'en', '/blog/a'],
		[{ lang: 'fr', slug: 'a' }, 'fr', 'fr/blog/a']
	]) {
		const { transform } = await run(route, { params });
		assert.equal(
			transform(`<html lang="en">${CHARSET}`),
			`<html lang="${lang}">${CHARSET}<script>${from}</script>`
		);
	}
	assert.deepEqual(await run(route, { params: { slug: 'new' } }), { args: 1 });
});

test('a former address whose only chunk has the charset is forwarded without error', async () => {
	const { transform } = await run('/old');
	assert.equal(transform(CHARSET, true), `${CHARSET}<script>/old</script>`);
});

test('a former page without a charset stops the build', async () => {
	const { transform } = await run('/old');
	assert.throws(() => transform('<head></head>', true), {
		message: `Former page /old has no ${CHARSET} to forward after`
	});
});
