// tools/test/mutation/tools/ci/files-without-posix-flags.test.js

/**
 * ==============================================================================
 * MODULE: Release File Readers Without The POSIX Open Flags
 * DESCRIPTION:
 * Windows has no O_NOFOLLOW and no O_NONBLOCK. Reads one file there with the readers
 * a release trusts: the bounded image and the site artifact ({tools.ci}), the
 * published assets and the archives of macOS ({tools}/build).
 *
 * ROOT CAUSE ENCODED:
 * The Linux lanes always have both flags, so nothing showed that a reader still opens
 * a file for reading only, and still refuses a link, on the system without them.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { load, tool } from '../lib/load-source.js';

const TEXT = 'whole file';
const DIGEST = crypto.createHash('sha256').update(TEXT).digest('hex');

/** fs as Windows gives it: without the two flags; `opened` collects the flags asked. */
function windowsFs(opened) {
	const constants = Object.fromEntries(
		Object.entries(fs.constants).filter(([name]) => !/^O_(NOFOLLOW|NONBLOCK)$/.test(name))
	);
	return {
		...fs,
		constants,
		openSync: (file, flags) => (opened.push(flags), fs.openSync(file, flags))
	};
}

/** Each reader, by the file it reads: returns what it found there. */
const READERS = {
	'the bounded image': [
		tool('ci', 'runner', 'bounded-image.cjs'),
		({ readBounded }, file) => readBounded(file, 64, 'Image').toString(),
		TEXT
	],
	'the site artifact': [
		tool('ci', 'release', 'site-artifact.cjs'),
		({ fileHash }, file) => fileHash(file).sha256,
		DIGEST
	],
	'the published assets': [
		tool('build', 'publish-verified-release.cjs'),
		({ publishVerifiedRelease }, file) => {
			let draft = true;
			const asset = { name: path.basename(file), size: TEXT.length, state: 'uploaded' };
			const assets = [{ ...asset, digest: `sha256:${DIGEST}` }];
			const gh = (args) => {
				if (args[1] === 'edit') draft = false;
				assert.notEqual(args[1], 'upload', 'the hash read here is the one GitHub holds');
				if (args[0] === 'release') return '';
				const releases = [{ id: 1, tag_name: 'v1.0.0', draft }];
				return JSON.stringify(args[1].includes('/assets') ? assets : releases);
			};
			return publishVerifiedRelease('v1.0.0', 'someone/project', [file], gh);
		},
		1
	]
};

for (const [name, [script, read, expected]] of Object.entries(READERS))
	test(`${name} is opened for reading only where the flags are missing`, (t) => {
		const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'no-flags-'));
		t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
		const file = path.join(folder, 'file.bin');
		fs.writeFileSync(file, TEXT);
		const opened = [];
		const { exports } = load(script, { fakes: { fs: windowsFs(opened), child_process: {} } });
		assert.equal(read(exports, file), expected);
		assert.deepEqual(opened, [fs.constants.O_RDONLY]);
		const link = path.join(folder, 'link.bin');
		fs.symlinkSync(file, link);
		assert.throws(() => read(exports, link), /regular|ordinary/);
		assert.equal(opened.length, 1, 'a link is refused before it is opened');
	});

test('a macOS archive is opened for reading only where the flags are missing', (t) => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'no-flags-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const [file, link] = ['file.bin', 'link.bin'].map((name) => path.join(folder, name));
	fs.writeFileSync(file, TEXT);
	fs.symlinkSync(file, link);
	const opened = [];
	const { bytes } = load(tool('build', 'macos-release-publication.cjs'), {
		fakes: { fs: windowsFs(opened), child_process: {} }
	}).exports;
	assert.equal(bytes(file).toString(), TEXT);
	assert.throws(() => bytes(link), /not a nonempty regular file/);
	assert.deepEqual(opened, [fs.constants.O_RDONLY, fs.constants.O_RDONLY]);
});
