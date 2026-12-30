// tools/test/mutation/tools/build/publish-linux-rpm.test.js

/**
 * ==============================================================================
 * MODULE: RPM Publication Boundary Unit Tests
 * DESCRIPTION:
 * publish-linux-rpm.cjs on temporary directories with a fake identity reader
 * and a fake rpm: admissions, refusals, the staged copy, the cleanup of a
 * failed publication and the command line.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import harness from './lib/linux-release-harness.cjs';
import products from '../../../../lib/product/products.cjs';
import { createRequire } from 'node:module';

const { BUILD, load, tmp } = harness;
const require = createRequire(import.meta.url);

const rpm = require(path.join(BUILD, 'linux/publish-linux-rpm.cjs'));

const SLUG = products.name('app', 'slug');
const EXPECTED = { name: SLUG, version: '1.2.3', arch: 'x86_64' };
const MAIN = 'z-main.rpm';

/** A native output and an empty publication root. */
function world(t, files = { [MAIN]: 'main' }) {
	const root = tmp(
		t,
		Object.fromEntries(Object.entries(files).map(([k, v]) => [`native/${k}`, v]))
	);
	fs.mkdirSync(path.join(root, 'native'), { recursive: true });
	fs.mkdirSync(path.join(root, 'published'));
	return {
		root,
		nativeRoot: path.join(root, 'native'),
		publishedRoot: path.join(root, 'published')
	};
}

/** Identity by file content: "main", "debuginfo", "debugsource" or JSON. */
function identify(file) {
	const text = fs.readFileSync(file, 'utf8');
	if (text === 'main') return { ...EXPECTED };
	if (text.startsWith('{')) return { ...EXPECTED, ...JSON.parse(text) };
	return { ...EXPECTED, name: `${SLUG}-${text}` };
}

const publish = (roots, extra = {}) =>
	rpm.publishRpmPackage({
		nativeRoot: roots.nativeRoot,
		publishedRoot: roots.publishedRoot,
		expected: EXPECTED,
		readIdentity: identify,
		...extra
	});

/** The staging directories left beside the publication root. */
const staging = (root) => fs.readdirSync(root).filter((name) => name.startsWith('.'));

test('the one main package is published under its architecture', (t) => {
	const w = world(t, {
		[MAIN]: 'main',
		'a-debug.rpm': 'debuginfo',
		'sub/b-src.rpm': 'debugsource'
	});
	const result = publish(w);
	const artifact = path.join(w.publishedRoot, 'x86_64', MAIN);
	assert.deepEqual(result, { artifact, retained: 3 });
	assert.equal(fs.readFileSync(artifact, 'utf8'), 'main');
	assert.deepEqual(staging(w.root), []);
	assert.ok(fs.existsSync(path.join(w.nativeRoot, MAIN)));
});

test('the copy is staged beside the publication root and read again', (t) => {
	const w = world(t);
	const read = [];
	publish(w, { readIdentity: (file) => (read.push(file), identify(file)) });
	assert.equal(read.length, 2);
	assert.equal(read[0], path.join(w.nativeRoot, MAIN));
	const staged = path.relative(w.root, read[1]).split(path.sep);
	assert.ok(staged[0].startsWith('.ergopti-rpm-publish-'));
	assert.equal(staged[1], MAIN);
});

test('an expected identity with an invalid field is refused', (t) => {
	const w = world(t);
	for (const field of ['name', 'version', 'arch'])
		for (const value of ['', 5, undefined, 'a\nb', 'a\rb', 'a\0b'])
			assert.throws(() => publish(w, { expected: { ...EXPECTED, [field]: value } }), {
				message: `RPM identity has an invalid ${field}`
			});
	assert.throws(() => publish(w, { expected: null }), {
		message: 'RPM identity has an invalid name'
	});
});

test('the architecture is one plain directory name', (t) => {
	const w = world(t);
	for (const arch of ['../x', 'x/', '.x', 'a b'])
		assert.throws(() => publish(w, { expected: { ...EXPECTED, arch } }), {
			message: 'invalid RPM publication architecture'
		});
});

test('both roots must be ordinary directories', (t) => {
	const w = world(t);
	const link = path.join(w.root, 'link');
	fs.symlinkSync(w.publishedRoot, link);
	const file = path.join(w.nativeRoot, MAIN);
	for (const bad of [link, file]) {
		assert.throws(() => publish({ ...w, publishedRoot: bad }), {
			message: `ordinary RPM directory required: ${bad}`
		});
		assert.throws(() => publish({ ...w, nativeRoot: bad }), {
			message: `ordinary RPM directory required: ${bad}`
		});
	}
});

test('nested roots are refused in both directions, even a dotted name', (t) => {
	const w = world(t);
	const inside = path.join(w.nativeRoot, '..out');
	fs.mkdirSync(inside);
	const message = 'RPM output roots must be disjoint';
	assert.throws(() => publish({ ...w, publishedRoot: inside }), { message });
	assert.throws(() => publish({ ...w, publishedRoot: w.nativeRoot }), { message });
	assert.throws(() => publish({ ...w, publishedRoot: w.root }), { message });
});

test('a publication root with prior output is refused', (t) => {
	const w = world(t);
	fs.writeFileSync(path.join(w.publishedRoot, 'old'), '');
	assert.throws(() => publish(w), { message: 'RPM publication root contains prior output' });
});

test('a native node that is not a package or directory is refused', (t) => {
	const w = world(t, { [MAIN]: 'main', 'build.log': 'x' });
	assert.throws(() => publish(w), {
		message: `unexpected native RPM output node: ${path.join(w.nativeRoot, 'build.log')}`
	});
	const linked = world(t);
	const link = path.join(linked.nativeRoot, 'l.rpm');
	fs.symlinkSync(path.join(linked.nativeRoot, MAIN), link);
	assert.throws(() => publish(linked), { message: `unexpected native RPM output node: ${link}` });
	const fifoLike = world(t);
	fs.symlinkSync(fifoLike.root, path.join(fifoLike.nativeRoot, 'dirlink'));
	assert.throws(() => publish(fifoLike), /unexpected native RPM output node/);
});

test('the packages are read in name order', (t) => {
	const w = world(t, { 'b.rpm': 'debuginfo', 'a.rpm': 'main', 'c.rpm': 'debugsource' });
	const loaded = load('linux/publish-linux-rpm.cjs', {
		main: false,
		fakes: {
			'node:fs': {
				...fs,
				readdirSync: (...args) => fs.readdirSync(...args).reverse()
			}
		}
	});
	const read = [];
	loaded.exports.publishRpmPackage({
		nativeRoot: w.nativeRoot,
		publishedRoot: w.publishedRoot,
		expected: EXPECTED,
		readIdentity: (file) => (read.push(path.basename(file)), identify(file))
	});
	assert.deepEqual(read.slice(0, 3), ['a.rpm', 'b.rpm', 'c.rpm']);
});

test('a foreign identity is refused and nothing is published', (t) => {
	for (const [change, label] of [
		[{ version: '9' }, `${SLUG}/9/x86_64`],
		[{ arch: 'arm64' }, `${SLUG}/1.2.3/arm64`],
		[{ name: 'other' }, 'other/1.2.3/x86_64'],
		[{ name: `${SLUG}-devel` }, `${SLUG}-devel/1.2.3/x86_64`],
		[{ name: 'x-debuginfo' }, 'x-debuginfo/1.2.3/x86_64']
	]) {
		const w = world(t, { [MAIN]: 'main', 'x.rpm': JSON.stringify(change) });
		assert.throws(() => publish(w), { message: `foreign RPM identity: ${label}` });
		assert.deepEqual(fs.readdirSync(w.publishedRoot), []);
	}
});

test('a malformed native identity is refused', (t) => {
	const w = world(t);
	assert.throws(() => publish(w, { readIdentity: () => ({ ...EXPECTED, name: '' }) }), {
		message: 'RPM identity has an invalid name'
	});
});

test('zero or two main packages are refused', (t) => {
	assert.throws(() => publish(world(t, { 'a.rpm': 'debuginfo' })), {
		message: 'expected exactly one main RPM, found 0'
	});
	assert.throws(() => publish(world(t, { 'a.rpm': 'main', 'b.rpm': 'main' })), {
		message: 'expected exactly one main RPM, found 2'
	});
});

test('a copy that reads differently is refused and the staging removed', (t) => {
	for (const field of ['name', 'version', 'arch']) {
		const w = world(t);
		let count = 0;
		assert.throws(
			() =>
				publish(w, {
					readIdentity: () => (count++ ? { ...EXPECTED, [field]: 'other' } : EXPECTED)
				}),
			{ message: 'copied RPM identity does not match the admitted main package' }
		);
		assert.deepEqual(staging(w.root), []);
		assert.deepEqual(fs.readdirSync(w.publishedRoot), []);
	}
	const w = world(t);
	let count = 0;
	assert.throws(
		() => publish(w, { readIdentity: () => (count++ ? { ...EXPECTED, arch: '' } : EXPECTED) }),
		{ message: 'RPM identity has an invalid arch' }
	);
});

/**
 * Publishes with a fake filesystem whose link fails.
 * @param {object} w The world.
 * @param {(real: typeof fs, directory: string) => object} overrides Extra fakes.
 */
function failingLink(w, overrides = () => ({})) {
	const refusal = new Error('link refused');
	const directory = path.join(w.publishedRoot, 'x86_64');
	const copies = [];
	const loaded = load('linux/publish-linux-rpm.cjs', {
		main: false,
		fakes: {
			'node:fs': {
				...fs,
				copyFileSync: (...args) => (copies.push(args[2]), fs.copyFileSync(...args)),
				linkSync: () => {
					throw refusal;
				},
				...overrides(fs, directory)
			}
		}
	});
	let thrown;
	try {
		loaded.exports.publishRpmPackage({
			nativeRoot: w.nativeRoot,
			publishedRoot: w.publishedRoot,
			expected: EXPECTED,
			readIdentity: identify
		});
	} catch (error) {
		thrown = error;
	}
	return { thrown, refusal, directory, copies };
}

test('a refused link removes the created directory and keeps the cause', (t) => {
	const w = world(t);
	const got = failingLink(w);
	assert.equal(got.thrown, got.refusal);
	assert.equal(fs.existsSync(got.directory), false);
	assert.deepEqual(staging(w.root), []);
	assert.deepEqual(got.copies, [fs.constants.COPYFILE_EXCL]);
});

test('a directory that changed is kept and both failures are reported', (t) => {
	for (const changed of [{ isDirectory: () => false }, { dev: -1 }, { ino: -1 }]) {
		const w = world(t);
		let lstats = 0;
		const got = failingLink(w, (real, directory) => ({
			lstatSync: (file) => {
				const stat = real.lstatSync(file);
				if (file !== directory || lstats++ === 0) return stat;
				return { isDirectory: () => true, dev: stat.dev, ino: stat.ino, ...changed };
			}
		}));
		assert.equal(got.thrown.constructor.name, 'AggregateError');
		assert.equal(got.thrown.message, `RPM publication and cleanup failed: ${got.directory}`);
		assert.equal(got.thrown.errors[0], got.refusal);
		assert.equal(got.thrown.errors[1].message, 'publication directory was replaced');
		assert.ok(fs.existsSync(got.directory));
		assert.deepEqual(staging(w.root), []);
	}
});

test('a directory holding a foreign entry is not removed', (t) => {
	const w = world(t);
	const got = failingLink(w, (real, directory) => ({
		linkSync: () => {
			real.writeFileSync(path.join(directory, 'foreign'), '');
			throw new Error('link refused');
		}
	}));
	assert.equal(got.thrown.errors[1].code, 'ENOTEMPTY');
	assert.ok(fs.existsSync(path.join(got.directory, 'foreign')));
});

/** Loads the script with a fake rpm. */
function withRpm(query, options = {}) {
	const calls = [];
	const got = load('linux/publish-linux-rpm.cjs', {
		main: false,
		...options,
		fakes: {
			'node:child_process': {
				spawnSync: (...args) => (
					calls.push(args),
					typeof query === 'function' ? query(args[1].at(-1)) : query
				)
			}
		}
	});
	return { ...got, calls };
}

const answer = (stdout, stderr = '') => ({ status: 0, stdout, stderr });

test('the identity comes from a bounded native query', () => {
	const got = withRpm(answer('n\nv\na\n'));
	let warnings = 0;
	got.proc.stderr.write = () => warnings++;
	assert.deepEqual(got.exports.readRpmIdentity('/p.rpm'), { name: 'n', version: 'v', arch: 'a' });
	assert.equal(warnings, 0);
	assert.deepEqual(got.calls, [
		[
			'rpm',
			['-qp', '--queryformat', '%{NAME}\n%{VERSION}\n%{ARCH}\n', '/p.rpm'],
			{ encoding: 'utf8', timeout: 30000, maxBuffer: 65536 }
		]
	]);
});

test('diagnostics of a successful query are passed through', () => {
	const got = withRpm(answer('n\nv\na\n', 'warning: key\n'));
	got.exports.readRpmIdentity('/p.rpm');
	assert.equal(got.stderr(), 'warning: key\n');
});

test('a refused query carries the native reason', () => {
	for (const [query, reason] of [
		[{ error: new Error('timeout'), status: null }, 'timeout'],
		[{ error: new Error('cut'), status: 0, stdout: 'n\nv\na\n', stderr: '' }, 'cut'],
		[{ status: 1, stdout: 'n\nv\na\n', stderr: ' not a package \n' }, 'not a package']
	])
		assert.throws(() => withRpm(query).exports.readRpmIdentity('/p.rpm'), {
			message: `native RPM metadata refused /p.rpm: ${reason}`
		});
});

test('a misshapen answer is refused', () => {
	for (const stdout of ['n\nv\na', 'n\nv\na\nx', 'n\nv\n', 'n\nv\na\n\n'])
		assert.throws(() => withRpm(answer(stdout)).exports.readRpmIdentity('/p.rpm'), {
			message: 'native RPM metadata has an invalid shape for /p.rpm'
		});
	assert.throws(() => withRpm(answer('\nv\na\n')).exports.readRpmIdentity('/p.rpm'), {
		message: 'RPM identity has an invalid name'
	});
});

test('the command publishes and prints only the artifact on stdout', (t) => {
	const w = world(t, { [MAIN]: 'main', 'd.rpm': 'debuginfo' });
	const got = withRpm((file) => answer(`${Object.values(identify(file)).join('\n')}\n`), {
		main: true,
		argv: [w.nativeRoot, w.publishedRoot, SLUG, '1.2.3', 'x86_64']
	});
	assert.equal(got.stdout(), `${path.join(w.publishedRoot, 'x86_64', MAIN)}\n`);
	assert.deepEqual(got.err, [
		`[rpm-publish] Retained 2 native packages under ${w.nativeRoot}; published one ${SLUG}/1.2.3/x86_64 main package.`
	]);
	assert.equal(got.proc.exitCode, undefined);
});

test('the command refuses a wrong argument count and reports failures', () => {
	const usage =
		'[rpm-publish] ERROR: usage: publish-linux-rpm.cjs <native output> <published output> <name> <version> <arch>';
	for (const argv of [
		['a', 'b', 'c', 'd'],
		['a', 'b', 'c', 'd', 'e', 'f']
	]) {
		const got = load('linux/publish-linux-rpm.cjs', { argv });
		assert.deepEqual(got.err, [usage]);
		assert.equal(got.proc.exitCode, 1);
		assert.equal(got.stdout(), '');
	}
	const failed = load('linux/publish-linux-rpm.cjs', { argv: ['a', 'b', 'n', '', 'x'] });
	assert.deepEqual(failed.err, ['[rpm-publish] ERROR: RPM identity has an invalid version']);
	assert.equal(failed.proc.exitCode, 1);
});

test('requiring the module runs no command', () => {
	const got = load('linux/publish-linux-rpm.cjs', { main: false });
	assert.deepEqual(got.err, []);
	assert.equal(got.proc.exitCode, undefined);
});
