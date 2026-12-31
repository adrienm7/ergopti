// tools/test/mutation/tools/build/render-arch-pkgbuild.test.js

/**
 * ==============================================================================
 * MODULE: Arch Recipe Renderer Unit Tests
 * DESCRIPTION:
 * The placeholder filling on short templates with fake application metadata,
 * the version projection, and the command line with a fake tar and filesystem.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import harness from './lib/linux-release-harness.cjs';
import products from '../../../../lib/product/products.cjs';
import { createRequire } from 'node:module';

const { BUILD, ROOT, load } = harness;
const require = createRequire(import.meta.url);

const SLUG = products.name('app', 'slug');
const SHA = 'a'.repeat(64);
const PRE = '__MAINTAINER__|__PKGDESC__|__URL__|__DESKTOP_ENTRY__';
const FULL = `${PRE}|__PKGVER__|__TAG__|__SHA256__`;
const META = { maintainer: 'M $& <m@x>', summary: 'Sum', homepage: 'https://h' };
const USAGE = 'usage: render-arch-pkgbuild.cjs <release tarball> <output directory>';

/** The renderer with fake metadata, and the desktop entry calls it made. */
function renderer(meta = META, extra = {}) {
	const entries = [];
	const got = load('linux/render-arch-pkgbuild.cjs', {
		main: false,
		...extra,
		fakes: {
			'../../lib/product/app-metadata.cjs': {
				readMetadata: () => meta,
				desktopEntry: (...args) => (entries.push(args), '[Desktop Entry]\nX=1\n\n')
			},
			...extra.fakes
		}
	});
	return { ...got.exports, got, entries };
}

test('the placeholder lists are the template contract', () => {
	const api = renderer();
	assert.deepEqual(api.PLACEHOLDERS, ['__PKGVER__', '__TAG__', '__SHA256__']);
	assert.deepEqual(api.METADATA_PLACEHOLDERS, [
		'__MAINTAINER__',
		'__PKGDESC__',
		'__URL__',
		'__DESKTOP_ENTRY__'
	]);
});

test('metadata fills its four placeholders literally with the autostart entry', () => {
	const api = renderer();
	assert.equal(
		api.renderMetadata(FULL),
		'M $& <m@x>|Sum|https://h|[Desktop Entry]\nX=1|__PKGVER__|__TAG__|__SHA256__'
	);
	assert.deepEqual(api.entries, [[{ exec: `${SLUG} --tray`, icon: SLUG, autostart: true }, META]]);
});

test('a placeholder that is absent or repeated is refused', () => {
	const api = renderer();
	for (const template of [PRE.replace('__URL__', ''), `${PRE}__URL__`])
		assert.throws(() => api.renderMetadata(template), {
			message: 'the template must hold __URL__ exactly once'
		});
});

test('a summary or homepage that would close the quotes is refused', () => {
	for (const bad of ['a"b', 'a$b', 'a`b', 'a\\b']) {
		for (const field of ['summary', 'homepage'])
			assert.throws(() => renderer({ ...META, [field]: bad }).renderMetadata(PRE), {
				message: `not a double-quotable value: ${bad}`
			});
		assert.ok(renderer({ ...META, maintainer: bad }).renderMetadata(PRE));
	}
});

test('pacman versions glue the prerelease to the core', () => {
	const api = renderer();
	assert.equal(api.pacmanVersion('1.2.3-dev.4'), '1.2.3dev.4');
	assert.equal(api.pacmanVersion('1.2.3'), '1.2.3');
});

test('render fills the release identity after the metadata', () => {
	const api = renderer();
	assert.equal(
		api.render(FULL, { version: '1.2.3-dev.4', sha256: SHA }),
		`M $& <m@x>|Sum|https://h|[Desktop Entry]\nX=1|1.2.3dev.4|v1.2.3-dev.4|${SHA}`
	);
});

test('render refuses a foreign version, a malformed digest or a leftover', () => {
	const api = renderer();
	assert.throws(() => api.render(FULL, { version: 'abc', sha256: SHA }), {
		message: 'not an admitted release version: "abc"'
	});
	for (const sha256 of ['a'.repeat(63), 'a'.repeat(65), `x${SHA}`, `${SHA}x`, 'A'.repeat(64)])
		assert.throws(() => api.render(FULL, { version: '1.2.3', sha256 }), {
			message: 'the tarball SHA-256 is malformed'
		});
	for (const leftover of ['__A__', '__OTHER9__'])
		assert.throws(() => api.render(`${FULL}${leftover}`, { version: '1.2.3', sha256: SHA }), {
			message: 'the rendered recipe kept a placeholder'
		});
});

/**
 * Runs the command line with a fake tar, filesystem and metadata.
 * @param {string[]} argv
 * @param {object} [stamp] The tar result.
 */
function cli(argv, stamp = { status: 0, stdout: 'commit=1\nversion=1.2.3-dev.4\n', stderr: '' }) {
	const calls = [];
	const template = path.join(BUILD, 'linux/PKGBUILD');
	const api = renderer(META, {
		main: true,
		argv,
		fakes: {
			'node:child_process': {
				spawnSync: (...args) => (calls.push(['spawn', ...args]), stamp)
			},
			'node:fs': {
				readFileSync: (file, encoding) => {
					calls.push(['read', file, encoding]);
					if (file === template) return FULL;
					if (file === path.join(ROOT, 'package.json')) return '{"version":"9.9.9"}';
					return Buffer.from('tarball');
				},
				mkdirSync: (...args) => calls.push(['mkdir', ...args]),
				writeFileSync: (...args) => calls.push(['write', ...args]),
				copyFileSync: (...args) => calls.push(['copy', ...args])
			}
		}
	});
	return { ...api.got, calls };
}

const DIGEST = crypto.createHash('sha256').update('tarball').digest('hex');

test('the command writes the recipe and the hook beside each other', () => {
	const got = cli(['/in/x.tar.gz', '/out']);
	const recipe = `M $& <m@x>|Sum|https://h|[Desktop Entry]\nX=1|1.2.3dev.4|v1.2.3-dev.4|${DIGEST}`;
	assert.deepEqual(got.calls, [
		['read', '/in/x.tar.gz', undefined],
		['spawn', 'tar', ['-xzOf', '/in/x.tar.gz', '_shared/build_stamp.txt'], { encoding: 'utf8' }],
		['read', path.join(BUILD, 'linux/PKGBUILD'), 'utf8'],
		['mkdir', '/out', { recursive: true }],
		['write', path.join('/out', 'PKGBUILD'), recipe],
		['copy', path.join(BUILD, `linux/${SLUG}.install`), path.join('/out', `${SLUG}.install`)]
	]);
	assert.deepEqual(got.log, [
		`[arch-pkgbuild] 1.2.3-dev.4 (${DIGEST.slice(0, 12)}…) -> /out/PKGBUILD`
	]);
	assert.equal(got.proc.exitCode, undefined);
});

test('a stamp without a version line takes the source package version', () => {
	const got = cli(['x', '/out'], { status: 0, stdout: 'xversion=1.0.0\nversions\n', stderr: '' });
	assert.deepEqual(got.calls[2], ['read', path.join(ROOT, 'package.json'), 'utf8']);
	assert.ok(got.log[0].startsWith('[arch-pkgbuild] 9.9.9 ('));
});

test('a tarball without a stamp is refused and nothing is written', () => {
	for (const [stamp, reason] of [
		[{ error: new Error('no tar'), status: null }, 'no tar'],
		[{ error: new Error('cut'), status: 0, stdout: '', stderr: '' }, 'cut'],
		[{ status: 2, stdout: 'version=1.2.3', stderr: ' Not found \n' }, 'Not found']
	]) {
		const got = cli(['x', '/out'], stamp);
		assert.deepEqual(got.err, [
			`[arch-pkgbuild] ERROR: the tarball carries no _shared/build_stamp.txt: ${reason}`
		]);
		assert.equal(got.proc.exitCode, 1);
		assert.equal(got.calls.filter(([kind]) => kind === 'write').length, 0);
	}
});

test('a wrong argument count prints the usage before any read', () => {
	for (const argv of [[], ['a'], ['a', 'b', 'c']]) {
		const got = cli(argv);
		assert.deepEqual(got.err, [`[arch-pkgbuild] ERROR: ${USAGE}`]);
		assert.equal(got.proc.exitCode, 1);
		assert.deepEqual(got.calls, []);
	}
});

test('requiring the module runs no command', () => {
	const got = load('linux/render-arch-pkgbuild.cjs', { argv: [], main: false });
	assert.deepEqual(got.err, []);
	assert.equal(got.proc.exitCode, undefined);
});

test('the committed template renders for a release', () => {
	const api = require(path.join(BUILD, 'linux/render-arch-pkgbuild.cjs'));
	const text = api.render(fs.readFileSync(path.join(BUILD, 'linux/PKGBUILD'), 'utf8'), {
		version: '1.2.3',
		sha256: SHA
	});
	assert.ok(text.includes('pkgver=1.2.3\n'));
	assert.ok(text.includes(`Exec=${SLUG} --tray\n`));
	assert.ok(text.includes('X-GNOME-Autostart-enabled=true\nDESKTOP\n'));
});
