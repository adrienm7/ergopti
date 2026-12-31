// tools/test/test-site-artifact.cjs

/**
 * ==============================================================================
 * MODULE: Site Artifact Tests
 * DESCRIPTION:
 * The files of one site build are sealed in a receipt, and only those exact
 * files, built from that source for that target, are received again. Planted
 * trees prove each refusal, the capacity limits, and both commands the workflow
 * runs.
 *
 * FEATURES & RATIONALE:
 * 1. A file replaced or grown while it is read is modelled by wrapping the two
 *    file system calls that observe it, since a real race cannot be timed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync, spawnSync } = require('node:child_process');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const site = require('../ci/release/site-artifact.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');

const CLI = path.join(__dirname, '..', 'ci', 'release/site-artifact.cjs');
const SHA = 'a'.repeat(40);
const sha256 = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');
const CNAME = Buffer.from('fixture.invalid\n');
const context = (changes = {}) => ({
	source_sha: SHA,
	run_id: '123',
	run_attempt: '1',
	target: 'dev',
	base_path: '/dev',
	lock_sha256: 'b'.repeat(64),
	...changes
});
const version = (producer = context()) =>
	site.canonical({
		branch: producer.target,
		base_path: producer.base_path,
		source_sha: producer.source_sha
	});

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'site-artifact-'));
let folders = 0;
/** Plants a tree of files, by relative path, in a folder of its own. */
function plant(files) {
	const folder = path.join(root, `tree-${++folders}`);
	fs.mkdirSync(folder);
	for (const [name, content] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(folder, name)), { recursive: true });
		fs.writeFileSync(path.join(folder, name), content);
	}
	return folder;
}
const built = (changes = {}) =>
	plant({
		'index.html': '<!doctype html>',
		'version.json': version(),
		CNAME,
		'fr/page/index.html': 'page',
		...changes
	});

/** Runs a step while one file system call answers something else. */
function withCall(name, replacement, step) {
	const original = fs[name];
	fs[name] = replacement(original);
	try {
		return step();
	} finally {
		fs[name] = original;
	}
}

function checkFileHash() {
	const folder = plant({ a: 'hello', empty: '' });
	const file = path.join(folder, 'a');
	assert.deepEqual(site.fileHash(file), { bytes: 5, sha256: sha256('hello') });
	assert.deepEqual(site.fileHash(file, { capture: true }), {
		bytes: 5,
		sha256: sha256('hello'),
		content: Buffer.from('hello')
	});
	assert.deepEqual(site.fileHash(path.join(folder, 'empty')), { bytes: 0, sha256: sha256('') });
	assert.equal(site.fileHash(file, { maximumBytes: 5 }).bytes, 5);
	assert.throws(() => site.fileHash(file, { maximumBytes: 4 }), /exceeds the capture limit/);
	fs.symlinkSync(file, path.join(folder, 'link'));
	for (const refused of [folder, path.join(folder, 'link')])
		assert.throws(() => site.fileHash(refused), /only ordinary files/);
	assert.throws(() => site.fileHash(path.join(folder, 'absent')), /ENOENT/);

	// Several reads of one file are hashed as one.
	const large = plant({ big: Buffer.alloc(200000, 7) });
	const captured = site.fileHash(path.join(large, 'big'), { capture: true });
	assert.equal(captured.bytes, 200000);
	assert.equal(captured.sha256, sha256(Buffer.alloc(200000, 7)));
	assert.ok(captured.content.equals(Buffer.alloc(200000, 7)));
}

/** Windows defines neither flag of the reader: a file is read all the same. */
function checkWithoutPosixFlags() {
	const Module = require('node:module');
	const script = require.resolve('../ci/release/site-artifact.cjs');
	const constants = { ...fs.constants, O_NOFOLLOW: undefined, O_NONBLOCK: undefined };
	const load = Module._load;
	const loaded = require.cache[script];
	delete require.cache[script];
	Module._load = (name, ...rest) =>
		name === 'node:fs' ? { ...fs, constants } : load(name, ...rest);
	try {
		const file = path.join(plant({ a: 'abc' }), 'a');
		assert.equal(require(script).fileHash(file).sha256, sha256('abc'));
	} finally {
		Module._load = load;
		require.cache[script] = loaded;
	}
}

/** A file that changes under the reader is never admitted. */
function checkRaces() {
	const folder = plant({ a: 'hello', b: 'other' });
	const file = path.join(folder, 'a');
	const stats = (nth, field) => (original) => {
		let calls = 0;
		return (target, options) => {
			const stat = original(target, options);
			if (++calls === nth) stat[field] += 1n;
			return stat;
		};
	};
	for (const field of ['dev', 'ino', 'size', 'mtimeNs', 'ctimeNs'])
		assert.throws(
			() => withCall('fstatSync', stats(1, field), () => site.fileHash(file)),
			/file changed before capture/,
			field
		);
	for (const field of ['ino', 'size', 'mtimeNs', 'ctimeNs']) {
		assert.throws(
			() => withCall('fstatSync', stats(2, field), () => site.fileHash(file)),
			/file changed during capture/,
			field
		);
		assert.throws(
			() => withCall('lstatSync', stats(2, field), () => site.fileHash(file)),
			/file changed during capture/,
			field
		);
	}
	// A path stat without a volume number (Windows) still matches the handle's.
	const noVolume = (original) => (target, options) =>
		Object.assign(original(target, options), { dev: 0n });
	assert.equal(withCall('lstatSync', noVolume, () => site.fileHash(file)).bytes, 5);
	assert.equal(withCall('fstatSync', noVolume, () => site.fileHash(file)).bytes, 5);

	const grown = (original) => (handle, buffer, at, length, position) => {
		const read = original(handle, buffer, at, length, position);
		return read === 0 ? 0 : read + 1;
	};
	assert.throws(
		() => withCall('readSync', grown, () => site.fileHash(file)),
		/file grew during capture/
	);
	assert.throws(
		() =>
			withCall(
				'readSync',
				() => () => 0,
				() => site.fileHash(file)
			),
		/short file capture/
	);
}

function checkMembers() {
	const folder = plant({ b: '2', 'a/c': '33', 'a-b': '4' });
	assert.deepEqual(site.members(folder), [
		{ path: 'a-b', bytes: 1, sha256: sha256('4') },
		{ path: 'a/c', bytes: 2, sha256: sha256('33') },
		{ path: 'b', bytes: 1, sha256: sha256('2') }
	]);
	assert.throws(() => site.members(plant({})), /empty site artifact/);
	assert.throws(() => site.members(path.join(folder, 'b')), /linked or non-directory/);
	const linked = plant({ a: '1' });
	fs.symlinkSync(folder, path.join(linked, 'sub'));
	assert.throws(() => site.members(linked), /only ordinary files/);
	fs.symlinkSync(folder, path.join(root, 'linked-root'));
	assert.throws(() => site.members(path.join(root, 'linked-root')), /linked or non-directory/);
	const backslash = plant({ 'a\\b': '1' });
	assert.throws(() => site.members(backslash), /unsafe site member name/);
	const moving = (original) => {
		let calls = 0;
		return (target, options) => {
			const stat = original(target, options);
			if (target === folder && ++calls === 2) stat.mtimeNs += 1n;
			return stat;
		};
	};
	assert.throws(
		() => withCall('lstatSync', moving, () => site.members(folder)),
		/directory changed during capture/
	);
}

function checkReceiptRules() {
	const member = (changes = {}) => ({ path: 'a', bytes: 1, sha256: 'c'.repeat(64), ...changes });
	const receipt = (members, changes = {}) => ({
		schema_version: 1,
		...context(),
		members,
		...changes
	});
	const accepts = (value) => assert.doesNotThrow(() => site.validateReceipt(value));
	const refuses = (value, reason) => assert.throws(() => site.validateReceipt(value), reason);
	accepts(receipt([member(), member({ path: 'b/c', bytes: 0 })]));
	for (const bad of [null, [], 'text']) refuses(bad, /Site artifact refused: expected an object\./);
	refuses(receipt([member()], { extra: 1 }), /closed site artifact keys/);
	refuses(receipt([member()], { schema_version: 2 }), /unknown receipt schema/);
	for (const value of ['', SHA.slice(1), `${SHA}a`, SHA.toUpperCase(), 7])
		refuses(receipt([member()], { source_sha: value }), /invalid source SHA/);
	for (const key of ['run_id', 'run_attempt'])
		for (const value of ['', '0', '01', '1.5', 'x1', '1x', 3, String(2n ** 53n)])
			refuses(receipt([member()], { [key]: value }), /invalid CI number/);
	refuses(receipt([member()], { base_path: '' }), /BASE_PATH/);
	refuses(receipt([member()], { target: 'other' }), /main or dev/);
	for (const value of ['', 'b'.repeat(63), 'b'.repeat(65), 'g'.repeat(64), 5])
		refuses(receipt([member()], { lock_sha256: value }), /invalid lock hash/);
	for (const value of [[], null, 'a'])
		refuses(receipt(value), /empty member list|closed|Site artifact/);
	refuses(receipt([member({ extra: 1 })]), /closed site artifact keys/);
	for (const value of ['', '/a', 'a/', 'a//b', './a', 'a/..', 'a\\b', 'a\0b', 'c:a', 4])
		refuses(receipt([member({ path: value })]), /unsafe member path/);
	refuses(receipt([member(), member()]), /duplicate or unordered/);
	refuses(receipt([member({ path: 'b' }), member()]), /duplicate or unordered/);
	for (const bytes of [-1, 1.5, '1', 1024 * 1024 * 1024 + 1])
		refuses(receipt([member({ bytes })]), /invalid member size/);
	accepts(receipt([member({ bytes: 1024 * 1024 * 1024 })]));
	const gib = ['a', 'b', 'c', 'd'].map((name) => member({ path: name, bytes: 1024 * 1024 * 1024 }));
	accepts(receipt(gib));
	refuses(receipt([...gib, member({ path: 'e' })]), /exceeds total byte limit/);
	for (const value of ['', 'c'.repeat(63), 'c'.repeat(65), 'z'.repeat(64), 1])
		refuses(receipt([member({ sha256: value })]), /invalid member hash/);
	const many = Array.from({ length: 65537 }, (_, index) =>
		member({ path: String(index).padStart(6, '0') })
	);
	accepts(receipt(many.slice(0, 65536)));
	refuses(receipt(many), /too many site members/);
}

function checkSealAndVerify() {
	const directory = built();
	const receipt = site.seal(directory, context(), CNAME);
	assert.equal(receipt.schema_version, 1);
	assert.equal(receipt.run_attempt, '1');
	assert.deepEqual(
		receipt.members.map((row) => row.path),
		['CNAME', 'fr/page/index.html', 'index.html', 'version.json']
	);
	assert.deepEqual(site.verify(directory, receipt, context({ run_attempt: '3' }), CNAME), {
		files: 4,
		producer_run_attempt: '1',
		receiving_run_attempt: '3'
	});
	const later = site.seal(directory, context({ run_attempt: '2' }), CNAME);
	assert.throws(() => site.verify(directory, later, context(), CNAME), /future producing attempt/);
	for (const [key, value] of [
		['source_sha', 'd'.repeat(40)],
		['run_id', '124'],
		['lock_sha256', 'd'.repeat(64)]
	])
		assert.throws(
			() => site.verify(directory, receipt, context({ [key]: value }), CNAME),
			new RegExp(`foreign ${key}`)
		);
	assert.throws(
		() => site.verify(directory, receipt, context({ target: 'main', base_path: '' }), CNAME),
		/foreign target/
	);
	fs.writeFileSync(path.join(directory, 'index.html'), 'changed');
	assert.throws(
		() => site.verify(directory, receipt, context(), CNAME),
		/received site bytes differ/
	);

	const refused = (files, reason, expected = CNAME) =>
		assert.throws(() => site.seal(built(files), context(), expected), reason);
	refused({ 'version.json': version(context({ target: 'main', base_path: '' })) }, /version/);
	refused({ 'version.json': `${version()} ` }, /built version metadata differs/);
	refused({ CNAME: 'other.invalid\n' }, /built CNAME differs/);
	refused({ 'index.html': '' }, /built homepage is empty/);
	refused({ 'version.json': ' '.repeat(5000) }, /capture limit/);
	refused({ CNAME: 'x'.repeat(5000) }, /capture limit/);
	for (const cname of [Buffer.alloc(0), 'fixture.invalid\n', undefined])
		refused({}, /canonical domain bytes are required/, cname ?? null);
	assert.throws(() => site.seal(directory, context({ run_id: '0' }), CNAME), /invalid CI number/);
}

function checkReceiptFiles() {
	const receipt = site.seal(built(), context(), CNAME);
	const folder = plant({ good: site.canonical(receipt), empty: '' });
	assert.deepEqual(site.readReceipt(path.join(folder, 'good')), receipt);
	assert.equal(site.canonical({ a: 1 }), '{\n  "a": 1\n}\n');
	assert.throws(() => site.readReceipt(path.join(folder, 'empty')), /empty receipt file/);
	const other = path.join(folder, 'other');
	fs.writeFileSync(other, JSON.stringify(receipt));
	assert.throws(() => site.readReceipt(other), /canonical closed JSON/);
	fs.writeFileSync(other, site.canonical({ ...receipt, schema_version: 2 }));
	assert.throws(() => site.readReceipt(other), /unknown receipt schema/);
	fs.writeFileSync(other, Buffer.alloc(16 * 1024 * 1024 + 1, 32));
	assert.throws(() => site.readReceipt(other), /capture limit/);
}

function checkTestbuild() {
	const build = site.seal(built(), context(), CNAME);
	const browsers = site.SITE_BROWSERS.map((name) => ({
		name,
		routes: [...site.SITE_ROUTES],
		local_http_errors: 0,
		page_errors: 0,
		hydration: true,
		interaction: true
	}));
	const worker = context({ run_attempt: '2' });
	const tested = site.recordTestbuild(build, worker, browsers);
	assert.equal(tested.scope, 'svelte-output');
	assert.equal(tested.build_run_attempt, '1');
	assert.equal(tested.build_receipt_sha256, sha256(site.canonical(build)));
	assert.deepEqual(site.verifyTestbuild(build, tested, context({ run_attempt: '3' })), {
		build_run_attempt: '1',
		testbuild_run_attempt: '2',
		receiving_run_attempt: '3'
	});
	assert.throws(
		() => site.recordTestbuild(build, context({ run_id: '9' }), browsers),
		/foreign run_id/
	);
	assert.throws(
		() => site.recordTestbuild(build, worker, browsers.slice(0, 1)),
		/incomplete browser inventory/
	);
	const changed = (mutate) => {
		const value = structuredClone(tested);
		mutate(value);
		return () => site.verifyTestbuild(build, value, context({ run_attempt: '3' }));
	};
	assert.throws(
		changed((v) => (v.scope = 'other')),
		/foreign Testbuild scope/
	);
	for (const digest of ['', 'f'.repeat(63), 'f'.repeat(65), 9])
		assert.throws(
			changed((v) => (v.build_receipt_sha256 = digest)),
			/invalid Build receipt digest/
		);
	assert.throws(
		changed((v) => (v.build_run_attempt = '3')),
		/Testbuild predates Build/
	);
	assert.throws(
		changed((v) => (v.browsers = {})),
		/incomplete browser inventory/
	);
	assert.throws(
		changed((v) => v.browsers.reverse()),
		/foreign or repeated browser/
	);
	for (const [key, value] of [
		['local_http_errors', 1],
		['page_errors', 1],
		['hydration', 'yes'],
		['interaction', false]
	])
		assert.throws(
			changed((v) => (v.browsers[1][key] = value)),
			/did not complete every real output/
		);
	const folder = plant({ tested: site.canonical(tested) });
	assert.deepEqual(site.readTestbuild(path.join(folder, 'tested')), tested);
	fs.writeFileSync(path.join(folder, 'tested'), Buffer.alloc(64 * 1024 + 1, 32));
	assert.throws(() => site.readTestbuild(path.join(folder, 'tested')), /capture limit/);
}

/** The browser proof visits each page once, in both languages. */
function checkRoutes() {
	assert.equal(new Set(site.SITE_ROUTES).size, site.SITE_ROUTES.length);
	for (const route of site.SITE_ROUTES) assert.match(route, /^\/(?:[a-z0-9-]+(?:\/[a-z0-9-]+)*)?$/);
	const french = site.SITE_ROUTES.filter((route) => route === '/fr' || route.startsWith('/fr/'));
	assert.ok(french.length > 0);
	for (const route of french) assert.ok(site.SITE_ROUTES.includes(route.slice(3) || '/'), route);
	assert.deepEqual(site.SITE_BROWSERS, ['chromium', 'webkit']);
}

/** Both commands, in a checkout of its own. */
function checkCommands() {
	const checkout = plant({ 'package-lock.json': '{}\n', [repoPaths.rel('site.cname')]: CNAME });
	const git = (...args) =>
		execFileSync('git', ['-c', 'user.name=t', '-c', 'user.email=t@invalid', ...args], {
			cwd: checkout,
			encoding: 'utf8',
			env: require('./lib/isolated-git-env.cjs').isolatedGitEnv()
		}).trim();
	git('init', '-q');
	git('add', '-A');
	git('commit', '-q', '--no-gpg-sign', '-m', 'planted');
	const head = git('rev-parse', 'HEAD');
	const env = {
		...require('./lib/isolated-git-env.cjs').isolatedGitEnv(),
		GITHUB_ACTIONS: 'true',
		GITHUB_SHA: head,
		GITHUB_RUN_ID: '7',
		GITHUB_RUN_ATTEMPT: '1',
		ERGOPTI_SITE_TARGET: 'dev',
		ERGOPTI_SITE_SOURCE_SHA: head,
		BASE_PATH: '/dev'
	};
	assert.deepEqual(site.ciContext(env, checkout), {
		source_sha: head,
		run_id: '7',
		run_attempt: '1',
		target: 'dev',
		base_path: '/dev',
		lock_sha256: sha256('{}\n')
	});
	assert.throws(() => site.ciContext({ ...env, GITHUB_ACTIONS: '' }, checkout), /actual GitHub/);
	// The refusal carries what Git said of a folder that is no checkout.
	assert.throws(() => site.ciContext(env, plant({ a: '' })), /\nfatal: not a git repository/);
	assert.throws(() => site.ciContext({ ...env, GITHUB_RUN_ID: '' }, checkout), /invalid CI number/);
	const directory = plant({
		'index.html': 'x',
		CNAME,
		'version.json': version(context({ source_sha: head }))
	});
	const receipt = path.join(root, `receipt-${folders}.json`);
	const run = (...args) =>
		spawnSync(process.execPath, [CLI, ...args], {
			cwd: checkout,
			env,
			encoding: 'utf8',
			timeout: HANG_BOUND_MS
		});
	const sealed = run('seal', directory, receipt);
	assert.equal(sealed.status, 0, sealed.stderr);
	assert.equal(sealed.stdout, 'Site artifact sealed: 3 exact files.\n');
	assert.equal(site.readReceipt(receipt).source_sha, head);
	const received = run('verify', directory, receipt);
	assert.equal(received.stdout, 'Site artifact received: 3 exact files.\n', received.stderr);
	// The receipt is never overwritten, nor stored in the tree it describes.
	assert.match(run('seal', directory, receipt).stderr, /EEXIST/);
	for (const inside of [path.join(directory, 'r.json'), directory])
		assert.match(run('seal', directory, inside).stderr, /receipt must be outside the site tree/);
	const beside = `${directory}..receipt`;
	assert.equal(run('seal', directory, beside).status, 0);
	for (const args of [[], ['check', directory, receipt], ['seal', directory]]) {
		const refused = run(...args);
		assert.notEqual(refused.status, 0, args.join(' '));
		assert.match(refused.stderr, /usage: site-artifact\.cjs <seal\|verify>/);
	}
}

try {
	checkFileHash();
	checkWithoutPosixFlags();
	checkRaces();
	checkMembers();
	checkReceiptRules();
	checkSealAndVerify();
	checkReceiptFiles();
	checkTestbuild();
	checkRoutes();
	checkCommands();
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}

console.log('Site artifact: passed.');
