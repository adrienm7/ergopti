// tools/test/mutation/tools/build/build-sbom.test.js

/**
 * ==============================================================================
 * MODULE: Release SBOM Builder Unit Tests
 * DESCRIPTION:
 * build-sbom.cjs on planted sources: the lock readers, the whole document with
 * its derived serial number, every refusal and the command line.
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
const { BUILD, ROOT, load, tmp } = harness;
const sbom = require(path.join(BUILD, 'build-sbom.cjs'));
const repoPaths = require(path.join(ROOT, 'tools/lib/repo-paths.cjs'));
const products = require(path.join(ROOT, 'tools/lib/products.cjs'));

const HASH = 'f'.repeat(64);
const pkg = (name, version, source = 'source = { registry = "https://pypi.org" }') =>
	`[[package]]\nname = "${name}"\nversion = "${version}"\n${source}\n`;

test('the sources are the committed manifests and locks', () => {
	assert.deepEqual(sbom.SOURCES, {
		vendor: repoPaths.rel('lab.ui', 'vendor', 'vendor-manifest.json'),
		npm: 'package-lock.json',
		python: [
			{ rel: repoPaths.rel('ergoptia.macos', 'uv.lock'), scope: 'required' },
			{
				rel: repoPaths.rel(
					'ai.package',
					'src',
					'macos',
					'engine',
					'runtimes',
					'mtplx_python',
					'uv.lock'
				),
				scope: 'required'
			},
			{ rel: 'uv.lock', scope: 'excluded' }
		]
	});
	assert.ok(Object.isFrozen(sbom.SOURCES));
	assert.ok(Object.isFrozen(sbom.SOURCES.python));
	assert.ok(sbom.SOURCES.python.every(Object.isFrozen));
});

test('a uv lock yields each package table and its registry flag', () => {
	const text = [
		'version = 1',
		'name = "top"',
		'[[package]]',
		'name = "a"',
		'  name = "indented"',
		'version = "1"',
		'version = "2" # trailing',
		'source = { registry = "r" }',
		'[package.metadata]',
		'name = "not-a"',
		'[[package]]',
		'name = "b"',
		'version = "3"',
		'source = { virtual = "." }',
		'x source = { registry = "r" }',
		'[[package]]',
		'name = "c"',
		'version = "4"'
	].join('\n');
	assert.deepEqual(sbom.parseUvLock(text, 'l'), [
		{ name: 'a', version: '1', registry: true },
		{ name: 'b', version: '3', registry: false },
		{ name: 'c', version: '4' }
	]);
});

test('a package without a name or version stops the build', () => {
	for (const text of ['[[package]]\nname = "a"', '[[package]]\nversion = "1"'])
		assert.throws(() => sbom.parseUvLock(text, 'some/uv.lock'), {
			message: 'some/uv.lock: a package has no name or version'
		});
});

test('npm packages are the run-time ones, once each, sorted', () => {
	const lock = {
		lockfileVersion: 3,
		packages: {
			'': { version: '0' },
			'packages/w': { version: '0' },
			'node_modules/b': { version: '2.0.0' },
			'node_modules/a': { version: '2.0.0' },
			'node_modules/z/node_modules/a': { version: '1.0.0' },
			'node_modules/y/node_modules/b': { version: '2.0.0' },
			'node_modules/@s/n': { version: '1' },
			'node_modules/alias': { name: 'real', version: '1' },
			'node_modules/dev': { version: '1', dev: true },
			'node_modules/link': { version: '1', link: true }
		}
	};
	const expected = [
		{ name: '@s/n', version: '1' },
		{ name: 'a', version: '1.0.0' },
		{ name: 'a', version: '2.0.0' },
		{ name: 'b', version: '2.0.0' },
		{ name: 'real', version: '1' }
	];
	assert.deepEqual(sbom.npmPackages(lock), expected);
	assert.deepEqual(sbom.npmPackages({ ...lock, lockfileVersion: 2 }), expected);
});

test('an unknown lock version or a missing package version is refused', () => {
	for (const lockfileVersion of [1, 4, undefined])
		assert.throws(() => sbom.npmPackages({ lockfileVersion, packages: {} }), {
			message: `package-lock.json: lockfileVersion ${lockfileVersion} is not 2 or 3`
		});
	assert.throws(
		() => sbom.npmPackages({ lockfileVersion: 3, packages: { 'node_modules/a': {} } }),
		{ message: 'package-lock.json: node_modules/a has no version' }
	);
});

const asset = (extra = {}) => ({
	file: 'v.js',
	package: '@s/Lib',
	version: '1.0',
	sha256: HASH,
	source: 'https://s',
	...extra
});

/** Planted sources. */
const input = (extra = {}) => ({
	version: '1.2.3',
	vendor: { schema_version: 1, assets: [asset()] },
	lock: { lockfileVersion: 3, packages: { 'node_modules/Up': { version: '1' } } },
	uvLocks: [],
	...extra
});

test('the document lists every component with a serial from its content', () => {
	const uvLocks = [
		{
			rel: 'run',
			scope: 'required',
			text: pkg('Zed', '1') + pkg('both', '1') + pkg('local', '1', 'source = { virtual = "." }')
		},
		{ rel: 'tools', scope: 'excluded', text: pkg('both', '1') + pkg('abc', '2') }
	];
	const got = sbom.buildSbom(input({ uvLocks }));
	const python = (name, version, scope) => ({
		type: 'library',
		'bom-ref': `pkg:pypi/${name.toLowerCase()}@${version}`,
		name,
		version,
		scope,
		purl: `pkg:pypi/${name.toLowerCase()}@${version}`
	});
	const slug = products.name('app', 'slug');
	const body = {
		bomFormat: 'CycloneDX',
		specVersion: '1.5',
		version: 1,
		metadata: {
			component: {
				type: 'application',
				'bom-ref': `${slug}@1.2.3`,
				name: slug,
				version: '1.2.3'
			}
		},
		components: [
			{
				type: 'library',
				'bom-ref': 'vendor:v.js',
				name: '@s/Lib',
				version: '1.0',
				scope: 'required',
				purl: 'pkg:npm/%40s/Lib@1.0',
				hashes: [{ alg: 'SHA-256', content: HASH }],
				externalReferences: [{ type: 'distribution', url: 'https://s' }]
			},
			{
				type: 'library',
				'bom-ref': 'pkg:npm/Up@1',
				name: 'Up',
				version: '1',
				scope: 'required',
				purl: 'pkg:npm/Up@1'
			},
			python('abc', '2', 'excluded'),
			python('both', '1', 'required'),
			python('Zed', '1', 'required')
		]
	};
	const d = createHash('sha256').update(JSON.stringify(body)).digest('hex');
	assert.deepEqual(got, {
		$schema: 'http://cyclonedx.org/schema/bom-1.5.schema.json',
		...body,
		serialNumber: `urn:uuid:${d.slice(0, 8)}-${d.slice(8, 12)}-5${d.slice(13, 16)}-a${d.slice(17, 20)}-${d.slice(20, 32)}`
	});
});

test('a run-time lock outranks a tools lock in either order', () => {
	const lock = (scope, name = 'p') => ({ rel: scope, scope, text: pkg(name, '1') });
	const scopes = (uvLocks) =>
		sbom
			.buildSbom(input({ vendor: { schema_version: 1, assets: [] }, uvLocks }))
			.components.filter((c) => c.name === 'p')
			.map((c) => c.scope);
	assert.deepEqual(scopes([lock('excluded'), lock('required')]), ['required']);
	assert.deepEqual(scopes([lock('required'), lock('excluded')]), ['required']);
	assert.deepEqual(scopes([lock('excluded'), lock('excluded')]), ['excluded']);
});

test('the first of two equal locks is kept', () => {
	const uvLocks = [
		{ rel: 'a', scope: 'required', text: pkg('Same', '1') },
		{ rel: 'b', scope: 'required', text: pkg('same', '1') },
		{ rel: 'c', scope: 'excluded', text: pkg('X', '1') },
		{ rel: 'd', scope: 'excluded', text: pkg('x', '1') }
	];
	const names = sbom.buildSbom(input({ uvLocks })).components.map((c) => c.name);
	assert.deepEqual(names.slice(2), ['Same', 'X']);
});

test('the release version must be MAJOR.MINOR.PATCH', () => {
	for (const version of ['1.2.3', '10.20.30-dev.1-a'])
		assert.equal(sbom.buildSbom(input({ version })).metadata.component.version, version);
	for (const version of ['1.2', 'v1.2.3', '1.2.3+x', '1.2.3-', '1.2.3 ', undefined])
		assert.throws(() => sbom.buildSbom(input({ version })), {
			message: `release version « ${version} » is not MAJOR.MINOR.PATCH`
		});
});

test('the vendor manifest is schema 1 with hashed assets', () => {
	for (const vendor of [
		{ schema_version: 2, assets: [] },
		{ schema_version: 1, assets: {} }
	])
		assert.throws(() => sbom.buildSbom(input({ vendor })), {
			message: `${sbom.SOURCES.vendor}: schema_version 1 with an assets list expected`
		});
	for (const sha256 of [undefined, HASH.slice(1), `${HASH}0`, `0${HASH}`, 'F'.repeat(64)])
		assert.throws(
			() => sbom.buildSbom(input({ vendor: { schema_version: 1, assets: [asset({ sha256 })] } })),
			{ message: `${sbom.SOURCES.vendor}: v.js has no SHA-256` }
		);
});

test('two components with one reference are refused', () => {
	const vendor = { schema_version: 1, assets: [asset(), asset()] };
	assert.throws(() => sbom.buildSbom(input({ vendor })), {
		message: 'two SBOM components share one bom-ref'
	});
});

test('the sources are read below the given root', (t) => {
	const files = {
		[sbom.SOURCES.vendor]: '{"v":1}',
		'package-lock.json': '{"l":1}'
	};
	for (const { rel } of sbom.SOURCES.python) files[rel] = `lock ${rel}`;
	assert.deepEqual(sbom.readSources(tmp(t, files)), {
		vendor: { v: 1 },
		lock: { l: 1 },
		uvLocks: sbom.SOURCES.python.map(({ rel, scope }) => ({ rel, scope, text: `lock ${rel}` }))
	});
});

/** Runs the command line over planted sources. */
function cli(argv, main = true) {
	const writes = [];
	const read = [];
	const got = load('build-sbom.cjs', {
		argv,
		main,
		fakes: {
			'node:fs': {
				readFileSync: (file, encoding) => {
					read.push([file, encoding]);
					if (file.endsWith('package-lock.json')) return JSON.stringify(input().lock);
					if (file.endsWith('.json')) return JSON.stringify(input().vendor);
					return '';
				},
				writeFileSync: (...args) => writes.push(args)
			}
		}
	});
	return { ...got, writes, read };
}

test('--check builds from the repository and writes nothing', () => {
	const got = cli(['--check']);
	assert.deepEqual(got.log, ['sbom: ok (2 components)']);
	assert.deepEqual(got.writes, []);
	assert.deepEqual(got.exits, []);
	assert.deepEqual(got.read[0], [path.join(ROOT, sbom.SOURCES.vendor), 'utf8']);
});

test('--version and --out write the document as tabbed JSON', () => {
	const got = cli(['--version', '1.2.3', '--out', '/o.json']);
	const document = sbom.buildSbom(input({ uvLocks: [] }));
	assert.deepEqual(got.writes, [['/o.json', `${JSON.stringify(document, null, '\t')}\n`, 'utf8']]);
	assert.deepEqual(got.log, ['sbom: wrote /o.json (2 components)']);
	assert.deepEqual([got.err, got.exits], [[], []]);
});

test('missing options are refused with exit 1', () => {
	const usage = 'build-sbom: usage: build-sbom.cjs --version <x.y.z> --out <file>';
	for (const [argv, message] of [
		[[], usage],
		[['--version', '1.2.3'], usage],
		[['--out', 'f'], usage],
		[['x', '1.2.3', '--out', 'f'], usage],
		[['--version'], 'build-sbom: --version needs a value'],
		[['--version', '1.2.3', '--out'], 'build-sbom: --out needs a value'],
		[['--version', '1.2.3', '--out', ''], 'build-sbom: --out needs a value']
	]) {
		const got = cli(argv);
		assert.deepEqual(got.err, [message], JSON.stringify(argv));
		assert.deepEqual(got.exits, [1]);
		assert.deepEqual(got.writes, []);
	}
});

test('requiring the module runs no command', () => {
	const got = cli(['--check'], false);
	assert.deepEqual([got.log, got.exits], [[], []]);
});

test('the committed sources build a complete document', () => {
	const document = sbom.buildSbom({ version: '1.0.0', ...sbom.readSources(ROOT) });
	assert.ok(document.components.length > 10);
});
