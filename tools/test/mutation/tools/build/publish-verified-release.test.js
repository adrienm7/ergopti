// tools/test/mutation/tools/build/publish-verified-release.test.js

/**
 * ==============================================================================
 * MODULE: Verified Draft Release Publication Unit Tests
 * DESCRIPTION:
 * publish-verified-release.cjs against a fake GitHub and temporary artifacts:
 * local admission, release lookup, asset receipts, repair, publication and the
 * command line. No gh process is ever started.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import harness from './lib/linux-release-harness.cjs';

const require = createRequire(import.meta.url);
const { BUILD, load, tmp } = harness;
const { publishVerifiedRelease } = require(
	path.join(BUILD, 'release/publish-verified-release.cjs')
);

const TAG = 'v1.0.0';
const REPO = 'own.er/re-po_';
const PAGE = (page) => `repos/${REPO}/releases?per_page=100&page=${page}`;
const ASSETS = (page, id = 7) => `repos/${REPO}/releases/${id}/assets?per_page=100&page=${page}`;

const digest = (content) => `sha256:${createHash('sha256').update(content).digest('hex')}`;
const receipt = (name, content, extra = {}) => ({
	name,
	size: Buffer.byteLength(content),
	state: 'uploaded',
	digest: digest(content),
	...extra
});
const RECEIPTS = [receipt('a.bin', 'aaaa'), receipt('b.bin', 'bb')];

/** Two artifacts to publish. */
function artifacts(t) {
	const dir = tmp(t, { 'a.bin': 'aaaa', 'b.bin': 'bb' });
	return [path.join(dir, 'a.bin'), path.join(dir, 'b.bin')];
}

/**
 * A fake gh.
 * @param {object} [world]
 * @param {(page: number, draft: boolean) => unknown} [world.releases] Release pages.
 * @param {(page: number, draft: boolean, reads: number) => unknown} [world.assets] Asset pages.
 * @param {unknown} [world.graphql] The GraphQL answer.
 */
function github({ releases, assets, graphql } = {}) {
	const calls = [];
	let draft = true;
	let reads = 0;
	const run = (args) => {
		calls.push(args);
		if (args[0] === 'release') {
			if (args[1] === 'edit') draft = false;
			return '';
		}
		if (args[1] === 'graphql') return JSON.stringify(graphql);
		const page = Number(/&page=(\d+)$/.exec(args[1])[1]);
		if (args[1].includes('/assets?')) {
			if (page === 1) reads++;
			return JSON.stringify(assets ? assets(page, draft, reads) : RECEIPTS);
		}
		return JSON.stringify(releases ? releases(page, draft) : [{ id: 7, tag_name: TAG, draft }]);
	};
	return { run, calls };
}

const publish = (t, world, files) => {
	const gh = github(world);
	return { gh, call: () => publishVerifiedRelease(TAG, REPO, files ?? artifacts(t), gh.run) };
};

test('a complete draft is verified, published once and verified again', (t) => {
	const { gh, call } = publish(t);
	assert.equal(call(), 2);
	assert.deepEqual(gh.calls, [
		['api', PAGE(1)],
		['api', ASSETS(1)],
		['release', 'edit', TAG, '--repo', REPO, '--draft=false'],
		['api', PAGE(1)],
		['api', ASSETS(1)]
	]);
});

test('a tag and a repository are required, and the repository is owner/name', (t) => {
	const files = artifacts(t);
	const run = () => assert.fail('no GitHub call expected');
	for (const [tag, repository] of [
		['', REPO],
		[5, REPO],
		[TAG, ''],
		[TAG, 5]
	])
		assert.throws(() => publishVerifiedRelease(tag, repository, files, run), {
			message: 'A release tag and repository are required.'
		});
	for (const repository of ['a', 'a/b/c', 'a b/c', 'a/b c', ' a/b', 'a/b '])
		assert.throws(() => publishVerifiedRelease(TAG, repository, files, run), {
			message: 'Invalid GitHub repository.'
		});
});

test('artifacts must be distinct non-empty regular files', (t) => {
	const dir = tmp(t, { 'a.bin': 'a', empty: '', 'sub/a.bin': 'b' });
	const file = path.join(dir, 'a.bin');
	fs.symlinkSync(file, path.join(dir, 'link'));
	const refuse = (files, message) =>
		assert.throws(() => publishVerifiedRelease(TAG, REPO, files, () => assert.fail()), {
			message
		});
	refuse(undefined, 'No release artifacts supplied.');
	refuse('a', 'No release artifacts supplied.');
	refuse([], 'No release artifacts supplied.');
	refuse([5], 'Invalid release artifact path.');
	refuse([''], 'Invalid release artifact path.');
	refuse([file, path.join(dir, 'sub/a.bin')], 'Duplicate release artifact name: a.bin.');
	for (const bad of [path.join(dir, 'empty'), path.join(dir, 'link'), path.join(dir, 'sub')])
		refuse([bad], `Release artifact is not a nonempty regular file: ${bad}.`);
});

/** Loads the publisher with a fake filesystem. */
const withFs = (overrides) =>
	load('release/publish-verified-release.cjs', {
		main: false,
		fakes: { 'node:fs': { ...fs, ...overrides } }
	}).exports.publishVerifiedRelease;

/** Whether the descriptor's stat differs in one field on the given call. */
function changingStat(call, change) {
	let count = 0;
	return (descriptor) => {
		const stat = fs.fstatSync(descriptor);
		const copy = { isFile: () => true };
		for (const key of ['dev', 'ino', 'size', 'mtimeMs', 'ctimeMs']) copy[key] = stat[key];
		return ++count === call ? { ...copy, ...change } : copy;
	};
}

test('a file replaced between listing and opening is refused and closed', (t) => {
	const [file] = artifacts(t);
	for (const change of [
		{ isFile: () => false },
		{ dev: -1 },
		{ ino: -1 },
		{ size: -1 },
		{ mtimeMs: -1 },
		{ ctimeMs: -1 }
	]) {
		const closed = [];
		const run = withFs({
			fstatSync: changingStat(1, change),
			closeSync: (descriptor) => (closed.push(descriptor), fs.closeSync(descriptor))
		});
		assert.throws(() => run(TAG, REPO, [file], () => assert.fail()), {
			message: `Release artifact changed before hashing: ${file}.`
		});
		assert.equal(closed.length, 1);
	}
});

test('a file changed while it is hashed is refused', (t) => {
	const [file] = artifacts(t);
	for (const change of [{ size: -1 }, { mtimeMs: -1 }, { ctimeMs: -1 }]) {
		const run = withFs({ fstatSync: changingStat(2, change) });
		assert.throws(() => run(TAG, REPO, [file], () => assert.fail()), {
			message: `Release artifact changed while hashing: ${file}.`
		});
	}
});

test('the file is opened without following links and hashed over short reads', (t) => {
	const files = artifacts(t);
	const flags = [];
	const run = withFs({
		openSync: (file, mode) => (flags.push(mode), fs.openSync(file, mode)),
		readSync: (fd, buffer, offset, length, position) => {
			assert.equal(length, 1024 * 1024);
			assert.equal(position, null);
			return fs.readSync(fd, buffer, offset, 3, position);
		}
	});
	assert.equal(run(TAG, REPO, files, github().run), 2);
	const expected = fs.constants.O_RDONLY | fs.constants.O_NOFOLLOW | fs.constants.O_NONBLOCK;
	assert.deepEqual(flags, [expected, expected]);
});

test('an asset that is absent or differs is uploaded again', (t) => {
	const files = artifacts(t);
	for (const wrong of [null, { state: 'starter' }, { size: 3 }, { digest: digest('other') }]) {
		const { gh, call } = publish(
			t,
			{
				assets: (page, draft, reads) =>
					reads === 1 ? [RECEIPTS[0], ...(wrong ? [receipt('b.bin', 'bb', wrong)] : [])] : RECEIPTS
			},
			files
		);
		assert.equal(call(), 2);
		assert.deepEqual(
			gh.calls.filter((args) => args[1] === 'upload'),
			[['release', 'upload', TAG, files[1], '--repo', REPO, '--clobber']]
		);
	}
});

test('two repairs are attempted, then the release stays a draft', (t) => {
	const files = artifacts(t);
	const repaired = publish(
		t,
		{ assets: (page, draft, reads) => (reads < 3 ? [] : RECEIPTS) },
		files
	);
	assert.equal(repaired.call(), 2);
	const uploads = repaired.gh.calls.filter((args) => args[1] === 'upload');
	assert.deepEqual(uploads, [
		['release', 'upload', TAG, ...files, '--repo', REPO, '--clobber'],
		['release', 'upload', TAG, ...files, '--repo', REPO, '--clobber']
	]);
	const failed = publish(t, { assets: () => [] }, files);
	assert.throws(failed.call, {
		message: 'Release remains a draft: missing or incomplete assets: a.bin, b.bin.'
	});
	assert.equal(failed.gh.calls.filter((args) => args[1] === 'upload').length, 2);
	assert.equal(failed.gh.calls.filter((args) => args[1] === 'edit').length, 0);
});

test('assets lost by publication are reported', (t) => {
	const { call } = publish(t, { assets: (page, draft) => (draft ? RECEIPTS : []) });
	assert.throws(call, { message: 'Published release lost verified assets: a.bin, b.bin.' });
});

test('the release state must be the expected one', (t) => {
	const still = publish(t, {
		releases: () => [{ id: 7, tag_name: TAG, draft: true }]
	});
	assert.throws(still.call, {
		message: 'GitHub did not acknowledge the expected published release state.'
	});
	const early = publish(t, {
		releases: () => [{ id: 7, tag_name: TAG, draft: false }]
	});
	assert.throws(early.call, {
		message: 'GitHub did not acknowledge the expected draft release state.'
	});
});

test('an invalid or duplicate receipt is refused', (t) => {
	const files = artifacts(t);
	const good = RECEIPTS[0];
	for (const bad of [
		[null],
		[{ ...good, name: 5 }],
		[{ ...good, name: '' }],
		[{ ...good, size: 1.5 }],
		[{ ...good, size: -1 }],
		[{ ...good, state: null }],
		[good, good]
	])
		assert.throws(publish(t, { assets: () => bad }, files).call, {
			message: 'GitHub returned an invalid or duplicate release asset receipt.'
		});
	const extra = { ...good, name: 'other', size: 0 };
	assert.equal(publish(t, { assets: () => [...RECEIPTS, extra] }, files).call(), 2);
});

const filler = (length, value = null) => Array.from({ length }, () => value);

test('release and asset pages are read until a short one', (t) => {
	const { gh, call } = publish(t, {
		releases: (page, draft) =>
			page === 1 ? filler(100, { tag_name: 'other' }) : [null, { id: 1, tag_name: TAG, draft }],
		assets: (page) =>
			page === 1 ? filler(100).map((_, i) => ({ name: `x${i}`, size: 0, state: 's' })) : RECEIPTS
	});
	assert.equal(call(), 2);
	assert.deepEqual(
		gh.calls.slice(0, 4),
		[PAGE(1), PAGE(2), ASSETS(1, 1), ASSETS(2, 1)].map((route) => ['api', route])
	);
});

test('an oversized or non-list page is refused', (t) => {
	for (const bad of [{}, filler(101)]) {
		assert.throws(publish(t, { releases: () => bad }).call, {
			message: 'GitHub returned an invalid paginated release list.'
		});
		assert.throws(publish(t, { assets: () => bad }).call, {
			message: 'GitHub returned an invalid paginated asset inventory.'
		});
	}
});

test('pagination is bounded at a thousand pages', (t) => {
	const releases = publish(t, { releases: () => filler(100, 0) });
	assert.throws(releases.call, { message: 'GitHub release list exceeds the pagination bound.' });
	assert.equal(releases.gh.calls.length, 1000);
	const assets = publish(t, { assets: () => filler(100, 0) });
	assert.throws(assets.call, { message: 'GitHub asset inventory exceeds the pagination bound.' });
	assert.equal(assets.gh.calls.length, 1001);
});

const node = (databaseId, tagName = TAG, isDraft = true) => ({ databaseId, tagName, isDraft });
const listing = (nodes) => ({ data: { repository: { releases: { nodes } } } });

test('a draft missing from the REST list is found through GraphQL', (t) => {
	const files = artifacts(t);
	const gh = github({
		releases: (page, draft) => (draft ? [] : [{ id: 7, tag_name: TAG, draft }]),
		graphql: listing([null, node(3, 'other'), node(7)])
	});
	assert.equal(publishVerifiedRelease(TAG, REPO, files, gh.run), 2);
	assert.deepEqual(gh.calls[1], [
		'api',
		'graphql',
		'-f',
		'query=query($owner:String!,$name:String!){repository(owner:$owner,name:$name){releases(first:20,orderBy:{field:CREATED_AT,direction:DESC}){nodes{databaseId tagName isDraft}}}}',
		'-F',
		'owner=own.er',
		'-F',
		'name=re-po_'
	]);
	assert.deepEqual(gh.calls[2], ['api', ASSETS(1)]);
});

test('an invalid GraphQL answer is refused', (t) => {
	const files = artifacts(t);
	for (const graphql of [
		null,
		{},
		{ data: null },
		{ data: {} },
		{ data: { repository: {} } },
		listing({}),
		listing(filler(21))
	])
		assert.throws(publish(t, { releases: () => [], graphql }, files).call, {
			message: 'GitHub returned an invalid GraphQL release list.'
		});
	assert.throws(publish(t, { releases: () => [], graphql: listing(filler(20)) }, files).call, {
		message: `GitHub lists 0 releases named ${TAG}, expected exactly one.`
	});
});

test('exactly one release with a usable identity must carry the tag', (t) => {
	const files = artifacts(t);
	const twice = [
		{ id: 1, tag_name: TAG, draft: true },
		{ id: 2, tag_name: TAG, draft: true }
	];
	assert.throws(publish(t, { releases: () => twice }, files).call, {
		message: `GitHub lists 2 releases named ${TAG}, expected exactly one.`
	});
	for (const id of [0, -1, 1.5, '7', undefined])
		assert.throws(
			publish(t, { releases: () => [{ id, tag_name: TAG, draft: true }] }, files).call,
			{ message: 'GitHub did not acknowledge the expected release identity.' }
		);
});

test('every read goes through the server retry', (t) => {
	let reads = 0;
	const loaded = load('release/publish-verified-release.cjs', {
		main: false,
		fakes: {
			'../../ci/runner/github-api-read.cjs': {
				readWithServerRetry: (read) => (reads++, read())
			}
		}
	});
	const gh = github({
		releases: (page, draft) => (draft ? [] : [{ id: 7, tag_name: TAG, draft }]),
		graphql: listing([node(7)])
	});
	assert.equal(loaded.exports.publishVerifiedRelease(TAG, REPO, artifacts(t), gh.run), 2);
	assert.equal(reads, 5);
});

/** Loads the command line over a fake gh process. */
function cli(argv, respond, main = true) {
	const spawned = [];
	const got = load('release/publish-verified-release.cjs', {
		argv,
		main,
		fakes: {
			'node:child_process': {
				spawnSync: (...args) => (spawned.push(args), respond(args[1]))
			}
		}
	});
	return { ...got, spawned };
}

test('the command publishes through gh with bounded output and time', (t) => {
	const files = artifacts(t);
	const gh = github();
	const got = cli([TAG, REPO, ...files], (args) => ({ status: 0, stdout: gh.run(args) }));
	assert.deepEqual(got.log, [`Published ${TAG} after verifying 2 uploaded release assets.`]);
	assert.equal(got.proc.exitCode, undefined);
	assert.deepEqual(got.spawned[0], [
		'gh',
		['api', PAGE(1)],
		{ encoding: 'utf8', timeout: 120000, maxBuffer: 16 * 1024 * 1024 }
	]);
});

test('a refused gh operation is reported', (t) => {
	const files = artifacts(t);
	for (const [result, message] of [
		[{ error: new Error('no gh'), status: 0, stdout: '[]' }, 'no gh'],
		[
			{ status: 4, stdout: '[]', stderr: ' HTTP 404 \n' },
			'GitHub release operation failed (4): HTTP 404'
		]
	]) {
		const got = cli([TAG, REPO, ...files], () => result);
		assert.deepEqual(got.err, [`::error::${message}`]);
		assert.equal(got.proc.exitCode, 1);
		assert.deepEqual(got.log, []);
	}
});

test('requiring the module runs no command', () => {
	const got = cli([], () => assert.fail(), false);
	assert.deepEqual(got.err, []);
	assert.equal(got.proc.exitCode, undefined);
});
