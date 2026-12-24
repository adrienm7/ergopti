// tools/test/mutation/tools/site-seo/csp.test.js

/**
 * ==============================================================================
 * MODULE: Meta Content Security Policy Mutation Suite
 * DESCRIPTION:
 * Pins the policy text, the hashed inline scripts, the refusals and the exact
 * place the meta goes, plus the visit counter's two settings.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import test from 'node:test';

import { buildCsp, hashSource, injectCsp } from '../../../../site-seo/lib/csp.js';
import { pageCounter, statisticsEndpoint } from '../../../../site-seo/lib/statistics.js';
import { config, rawConfig } from './lib/fixtures.js';

/** The source expression of a text, computed by hand. */
const sha = (text) => `'sha256-${createHash('sha256').update(text).digest('base64')}'`;
const csp = (change) => config((c) => (c.csp = change));
const simple = csp({ 'script-src': ["'self'"] });
const counting = (c) => (c.statistics.goatcounter_code = 'acme');

test('statistics endpoint and page counter', () => {
	const off = rawConfig();
	const on = config(counting);
	assert.equal(statisticsEndpoint(off), null);
	assert.equal(statisticsEndpoint(on), 'https://acme.goatcounter.com/count');
	assert.equal(pageCounter(off, ''), null);
	assert.equal(pageCounter(off, '/dev'), null);
	assert.equal(pageCounter(on, '/dev'), null);
	assert.deepEqual(pageCounter(on, ''), {
		endpoint: 'https://acme.goatcounter.com/count',
		origin: 'https://seo.test'
	});
});

test('hashSource is the base64 SHA-256 of the UTF-8 text', () => {
	assert.equal(hashSource('é'), sha('é'));
	assert.equal(hashSource(''), "'sha256-47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU='");
});

test('the policy joins directives, adds hashes and the counter, without repeats', () => {
	const made = csp({
		'default-src': ["'self'", "'self'"],
		'script-src': ["'self'"],
		'connect-src': ["'self'"],
		'img-src': [],
		'upgrade-insecure-requests': []
	});
	assert.equal(
		buildCsp(made),
		"default-src 'self'; script-src 'self'; connect-src 'self'; img-src; upgrade-insecure-requests"
	);
	assert.equal(
		buildCsp(
			{ ...made, statistics: { goatcounter_code: 'acme' } },
			{ scriptHashes: ['h1', 'h2', 'h1'] }
		),
		"default-src 'self'; script-src 'self' h1 h2; connect-src 'self' https://acme.goatcounter.com; img-src; upgrade-insecure-requests"
	);
	assert.equal(buildCsp(made, {}), buildCsp(made));
});

test('an ignored directive is refused', () => {
	for (const name of ['frame-ancestors', 'report-uri', 'report-to', 'sandbox'])
		assert.throws(() => buildCsp(csp({ [name]: [] })), {
			message: `site-seo CSP: ${name} has no effect in a meta policy`
		});
});

/** The meta for a policy text. */
const meta = (policy) => `<meta http-equiv="Content-Security-Policy" content="${policy}">`;
const plain = meta("script-src 'self'");

test('the meta goes after the charset, else right after <head>', () => {
	for (const charset of [
		'<meta charset="utf-8">',
		"<META CHARSET='UTF-8' />",
		'<meta charset=utf-8/>',
		'<meta  charset="utf-8"  >'
	])
		assert.equal(
			injectCsp(simple, `<head><title>t</title>${charset}<b></head>`),
			`<head><title>t</title>${charset}${plain}<b></head>`,
			charset
		);
	assert.equal(injectCsp(simple, '<HEAD><b></HEAD>'), `<HEAD>${plain}<b></HEAD>`);
	assert.equal(injectCsp(simple, 'x<head lang="a">y'), `x<head lang="a">${plain}y`);
	for (const html of ['<header>x</header>', '<p></p>'])
		assert.throws(() => injectCsp(simple, html), {
			message: 'site-seo CSP: the page has no <head>'
		});
});

test('the policy text is escaped into the attribute', () => {
	const made = csp({ 'default-src': ['"a&'] });
	assert.equal(injectCsp(made, '<head>'), `<head>${meta('default-src &quot;a&amp;')}`);
});

test('only inline executable scripts are hashed', () => {
	const html = [
		'<head></head>',
		'<script>a()</script>',
		'<script type="module">b()</script>',
		'<script src="x.js">no</script>',
		'<script src="">no2</script>',
		'<script type="application/ld+json">{}</script>',
		'<script type="text/Template">t</script>',
		'<style>s</style>'
	].join('');
	assert.equal(
		injectCsp(simple, html),
		html.replace('<head>', `<head>${meta(`script-src 'self' ${sha('a()')} ${sha('b()')}`)}`)
	);
});

test('a page with a policy or an inline handler is refused', () => {
	const doubled = { message: 'site-seo CSP: the page already has a Content-Security-Policy meta' };
	assert.throws(
		() => injectCsp(simple, '<head><meta http-equiv="CONTENT-Security-Policy" content="x">'),
		doubled
	);
	assert.doesNotThrow(() => injectCsp(simple, '<head><meta http-equiv="refresh">'));
	assert.doesNotThrow(() => injectCsp(simple, '<head><a http-equiv="content-security-policy">'));
	assert.throws(() => injectCsp(simple, '<head></head><a onclick="x()">'), {
		message: 'site-seo CSP: <a> has an inline event handler, which the policy would block'
	});
	assert.doesNotThrow(() =>
		injectCsp(simple, '<head><a on="1" data-onx="2" on-x="3" xon="4" onx-y="5">')
	);
});
