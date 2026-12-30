// tools/test/mutation/tools/build/macos-release-published.test.js

/**
 * ==============================================================================
 * MODULE: macOS Published Archive Mutation Suite
 * DESCRIPTION:
 * Pins the published-release selection and download of
 * macos-release-publication.cjs with a fake gh tool.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { defaults, ok, sha } from './lib/macos-publication.js';
import { refuses, require, source, temporary } from './lib/macos-release.js';

const { selectPublished, downloadPublished } = require(
	source('macos/release/macos-release-publication.cjs')
);

// ===== Published selection =====

const asset = (name, over = {}) => ({ name, digest: `sha256:${'a'.repeat(64)}`, size: 5, ...over });
const release = (assets, over = {}) => ({ isDraft: false, tagName: 'v1', assets, ...over });
const select = (value, tag = 'v1') => selectPublished(value, tag, { defaults });

test('the preferred published asset wins, the zip only when it is absent', () => {
	const both = release([asset('App.app.zip'), asset('App.app.tar.xz', { size: 9 })]);
	assert.deepEqual(select(both), {
		name: 'App.app.tar.xz',
		format: 'tar.xz',
		sha256: 'a'.repeat(64),
		size: 9
	});
	assert.equal(select(release([asset('App.app.zip')])).format, 'zip');
});

test('an unpublished or malformed inventory is refused', () => {
	const good = release([asset('App.app.zip')]);
	for (const [value, tag] of [
		[good, ''],
		[release([asset('App.app.zip')], { tagName: 4 }), 4],
		[null, 'v1'],
		[release([], { isDraft: true }), 'v1'],
		[release([], { isDraft: undefined }), 'v1'],
		[good, 'v2'],
		[release({ length: 0 }), 'v1'],
		[release([null]), 'v1'],
		[release(['x']), 'v1'],
		[release([asset('App.app.zip'), null]), 'v1'],
		[release([asset('App.app.zip'), 'x']), 'v1']
	])
		refuses(() => select(value, tag), 'Published release inventory refused.');
	refuses(() => select(release([asset('other')])), 'Published release has no declared archive.');
	refuses(
		() => select(release([asset('App.app.tar.xz'), asset('App.app.tar.xz')])),
		'Published archive inventory is ambiguous.'
	);
});

test('a selected asset needs a SHA-256 digest and a positive size', () => {
	const hash = 'a'.repeat(64);
	for (const over of [
		{ digest: [`sha256:${hash}`] },
		{ digest: hash },
		{ digest: `xsha256:${hash}` },
		{ digest: `sha256:${hash}0` },
		{ size: 1.5 },
		{ size: 0 },
		{ size: -2 }
	])
		refuses(
			() => select(release([asset('App.app.tar.xz', over), asset('App.app.zip')])),
			'Published archive integrity receipt refused.'
		);
});

// ===== Download =====

/** A gh fake answering one release and writing the downloaded bytes. */
function gh(t, { payload = 'data', size = 4, body } = {}) {
	const directory = path.join(temporary(t), 'download');
	const calls = [];
	const execute = (tool, args) => {
		calls.push([tool, args]);
		if (args[0] === 'api')
			return ok(
				body ??
					JSON.stringify({
						draft: false,
						tag_name: 'v1+a',
						assets: [asset('App.app.zip', { digest: `sha256:${sha('data')}`, size })]
					})
			);
		fs.writeFileSync(path.join(directory, 'App.app.zip'), payload);
		return ok();
	};
	const download = (repository = 'o_-.9/R', tag = 'v1+a') =>
		downloadPublished(repository, tag, directory, { defaults, execute });
	return { directory, calls, download };
}

test('the selected asset is downloaded and matched with its receipt', (t) => {
	const { directory, calls, download } = gh(t);
	assert.deepEqual(download(), {
		name: 'App.app.zip',
		format: 'zip',
		sha256: sha('data'),
		size: 4
	});
	assert.deepEqual(calls, [
		['gh', ['api', 'repos/o_-.9/R/releases/tags/v1%2Ba']],
		[
			'gh',
			[
				'release',
				'download',
				'v1+a',
				'--repo',
				'o_-.9/R',
				'--pattern',
				'App.app.zip',
				'--dir',
				directory
			]
		]
	]);
});

test('owner and repository names of several characters are accepted', (t) => {
	const { calls, download } = gh(t);
	download('owner/repo');
	assert.deepEqual(calls[0][1], ['api', 'repos/owner/repo/releases/tags/v1%2Ba']);
});

test('an invalid repository or tag runs nothing', (t) => {
	const { calls, download } = gh(t);
	for (const [repository, tag] of [
		[['o/r'], 'v'],
		['o', 'v'],
		['!o/r', 'v'],
		['o/r!', 'v'],
		['o/r/x', 'v'],
		['o!/r', 'v'],
		['o/r', ''],
		['o/r', 4]
	])
		refuses(() => download(repository, tag), 'Published release identity refused.');
	assert.equal(calls.length, 0);
});

test('a REST answer that is not an object is refused', (t) => {
	for (const body of ['null', '4', '[]', '"x"']) {
		const { directory, download } = gh(t, { body });
		refuses(download, 'Published release REST inventory refused.');
		assert.equal(fs.existsSync(directory), false);
	}
});

test('downloaded bytes differing in size or digest are refused', (t) => {
	for (const options of [{ payload: 'DATA' }, { size: 5 }])
		refuses(gh(t, options).download, 'Published archive bytes differ from their receipt.');
});

test('an empty tag names no release, even one that carries it', () => {
	assert.throws(() => select(release([asset('App.app.zip')], { tagName: '' }), ''));
});
