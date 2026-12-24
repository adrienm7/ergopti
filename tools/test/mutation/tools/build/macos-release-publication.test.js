// tools/test/mutation/tools/build/macos-release-publication.test.js

/**
 * ==============================================================================
 * MODULE: macOS Public Archive Signing Mutation Suite
 * DESCRIPTION:
 * Pins the safe reads, native command admission, signature fragments, signing
 * receipt and published-release selection of
 * tools/build/macos-release-publication.cjs with fake signing and gh tools.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import childProcess from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { put, refuses, require, source, temporary } from './lib/macos-release.js';

const spawned = [];
let spawnAnswer = null;
childProcess.spawnSync = (...args) => {
	spawned.push(args);
	return spawnAnswer(...args);
};
const publication = require(source('macos-release-publication.cjs'));
const {
	RECEIPT,
	bindings,
	bytes,
	fragment,
	signArchives,
	validatePublication,
	selectPublished,
	downloadPublished
} = publication;

const sha = (value) => crypto.createHash('sha256').update(value).digest('hex');
const SIG = `${'A'.repeat(86)}==`;
const fragmentText = (size, signature = SIG) =>
	`sparkle:edSignature="${signature}" length="${size}"\n`;
const defaults = {
	release_assets: { x: 'App.app.tar.xz', z: 'App.app.zip' },
	release_install: {
		macos_archives: [
			{ asset_key: 'x', format: 'tar.xz' },
			{ asset_key: 'z', format: 'zip' }
		]
	}
};
const ok = (stdout = '') => ({ status: 0, signal: null, stdout });

test('the receipt name and bindings are the canonical ones', () => {
	assert.equal(RECEIPT, 'macos-publication.json');
	assert.deepEqual(bindings(), [
		{ name: 'Ergoptia.app.tar.xz', format: 'tar.xz' },
		{ name: 'Ergoptia.app.zip', format: 'zip' }
	]);
	assert.deepEqual(bindings(defaults)[1], { name: 'App.app.zip', format: 'zip' });
});

// ===== Safe reads =====

test('only a nonempty regular file is read', (t) => {
	const directory = temporary(t);
	const file = put(path.join(directory, 'f'), 'abc');
	assert.equal(bytes(file).toString(), 'abc');
	const message = 'A public archive input is not a nonempty regular file.';
	refuses(() => bytes(put(path.join(directory, 'empty'), '')), message);
	refuses(() => bytes(directory), message);
	const link = path.join(directory, 'link');
	fs.symlinkSync(file, link);
	assert.throws(() => bytes(link), { code: 'ELOOP' });
	const fifo = path.join(directory, 'fifo');
	childProcess.execFileSync('mkfifo', [fifo]);
	refuses(() => bytes(fifo), message);
	const stat = fs.lstatSync;
	fs.lstatSync = () => ({ isSymbolicLink: () => true });
	try {
		refuses(() => bytes(file), message);
	} finally {
		fs.lstatSync = stat;
	}
});

test('only an allowed absence returns null', (t) => {
	const directory = temporary(t);
	const absent = path.join(directory, 'absent');
	assert.equal(bytes(absent, true), null);
	assert.throws(() => bytes(absent), { code: 'ENOENT' });
	const link = path.join(directory, 'loop');
	fs.symlinkSync(link, link);
	assert.throws(() => bytes(link, true), { code: 'ELOOP' });
});

// ===== Fragments =====

test('a canonical fragment is split into text and signature', () => {
	const text = fragmentText(12).slice(0, -1);
	for (const value of [text, `${text}\n`])
		assert.deepEqual(fragment(value, 12), { text, signature: SIG });
});

test('every other fragment is refused', () => {
	const message = 'Public archive signature fragment refused.';
	const good = fragmentText(12).slice(0, -1);
	for (const [value, size] of [
		[undefined, 12],
		[[good], 12],
		[good, 13],
		[` ${good}`, 12],
		[`${good} `, 12],
		[`${good}\n\n`, 12],
		[fragmentText('012'), 12],
		[fragmentText(0), 0],
		[fragmentText(12, `${'A'.repeat(85)}B==`), 12],
		[fragmentText(12, `${'A'.repeat(85)}==`), 12],
		[fragmentText(12, `${'A'.repeat(84)}-A==`), 12]
	])
		refuses(() => fragment(value, size), message);
});

// ===== Signing =====

/** Two archives and a signing tool fake; `answer` may override one call. */
function signing(t, answer = () => null) {
	const directory = temporary(t);
	const payloads = { 'App.app.tar.xz': 'tar payload', 'App.app.zip': 'zip' };
	for (const [name, content] of Object.entries(payloads)) put(path.join(directory, name), content);
	const calls = [];
	const execute = (tool, args) => {
		calls.push([tool, args]);
		const override = answer(tool, args, directory);
		if (override) return override;
		return args[0] === '--verify' ? ok() : ok(fragmentText(fs.statSync(args[2]).size));
	};
	const sign = () => signArchives(directory, '/tool', '/key', { defaults, execute });
	return { directory, payloads, calls, sign };
}

test('each archive is signed, verified and bound in the receipt', (t) => {
	const { directory, payloads, calls, sign } = signing(t);
	const receipt = sign();
	const record = (name, format) => ({
		name,
		format,
		size: payloads[name].length,
		sha256: sha(payloads[name]),
		signature_name: `_${name}.sig`,
		fragment_sha256: sha(fragmentText(payloads[name].length))
	});
	assert.deepEqual(receipt, {
		schema_version: 1,
		archives: [record('App.app.tar.xz', 'tar.xz'), record('App.app.zip', 'zip')]
	});
	const file = path.join(directory, RECEIPT);
	assert.equal(fs.readFileSync(file, 'utf8'), `${JSON.stringify(receipt)}\n`);
	assert.equal(fs.statSync(file).mode & 0o777, 0o600);
	const signature = path.join(directory, '_App.app.zip.sig');
	assert.equal(fs.readFileSync(signature, 'utf8'), fragmentText(3));
	assert.equal(fs.statSync(signature).mode & 0o777, 0o600);
	const tar = path.join(directory, 'App.app.tar.xz');
	assert.deepEqual(calls.slice(0, 2), [
		['/tool', ['-f', '/key', tar]],
		['/tool', ['--verify', '-f', '/key', tar, SIG]]
	]);
	assert.equal(calls.length, 4);
});

test('the signing tool and key file must be explicit', (t) => {
	const { directory, calls } = signing(t);
	const execute = () => assert.fail('no command');
	for (const [tool, key] of [
		['', 'k'],
		[undefined, 'k'],
		[4, 'k'],
		['t', ''],
		['t', undefined],
		['t', 4]
	])
		refuses(
			() => signArchives(directory, tool, key, { defaults, execute }),
			'An explicit signing tool and key file are required.'
		);
	assert.equal(calls.length, 0);
});

test('every abnormal command result is refused', (t) => {
	for (const result of [
		{},
		{ ...ok(fragmentText(11)), error: new Error('x') },
		{ ...ok(fragmentText(11)), status: 1 },
		{ ...ok(fragmentText(11)), status: null },
		{ ...ok(fragmentText(11)), signal: 'SIGTERM' },
		{ status: 0, signal: null, stdout: Buffer.from(fragmentText(11)) }
	]) {
		const { sign } = signing(t, () => result);
		refuses(sign, 'Public archive command refused.');
	}
	const nothing = signing(t);
	refuses(
		() => signArchives(nothing.directory, 't', 'k', { defaults, execute: () => undefined }),
		'Public archive command refused.'
	);
});

test('a result without a signal field is accepted', (t) => {
	const { sign } = signing(t, (tool, args) =>
		args[0] === '--verify'
			? { status: 0, stdout: '' }
			: { status: 0, stdout: fragmentText(fs.statSync(args[2]).size) }
	);
	assert.equal(sign().archives.length, 2);
});

test('an archive changed by signing is refused', (t) => {
	const { sign } = signing(t, (tool, args) => {
		if (args[0] === '--verify') fs.appendFileSync(args[3], 'x');
		return null;
	});
	refuses(sign, 'The signed public archive changed.');
});

/** Refuses the second archive, after `interfere` touched the first signature. */
function failSecond(t, interfere = () => {}) {
	return signing(t, (tool, args, directory) => {
		if (args[0] !== '-f' || !args[2].endsWith('.zip')) return null;
		interfere(path.join(directory, '_App.app.tar.xz.sig'));
		return { status: 1, stdout: '' };
	});
}

test('a later refusal removes the signatures this run wrote', (t) => {
	const { directory, sign } = failSecond(t);
	refuses(sign, 'Public archive command refused.');
	assert.deepEqual(fs.readdirSync(directory).sort(), ['App.app.tar.xz', 'App.app.zip']);
});

test('a signature rewritten or replaced since is left alone', (t) => {
	for (const interfere of [
		(file) => fs.writeFileSync(file, 'rewritten'),
		(file) => {
			const content = fs.readFileSync(file);
			put(`${file}.new`, content);
			fs.renameSync(`${file}.new`, file);
		}
	]) {
		const { directory, sign } = failSecond(t, interfere);
		refuses(sign, 'Public archive command refused.');
		assert.equal(fs.existsSync(path.join(directory, '_App.app.tar.xz.sig')), true);
	}
});

test('the same inode on another device is not retired', (t) => {
	const stat = fs.lstatSync;
	t.after(() => (fs.lstatSync = stat));
	const { directory, sign } = failSecond(t, (file) => {
		const real = stat(file);
		fs.lstatSync = (target, ...rest) =>
			target === file ? { dev: real.dev + 1, ino: real.ino } : stat(target, ...rest);
	});
	refuses(sign, 'Public archive command refused.');
	fs.lstatSync = stat;
	assert.equal(fs.existsSync(path.join(directory, '_App.app.tar.xz.sig')), true);
});

test('a cleanup failure keeps the primary refusal', (t) => {
	const { sign } = failSecond(t, (file) => fs.unlinkSync(file));
	refuses(sign, 'Public archive command refused.');
});

test('an existing signature or receipt is never replaced', (t) => {
	for (const name of ['_App.app.tar.xz.sig', RECEIPT]) {
		const { directory, sign } = signing(t);
		put(path.join(directory, name), 'theirs');
		assert.throws(sign, { code: 'EEXIST' });
		assert.deepEqual(
			fs.readdirSync(directory).filter((file) => !file.startsWith('App.')),
			[name]
		);
		assert.equal(fs.readFileSync(path.join(directory, name), 'utf8'), 'theirs');
	}
});

test('the default executor runs the tool with a bounded text output', (t) => {
	const { directory } = signing(t);
	spawned.length = 0;
	spawnAnswer = (tool, args) =>
		args[0] === '--verify' ? ok() : ok(fragmentText(fs.statSync(args[2]).size));
	signArchives(directory, '/tool', '/key', { defaults });
	assert.deepEqual(spawned[0], [
		'/tool',
		['-f', '/key', path.join(directory, 'App.app.tar.xz')],
		{ encoding: 'utf8', maxBuffer: 4194304 }
	]);
});

// ===== Validation =====

/** A signed directory and a writer for a mutated receipt. */
function published(t) {
	const context = signing(t);
	const receipt = context.sign();
	const file = path.join(context.directory, RECEIPT);
	return {
		...context,
		receipt,
		write: (value, suffix = '\n') => fs.writeFileSync(file, JSON.stringify(value) + suffix),
		validate: () => validatePublication(context.directory, { defaults })
	};
}

test('a validated publication returns each record with its fragment', (t) => {
	const { receipt, validate } = published(t);
	assert.deepEqual(
		validate(),
		receipt.archives.map((record) => ({
			...record,
			fragment: fragmentText(record.size).slice(0, -1)
		}))
	);
});

test('a receipt that is not canonically encoded is refused', (t) => {
	const { receipt, write, validate } = published(t);
	write(receipt, '');
	refuses(validate, 'Public signing receipt encoding refused.');
});

test('a malformed receipt is refused', (t) => {
	const { receipt, write, validate } = published(t);
	const [first] = receipt.archives;
	for (const value of [
		null,
		{ ...receipt, extra: 1 },
		{ ...receipt, schema_version: 2 },
		{ schema_version: 1, archives: { length: 2 } },
		{ schema_version: 1, archives: [first] },
		{ schema_version: 1, archives: [...receipt.archives, first] }
	]) {
		write(value);
		refuses(validate, 'Public signing receipt refused.');
	}
});

test('a record that does not bind its archive is refused', (t) => {
	const { receipt, write, validate } = published(t);
	const [first, second] = receipt.archives;
	const { size, ...short } = first;
	const hash = first.sha256;
	for (const record of [
		null,
		short,
		{ ...first, extra: 1 },
		{ ...first, name: 'x' },
		{ ...first, format: 'zip' },
		{ ...first, signature_name: '_x.sig' },
		{ ...first, size: 1.5 },
		{ ...first, size: 0 },
		{ ...first, size: -1 },
		{ ...first, sha256: [hash] },
		{ ...first, sha256: `x${hash}` },
		{ ...first, sha256: `${hash}0` },
		{ ...first, sha256: hash.toUpperCase() },
		{ ...first, fragment_sha256: [hash] },
		{ ...first, fragment_sha256: `x${hash}` },
		{ ...first, fragment_sha256: `${hash}0` }
	]) {
		write({ schema_version: 1, archives: [record, second] });
		refuses(validate, 'Public signing receipt binding refused.');
	}
});

test('changed bytes are refused', (t) => {
	const message = 'Public signing receipt bytes changed.';
	const { directory, receipt, write, validate } = published(t);
	const [first, second] = receipt.archives;
	for (const change of [
		{ size: first.size + 1 },
		{ sha256: sha('other') },
		{ fragment_sha256: sha('other') }
	]) {
		write({ schema_version: 1, archives: [{ ...first, ...change }, second] });
		refuses(validate, message);
	}
	write(receipt);
	fs.writeFileSync(path.join(directory, 'App.app.zip'), 'ZIP');
	refuses(validate, message);
});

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
		[release(['x']), 'v1']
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
