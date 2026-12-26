// tools/test/test-site-artifact-limits.cjs

/**
 * ==============================================================================
 * MODULE: Site Artifact Limit and Receipt Tests
 * DESCRIPTION:
 * The exact capacity of a site artifact, the file handle it reads through, and
 * the refusal of a receipt or an observation that carries anything more than
 * its closed fields. A tree too large to plant is modelled by wrapping the file
 * system calls that observe it.
 *
 * ROOT CAUSE ENCODED:
 * A receipt, a browser proof or a receiving context with one foreign field, and
 * several capacity limits, could each be admitted with every test green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const site = require('../ci/release/site-artifact.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const CNAME = Buffer.from('c');
const GIB = 1024 * 1024 * 1024;
const MEMBER_LIMIT = 65536;
const RECEIPT_LIMIT = 16 * 1024 * 1024;
const METADATA_LIMIT = 4096;
const context = (changes = {}) => ({
	source_sha: 'a'.repeat(40),
	run_id: '123',
	run_attempt: '1',
	target: 'dev',
	base_path: '/dev',
	lock_sha256: 'b'.repeat(64),
	...changes
});
const version = site.canonical({
	branch: 'dev',
	base_path: '/dev',
	source_sha: context().source_sha
});

const root = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'site-limits-'));
let folders = 0;
function plant(files) {
	const folder = path.join(root, `tree-${++folders}`);
	fs.mkdirSync(folder);
	for (const [name, content] of Object.entries(files)) {
		fs.writeFileSync(path.join(folder, name), content);
	}
	return folder;
}
const built = (files = {}) =>
	plant({ 'index.html': 'x', 'version.json': version, CNAME, ...files });

/** Runs a step while some file system calls answer something else. */
function withCalls(replacements, step) {
	const originals = {};
	for (const [name, replacement] of Object.entries(replacements)) {
		originals[name] = fs[name];
		fs[name] = replacement(fs[name]);
	}
	try {
		return step();
	} finally {
		Object.assign(fs, originals);
	}
}

/** The handle is closed, and a file swapped between the two looks is not followed. */
function handles() {
	const folder = plant({ a: 'hello' });
	const file = path.join(folder, 'a');
	const closed = [];
	const opened = [];
	withCalls(
		{
			openSync: (open) => (target, flags) => {
				const handle = open(target, flags);
				opened.push(handle);
				return handle;
			},
			closeSync: (close) => (handle) => (closed.push(handle), close(handle))
		},
		() => site.fileHash(file)
	);
	assert.deepEqual(closed, opened);
	if (process.platform === 'win32') return;
	// The path stat saw the file; the path then became a link to it, or a pipe.
	const seen = (swapped) => ({
		lstatSync: (lstat) => (target, options) => lstat(target === swapped ? file : target, options)
	});
	const link = path.join(folder, 'link');
	fs.symlinkSync(file, link);
	assert.throws(() => withCalls(seen(link), () => site.fileHash(link)), { code: 'ELOOP' });
	const pipe = path.join(folder, 'pipe');
	execFileSync('mkfifo', [pipe]);
	assert.throws(
		() => withCalls(seen(pipe), () => site.fileHash(pipe)),
		/file changed before capture/
	);
}

function sizes() {
	const one = plant({ a: '1' });
	assert.equal(site.members(one).length, 1);
	const names = ['b', 'a.c', 'a-b', 'a-a', 'ab', 'a0'];
	const mixed = plant(Object.fromEntries(names.map((name) => [name, name])));
	fs.mkdirSync(path.join(mixed, 'a'));
	fs.writeFileSync(path.join(mixed, 'a', 'z'), 'z');
	assert.deepEqual(
		site.members(mixed).map((row) => row.path),
		['a-a', 'a-b', 'a.c', 'a/z', 'a0', 'ab', 'b']
	);
	// Two files of which the second claims what is left of the four gibibytes.
	const two = plant({ a: 'abc', b: '' });
	const claims = (size) => ({
		lstatSync: (lstat) => (target, options) => {
			const stat = lstat(target, options);
			if (!options && target === path.join(two, 'b')) stat.size = size;
			return stat;
		}
	});
	assert.equal(withCalls(claims(4 * GIB - 3), () => site.members(two)).length, 2);
	assert.throws(
		() => withCalls(claims(4 * GIB - 2), () => site.members(two)),
		/site exceeds total byte limit/
	);
	const listed = (count) => ({
		readdirSync: () => () => Array.from({ length: count }, () => 'a')
	});
	assert.equal(withCalls(listed(MEMBER_LIMIT), () => site.members(one)).length, MEMBER_LIMIT);
	assert.throws(
		() => withCalls(listed(MEMBER_LIMIT + 1), () => site.members(one)),
		/too many site members/
	);
}

/** A tree of `names`, every one read from the same real file, then sealed. */
function sealListed(directory, names) {
	const real = path.join(directory, 'a');
	const listed = new Set(names.map((name) => path.join(directory, name)));
	const redirect = (call) => (target, options) => call(listed.has(target) ? real : target, options);
	return withCalls(
		{
			readdirSync: (list) => (target) => [...list(target).filter((n) => n !== 'a'), ...names],
			lstatSync: redirect,
			openSync: redirect
		},
		() => site.seal(directory, context(), CNAME)
	);
}

/** A receipt of exactly the capture limit is sealed; one byte more is not. */
function receiptSize() {
	const directory = built({ a: '1' });
	const name = (at, length) => 'z'.repeat(length) + String(at).padStart(6, '0');
	const count = 50000;
	const names = (length) => Array.from({ length: count }, (_, at) => name(at, length));
	const size = (receipt) => Buffer.byteLength(site.canonical(receipt));
	// Each character added to a name adds one byte to the receipt.
	const short = sealListed(directory, names(100));
	const missing = RECEIPT_LIMIT - size(short);
	const each = Math.floor(missing / count);
	const exact = names(100 + each);
	for (let at = 0; at < missing % count; at += 1) exact[at] = 'y' + exact[at];
	exact.sort();
	assert.equal(size(sealListed(directory, exact)), RECEIPT_LIMIT);
	exact[count - 1] += 'x';
	assert.throws(
		() => sealListed(directory, exact),
		(error) => error.message.endsWith('receipt exceeds capture limit.')
	);
}

function metadata() {
	const folder = plant({ one: '1' });
	assert.throws(() => site.readReceipt(path.join(folder, 'one')), /canonical closed JSON/);
	const directory = built();
	assert.equal(site.seal(directory, context(), CNAME).members.length, 3);
	const proof = path.join(folder, 'proof');
	fs.writeFileSync(proof, site.canonical({ scope: 'other' }));
	assert.throws(() => site.readTestbuild(proof), /closed site artifact keys/);
	const long = 'x'.repeat(METADATA_LIMIT + 1);
	assert.throws(
		() => site.seal(built({ 'version.json': long }), context(), CNAME),
		/capture limit/
	);
	assert.throws(() => site.seal(built({ CNAME: long }), context(), CNAME), /capture limit/);
	// The context is judged before the files are.
	const stale = built({ 'version.json': 'other' });
	assert.throws(() => site.seal(stale, context({ run_id: '0' }), CNAME), /invalid CI number/);
	assert.throws(() => site.seal(built({ 'a:b': '1' }), context(), CNAME), /unsafe member path/);
}

/** One field more than the closed set refuses, wherever it is. */
function foreignFields() {
	const closed = /closed site artifact keys/;
	const directory = built();
	const build = site.seal(directory, context(), CNAME);
	const extra = (value) => ({ ...value, extra: 1 });
	assert.throws(() => site.verify(directory, build, extra(context()), CNAME), closed);
	assert.throws(() => site.verify(directory, extra(build), context(), CNAME), closed);
	const browsers = site.SITE_BROWSERS.map((name) => ({
		name,
		routes: [...site.SITE_ROUTES],
		local_http_errors: 0,
		page_errors: 0,
		hydration: true,
		interaction: true
	}));
	const tested = site.recordTestbuild(build, context(), browsers);
	assert.throws(() => site.recordTestbuild(extra(build), context(), browsers), closed);
	const verify = (changedBuild, changedProof, receiving = context()) =>
		site.verifyTestbuild(changedBuild, changedProof, receiving);
	assert.throws(() => verify(extra(build), tested), closed);
	assert.throws(() => verify(build, extra(tested)), closed);
	assert.throws(() => verify(build, tested, extra(context())), closed);
	const doctored = structuredClone(tested);
	doctored.browsers[0].extra = 1;
	assert.throws(() => verify(build, doctored), closed);
	assert.throws(() => verify(build, { ...tested, run_id: '124' }, context()), /foreign run_id/);
	const later = { ...build, run_id: '124' };
	assert.throws(() => verify(later, tested), /foreign run_id/);
	const second = context({ run_attempt: '2' });
	const rerun = site.recordTestbuild(build, second, browsers);
	assert.throws(
		() => verify(build, { ...rerun, build_run_attempt: '2' }, second),
		/foreign Build producing attempt/
	);
}

/** The command reads the owned domain under the same bound as the built one. */
function commandDomain() {
	const checkout = plant({ 'package-lock.json': '{}\n' });
	const cname = path.join(checkout, repoPaths.rel('site.cname'));
	fs.mkdirSync(path.dirname(cname), { recursive: true });
	fs.writeFileSync(cname, 'x'.repeat(METADATA_LIMIT + 1));
	const { isolatedGitEnv } = require('./lib/isolated-git-env.cjs');
	const env = isolatedGitEnv();
	const git = (...args) =>
		execFileSync('git', ['-c', 'user.name=t', '-c', 'user.email=t@invalid', ...args], {
			cwd: checkout,
			encoding: 'utf8',
			env
		}).trim();
	git('init', '-q');
	git('commit', '-q', '--allow-empty', '--no-gpg-sign', '-m', 'planted');
	const head = git('rev-parse', 'HEAD');
	const actual = {
		...env,
		GITHUB_ACTIONS: 'true',
		GITHUB_SHA: head,
		GITHUB_RUN_ID: '7',
		GITHUB_RUN_ATTEMPT: '1',
		ERGOPTI_SITE_TARGET: 'dev',
		ERGOPTI_SITE_SOURCE_SHA: head,
		BASE_PATH: '/dev'
	};
	const argv = ['seal', built(), path.join(root, 'receipt')];
	assert.throws(() => site.main(argv, actual, checkout), /capture limit/);
}

/** The legal pages are in no build before their publisher approves them. */
function routes() {
	const facts = require(repoPaths.abs('site', 'content/legal/facts.json'));
	const legal = site.SITE_ROUTES.filter((route) => route.startsWith('/legal/'));
	assert.equal(legal.length > 0, Boolean(facts.reviewed));
	assert.ok(site.SITE_ROUTES.some((route) => /^\/compare\/[a-z0-9-]+-vs-[a-z0-9-]+$/.test(route)));

	// The same module over unapproved facts lists no legal page.
	const approved = require.resolve(repoPaths.abs('site', 'content/legal/facts.json'));
	const script = require.resolve('../ci/release/site-artifact.cjs');
	const [factsEntry, scriptEntry] = [require.cache[approved], require.cache[script]];
	require.cache[approved] = { ...factsEntry, exports: { ...facts, reviewed: false } };
	delete require.cache[script];
	try {
		assert.ok(!require(script).SITE_ROUTES.some((route) => route.startsWith('/legal/')));
	} finally {
		require.cache[approved] = factsEntry;
		require.cache[script] = scriptEntry;
	}
}

try {
	handles();
	sizes();
	receiptSize();
	metadata();
	foreignFields();
	commandDomain();
	routes();
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}
console.log('Site artifact limits: passed.');
