// tools/test/mutation/tools/site-seo/cli.test.js

/**
 * ==============================================================================
 * MODULE: Site SEO Command Line Mutation Suite
 * DESCRIPTION:
 * Runs the command line in child processes on temporary builds, with a fake
 * browser and a fake fetch: its arguments, outputs and exit codes.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import { describe, test } from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { loadConfig } from '../../../../site-seo/lib/config.js';
import { folder } from './lib/fixtures.js';

const read = (root, file) => fs.readFileSync(path.join(root, file), 'utf8');
const page = (p) =>
	`<html lang="en"><head><meta charset="utf-8"><title>T ${p}</title></head><body><p>x</p></body></html>`;
const RELEASES = [{ tag_name: 'v1', html_url: 'https://f.test/1', published_at: '2026-01-01' }];

const CLI = path.resolve(import.meta.dirname, '../../../../site-seo/cli.js');
const FAKES = path.resolve(import.meta.dirname, 'lib/fake-world.js');

/**
 * Runs the command line with the fakes preloaded.
 * @param {string[]} args
 * @param {{cwd?: string, env?: object}} [options]
 * @returns {Promise<{status: number, out: string[], err: string}>}
 */
function cli(args, { cwd, env = {} } = {}) {
	return new Promise((resolve, reject) => {
		const child = spawn(process.execPath, ['--import', FAKES, CLI, ...args], {
			cwd,
			env: { ...process.env, ...env },
			timeout: 20000
		});
		const texts = { out: '', err: '' };
		child.stdout.on('data', (chunk) => (texts.out += chunk));
		child.stderr.on('data', (chunk) => (texts.err += chunk));
		child.on('error', reject);
		child.on('close', (status) =>
			resolve({
				status,
				out: texts.out.split('\n').filter(Boolean),
				err: texts.err.trim()
			})
		);
	});
}

const USAGE = `usage: node ${repoPaths.rel('tools', 'site-seo', 'cli.js')} generate|gate|budget|indexnow …`;

/** A sitemap of these URLs. */
const sitemap = (...urls) => urls.map((url) => `<url><loc>${url}</loc></url>`).join('');

describe('the command line', { concurrency: true }, () => {
	test('an unknown or missing command prints the usage', async () => {
		for (const run of await Promise.all([cli([]), cli(['nope'])])) {
			assert.equal(run.status, 2);
			assert.equal(run.err, USAGE);
		}
	});

	test('a bad base is refused', async () => {
		const bases = ['dev', '/', '/Dev', '/a/b', 'x/dev', '/dev/'];
		await Promise.all(
			bases.map(async (base) => {
				const run = await cli(['gate', 'x', `--base=${base}`]);
				assert.equal(run.status, 1, base);
				assert.equal(run.err, `site-seo: --base must be "" or "/name", not "${base}"`);
			})
		);
	});

	test('generate reads the folder, the releases and the flags', async (t) => {
		const releases = JSON.stringify(RELEASES);
		const root = folder(t, { 'build/index.html': page('/'), 'releases.json': releases });
		const plain = await cli(['generate'], { cwd: root });
		assert.equal(plain.status, 0, plain.err);
		assert.deepEqual(plain.out, ['site-seo: 1 indexable of 1 pages; 6 files written']);
		assert.equal(read(root, 'build/index.html'), page('/'));
		// The default folder is build/, and only a leading "--" makes a flag
		assert.equal(fs.existsSync(path.join(root, 'build/sitemap.xml')), true);
		const dashed = folder(t, { 'out--x/index.html': page('/') });
		assert.equal((await cli(['generate', 'out--x'], { cwd: dashed })).status, 0);
		assert.equal(fs.existsSync(path.join(dashed, 'out--x/sitemap.xml')), true);
		// A flag without a file name is no releases snapshot
		assert.equal((await cli(['generate', 'build', '--releases'], { cwd: root })).out.length, 1);
		assert.equal(fs.existsSync(path.join(root, 'build/changelog.xml')), false);
		const full = await cli(
			[
				'generate',
				'build',
				`--releases=${path.join(root, 'releases.json')}`,
				'--csp',
				'--base=/dev'
			],
			{ cwd: root }
		);
		assert.deepEqual(full.out, [
			'site-seo: CSP added to 1 pages',
			'site-seo: 1 indexable of 1 pages; 9 files written'
		]);
		assert.match(read(root, 'build/index.html'), /Content-Security-Policy/);
		assert.match(read(root, 'build/changelog.atom'), /<feed /);
		// --csp with a value is not the flag
		const other = folder(t, { 'index.html': page('/') });
		assert.equal((await cli(['generate', other, '--csp=no'])).out.length, 1);
		assert.equal(read(other, 'index.html'), page('/'));
	});
});

describe('the command line: gate and budget', { concurrency: true }, () => {
	test('gate prints findings and exits 1, or says it passed', async (t) => {
		const hidden = '<head><meta name="robots" content="noindex"></head>';
		const root = folder(t, { 'build/n.html': hidden });
		const failed = await cli(['gate'], { cwd: root });
		assert.equal(failed.status, 1);
		assert.equal(failed.out[0], '  FAIL /n [lang] <html> has no lang attribute');
		assert.equal(
			failed.out.at(-1),
			`site-seo gate: ${failed.out.length - 1} finding(s) over 1 pages (0 indexable).`
		);
		const sitePath = '/';
		const good = loadConfig();
		const title = 'A title of a fair length';
		const description = 'A description that is long enough for the gate to accept it as it is.';
		const O = good.origin;
		const html = `<html lang="en"><head><title>${title}</title><meta name="description" content="${description}"><link rel="canonical" href="${O}${sitePath}"><meta property="og:url" content="${O}${sitePath}"><meta property="og:title" content="t"><meta property="og:description" content="d"><meta name="twitter:card" content="s"><meta property="og:image" content="https://cdn.test/i.png"><script type="application/ld+json">{"@context":"https://schema.org","@type":"Thing"}</script></head><body><h1>h</h1></body></html>`;
		const sound = folder(t, { 'index.html': html });
		assert.equal((await cli(['generate', sound])).status, 0);
		const passed = await cli(['gate', sound]);
		assert.deepEqual(passed.out, ['site-seo gate: OK, 1 pages (1 indexable).']);
		assert.equal(passed.status, 0);
	});

	test('budget reports notes and findings and its exit code', async (t) => {
		const root = folder(t, { 'build/index.html': page('/') });
		const made = loadConfig();
		const { fcp_target_ms: target, fcp_max_ms: max } = made.gate.browser;
		const ok = await cli(['budget', '--base=/dev'], { cwd: root });
		assert.equal(ok.status, 0, ok.err);
		assert.deepEqual(ok.out, [
			'  /: FCP 0 ms, LCP 0 ms, CLS 0.000, TBT 0 ms, 0 requests, 0 bytes',
			'site-seo budget: OK; 0 target(s) missed.'
		]);
		const slow = await cli(['budget', path.join(root, 'build')], {
			env: { SEO_FAKE_FCP: String(max + 1) }
		});
		assert.equal(slow.status, 1);
		assert.deepEqual(slow.out.slice(1), [
			`  FAIL / [fcp] ${max + 1} ms, limit ${max} ms`,
			'site-seo budget: 1 finding(s); 0 target(s) missed.'
		]);
		if (target < max) {
			const near = await cli(['budget'], { cwd: root, env: { SEO_FAKE_FCP: String(max) } });
			assert.equal(near.status, 0);
			assert.deepEqual(near.out.slice(1), [
				`  TARGET / [fcp] ${max} ms, target ${target} ms`,
				'site-seo budget: OK; 1 target(s) missed.'
			]);
		}
	});
});

describe('the command line: indexnow', { concurrency: true }, () => {
	test('indexnow needs both sitemaps and submits the difference', async (t) => {
		const { origin, indexnow } = loadConfig();
		const [a, b] = [`${origin}/a`, `${origin}/b`];
		const root = folder(t, { 'now.xml': sitemap(a, b), 'old.xml': sitemap(a) });
		const run = (...args) => cli(['indexnow', ...args], { cwd: root });
		const refusals = (lists, message) =>
			Promise.all(lists.map(async (args) => assert.equal((await run(...args)).err, message)));
		await Promise.all([
			refusals(
				[[], ['--current'], ['--previous=none']],
				'site-seo: indexnow needs --current=<sitemap.xml>'
			),
			refusals(
				[['--current=now.xml'], ['--current=now.xml', '--previous']],
				'site-seo: indexnow needs --previous=<sitemap.xml> or --previous=none'
			)
		]);
		const missing = await run('--current=now.xml', '--previous=gone.xml');
		assert.equal(missing.status, 1);
		assert.match(missing.err, /^site-seo: ENOENT/);
		const first = await run('--current=now.xml', '--previous=none', '--dry-run');
		assert.equal(first.status, 0, first.err);
		assert.deepEqual(first.out, [
			'site-seo IndexNow: 2 new or changed URL(s) (no previous sitemap: all URLs).',
			`  ${a}`,
			`  ${b}`
		]);
		const sent = await run('--current=now.xml', '--previous=old.xml');
		assert.equal(sent.status, 0, sent.err);
		assert.deepEqual(sent.out, [
			'site-seo IndexNow: 1 new or changed URL(s).',
			`  ${b}`,
			`FETCH ${indexnow.endpoint} POST ${b}`,
			'site-seo IndexNow: accepted (200).'
		]);
		const same = await run('--current=old.xml', '--previous=old.xml');
		assert.equal(same.status, 0);
		assert.deepEqual(same.out, ['site-seo IndexNow: 0 new or changed URL(s).']);
		const refused = await cli(['indexnow', '--current=now.xml', '--previous=none'], {
			cwd: root,
			env: { SEO_FAKE_STATUS: '403' }
		});
		assert.equal(refused.status, 1);
		assert.equal(refused.err, `site-seo: site-seo IndexNow: ${indexnow.endpoint} answered 403`);
	});
});

test('an argument that only starts like a flag is the folder', async (t) => {
	const root = folder(t, { '--out_dir/index.html': page('/') });
	const run = await cli(['generate', '--out_dir'], { cwd: root });
	assert.equal(run.status, 0, run.err);
	assert.equal(fs.existsSync(path.join(root, '--out_dir/sitemap.xml')), true);
});

test('gate and budget read the build under its base', async (t) => {
	// Below the base, « /a » leaves the build; without one it names a page of it.
	const root = folder(t, {
		'build/index.html': page('/').replace('<p>x</p>', '<a href="/gone">g</a>')
	});
	const links = async (...flags) =>
		(await cli(['gate', ...flags], { cwd: root })).out.filter((line) => line.includes('/gone'));
	assert.equal((await links()).length, 1);
	assert.equal((await links('--base=/dev')).length, 0);
});

test('a missed budget target is printed with its page', async (t) => {
	const root = folder(t, { 'build/index.html': page('/') });
	const { lcp_target_ms: target } = loadConfig().gate.browser;
	const run = await cli(['budget'], { cwd: root, env: { SEO_FAKE_LCP: String(target + 1) } });
	assert.equal(run.status, 0, run.err);
	assert.match(run.out.join('\n'), / {2}TARGET \/ \[lcp\] /);
});
