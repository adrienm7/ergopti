// tools/test/mutation/tools/build/build-site-seo.test.js

/**
 * ==============================================================================
 * MODULE: Site Search Files Tests
 * DESCRIPTION:
 * Runs build-site-seo.cjs ({tools.build}): when it writes the search files, what
 * it says of a copy of the site, and that a problem makes the release step fail.
 *
 * ROOT CAUSE ENCODED:
 * The development site must stay out of search engines, and the rule that keeps
 * it out was run by nothing before a deployment.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';
import { setImmediate as settle } from 'node:timers/promises';

import { REPO, fakeProcess, load, tool } from '../lib/load-source.js';

const SCRIPT = tool('build', 'site/build-site-seo.cjs');
const CONFIG = { share_image: { directory: 'share' } };
const page = (name, indexable) => ({ path: name, indexable });

/** Runs the command with a scripted site-seo tool. */
async function run({ args = [], base, site = {}, findings = [] }) {
	const calls = [];
	const modules = {
		'config.js': { loadConfig: () => CONFIG },
		'site-pages.js': {
			readSite: (...given) => {
				calls.push(['read', ...given]);
				return { files: new Set(site.files), pages: site.pages ?? [] };
			}
		},
		'gate.js': {
			runGate: (config, read, root) => {
				calls.push(['gate', config, root]);
				return findings;
			}
		},
		'generate.js': {
			generate: async (config, folder, { log }) => {
				calls.push(['generate', config, folder]);
				log('written');
			}
		}
	};
	const process = fakeProcess({
		argv: ['node', SCRIPT, ...args],
		env: base === undefined ? {} : { BASE_PATH: base }
	});
	const { console } = load(SCRIPT, {
		main: true,
		process,
		fakes: { '../../lib/site/site-seo.cjs': { siteSeo: async (name) => modules[name] } }
	});
	await settle();
	return { calls, code: process.exitCode ?? 0, out: console.out, err: console.err };
}

test('the site itself gets its search files, a copy of it none', async () => {
	const written = await run({});
	assert.deepEqual(written.calls, [['generate', CONFIG, path.join(REPO, 'build')]]);
	assert.deepEqual([written.code, written.out], [0, ['written']]);
	const copy = await run({ base: '/dev' });
	assert.deepEqual(copy.calls, []);
	assert.deepEqual(copy.out, ['Search files: none for a copy of the site (/dev).']);
});

test('a copy with a search file, a share image or an open page is refused', async () => {
	const site = {
		files: [
			'sitemap.xml',
			'fr/sitemap-pages.xml',
			'robots.txt',
			'llms.txt',
			'llms-full.txt',
			'share/home.png',
			'index.html',
			'my-robots.txt',
			'shared/home.png'
		],
		pages: [page('/open', true), page('/closed', false)]
	};
	const { calls, code, err } = await run({ args: ['--check', 'site'], base: '/dev', site });
	assert.deepEqual(calls, [['read', CONFIG, path.resolve('site'), { base: '/dev' }]]);
	const refused = site.files.slice(0, 6);
	assert.deepEqual(err, [
		...refused.map((file) => `  ${file} is for the site itself, not for a copy`),
		'  /open does not say noindex',
		'build-site-seo: 7 problem(s) for search engines'
	]);
	assert.equal(code, 1);
	const clean = { files: ['index.html'], pages: [page('/closed', false)] };
	const good = await run({ args: ['--check', 'site'], base: '/dev', site: clean });
	assert.deepEqual([good.code, good.err, good.out], [0, [], ['Search files of /dev: OK.']]);
});

test('the site itself is judged by the whole gate, and a long list is only counted', async () => {
	const site = { files: ['sitemap.xml'], pages: [page('/open', true)] };
	const good = await run({ args: ['--check', 'site'], site });
	assert.deepEqual(good.calls.at(-1), ['gate', CONFIG, path.resolve('site')]);
	assert.deepEqual([good.code, good.out], [0, ['Search files of the site: OK.']]);
	const findings = Array.from({ length: 21 }, (_, index) => ({
		page: `/${index}`,
		rule: 'title',
		message: 'missing'
	}));
	const { code, err } = await run({ args: ['--check', 'site'], site, findings });
	assert.equal(code, 1);
	assert.equal(err.length, 21);
	assert.equal(err[0], '  /0 [title] missing');
	assert.equal(err.at(-1), 'build-site-seo: 21 problem(s) for search engines');
});

test('a command that is not whole writes and judges nothing', async () => {
	for (const args of [['--check'], ['--check', 'a', 'b'], ['--write']]) {
		const { calls, code, err } = await run({ args });
		assert.deepEqual([calls, code], [[], 1]);
		assert.deepEqual(err, ['build-site-seo: usage: build-site-seo.cjs [--check <site>]']);
	}
});
