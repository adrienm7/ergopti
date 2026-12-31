// tools/test/mutation/tools/build/macos-bundle-manifest.test.js

/**
 * ==============================================================================
 * MODULE: macOS Bundle Manifest Mutation Suite
 * DESCRIPTION:
 * Pins every manifest refusal and the pure resolution of
 * macos-bundle-payload.cjs.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import { put, refuses, require, source, temporary } from './lib/macos-release.js';

const repoPaths = require('#paths');
const payload = require(source('macos/macos-bundle-payload.cjs'));

const manifest = () => ({
	description: 'd',
	trees: [{ source: 'in/a', target: 'one', reason: 'r' }],
	external: [{ target: 'built/x', owner: 'o', reason: 'r' }],
	exclude: [{ group: 'docs', reason: 'r', patterns: ['**/*.md'] }]
});
const parse = (value) => payload.parseManifest(JSON.stringify(value));
/** Parses a manifest after `change` edited it. */
const edited = (change) => () => {
	const value = manifest();
	change(value);
	parse(value);
};

test('a complete manifest parses, with its optional keys', () => {
	const value = manifest();
	value.trees.push({ source: 'in/b', target: 'two', reason: 'r', only: ['f', 'g/h'] });
	value.external.push({ target: 'y', owner: 'o', reason: 'r', condition: 'c', root: 'resources' });
	const parsed = parse(value);
	assert.deepEqual(parsed.trees, value.trees);
	assert.deepEqual(parsed.external, value.external);
	assert.equal(parsed.exclude[0].matchers[0].pattern, '**/*.md');
});

test('the manifest location and glob helper are exported', () => {
	assert.equal(
		payload.MANIFEST_REL,
		repoPaths.rel('tools.build', 'macos/macos-bundle-manifest.json')
	);
	assert.equal(payload.globToRegExp('a/*').test('a/b'), true);
});

test('each level must be an object with known keys only', () => {
	for (const text of ['null', '4', '[]', '"x"'])
		refuses(() => payload.parseManifest(text), 'manifest must be an object');
	refuses(
		edited((m) => (m.extra = 1)),
		'manifest has an unknown key: extra'
	);
	refuses(
		edited((m) => (m.trees[0] = null)),
		'manifest.trees[0] must be an object'
	);
	refuses(
		edited((m) => (m.trees[0].x = 1)),
		'manifest.trees[0] has an unknown key: x'
	);
	refuses(
		edited((m) => (m.external[0] = [])),
		'manifest.external[0] must be an object'
	);
	refuses(
		edited((m) => (m.external[0].x = 1)),
		'manifest.external[0] has an unknown key: x'
	);
});

test('the three sections are non-empty arrays', () => {
	for (const key of ['trees', 'external', 'exclude'])
		for (const value of [undefined, {}, []])
			refuses(
				edited((m) => (m[key] = value)),
				`manifest.${key} must be a non-empty array`
			);
});

test('every path must be a clean relative path', () => {
	const bad = [4, '', 'a\\b', '/a', 'a/', 'a//b', './a', 'a/.', '../a', 'a/../b'];
	for (const value of bad) {
		const tail = ` is not a clean relative path: ${JSON.stringify(value)}`;
		refuses(
			edited((m) => (m.trees[0].source = value)),
			`manifest.trees[0].source${tail}`
		);
		refuses(
			edited((m) => (m.trees[0].target = value)),
			`manifest.trees[0].target${tail}`
		);
		refuses(
			edited((m) => (m.external[0].target = value)),
			`manifest.external[0].target${tail}`
		);
		refuses(
			edited((m) => (m.trees[0].only = ['ok', value])),
			`manifest.trees[0].only[1]${tail}`
		);
	}
	edited((m) => (m.trees[0].source = 'a/.hidden/..b'))();
});

test('a tree states why, and its target overlaps no other', () => {
	for (const value of [undefined, '', 4])
		refuses(
			edited((m) => (m.trees[0].reason = value)),
			'manifest.trees[0].reason must explain what the runtime reads there'
		);
	for (const [first, second] of [
		['a', 'a'],
		['a', 'a/b'],
		['a/b', 'a']
	])
		refuses(
			edited((m) => {
				m.trees[0].target = first;
				m.trees.push({ source: 's', target: second, reason: 'r' });
			}),
			`manifest.trees[1].target overlaps another tree: ${second}`
		);
	edited((m) => m.trees.push({ source: 's', target: 'one-more', reason: 'r' }))();
	edited((m) => {
		m.trees[0].target = 'one-more';
		m.trees.push({ source: 's', target: 'one', reason: 'r' });
	})();
});

test('an "only" list is a non-empty array without repeats', () => {
	for (const value of [{}, [], 'a', null])
		refuses(
			edited((m) => (m.trees[0].only = value)),
			'manifest.trees[0].only must be a non-empty array when present'
		);
	refuses(
		edited((m) => (m.trees[0].only = ['a', 'a'])),
		'manifest.trees[0].only lists a file twice'
	);
});

test('an external output names its owner, reason, condition and root', () => {
	for (const key of ['owner', 'reason'])
		for (const value of [undefined, '', 4])
			refuses(
				edited((m) => (m.external[0][key] = value)),
				`manifest.external[0].${key} must be a non-empty string`
			);
	for (const value of ['', 4, null])
		refuses(
			edited((m) => (m.external[0].condition = value)),
			'manifest.external[0].condition must say when the owner leaves the file out'
		);
	for (const value of ['', 'static', null])
		refuses(
			edited((m) => (m.external[0].root = value)),
			'manifest.external[0].root must be "resources" when given'
		);
});

test('the repository manifest loads from its declared place', (t) => {
	const root = temporary(t);
	put(path.join(root, payload.MANIFEST_REL), JSON.stringify(manifest()));
	assert.equal(payload.loadManifest(root).trees[0].source, 'in/a');
});

// ===== Resolution =====

const resolve = (value, tracked) => payload.resolvePayload(parse(value), tracked);

test('tracked files map to their targets, sorted, without the excluded ones', () => {
	const value = manifest();
	value.trees.push({ source: 'in/b', target: 'aaa', reason: 'r' });
	const { files, unfiltered } = resolve(value, [
		'in/a/z',
		'in/a/B',
		'in/a/m.md',
		'in/ab/no',
		'in/a',
		'in/b/k'
	]);
	assert.deepEqual(files, [
		{ source: 'in/b/k', target: 'aaa/k' },
		{ source: 'in/a/B', target: 'one/B' },
		{ source: 'in/a/z', target: 'one/z' }
	]);
	assert.deepEqual([...unfiltered].sort(), ['aaa/k', 'one/B', 'one/m.md', 'one/z']);
});

test('the order does not depend on the input order', () => {
	const value = manifest();
	const names = ['c', 'a', 'd', 'b'];
	const { files } = resolve(value, [...names.map((n) => `in/a/${n}`), 'in/a/x.md']);
	assert.deepEqual(
		files.map((file) => file.target),
		['one/a', 'one/b', 'one/c', 'one/d']
	);
});

test('an "only" list keeps exactly its files', () => {
	const value = manifest();
	value.trees[0].only = ['keep'];
	value.trees.push({ source: 'in/b', target: 'two', reason: 'r' });
	const { files, unfiltered } = resolve(value, ['in/a/keep', 'in/a/other', 'in/b/f', 'in/b/g.md']);
	assert.deepEqual(
		files.map((file) => file.target),
		['one/keep', 'two/f']
	);
	assert.equal(unfiltered.has('one/other'), true);
});

test('a stale "only", an excluded "only" file or an empty tree is refused', () => {
	const only = (list, tracked) => () => {
		const value = manifest();
		value.trees[0].only = list;
		resolve(value, tracked);
	};
	refuses(only(['a', 'gone'], ['in/a/a']), 'in/a: "only" file is not tracked: gone');
	refuses(only(['n.md'], ['in/a/n.md']), 'in/a: "only" file n.md is excluded by docs');
	refuses(() => resolve(manifest(), ['in/a/n.md']), 'in/a: the tree stages no file');
});

test('a rule that no longer matches anything is refused', () => {
	refuses(
		() => resolve(manifest(), ['in/a/a']),
		'exclusion docs: pattern **/*.md matches no tracked file'
	);
	const value = manifest();
	value.exclude[0].except = ['one/LICENSE.md'];
	refuses(
		() => resolve(value, ['in/a/a', 'in/a/n.md']),
		'exclusion docs: exception one/LICENSE.md keeps no staged file'
	);
	assert.equal(resolve(value, ['in/a/LICENSE.md', 'in/a/n.md']).files.length, 1);
});

test('the exclusion of one target is reported with its group and pattern', () => {
	const parsed = parse(manifest());
	assert.deepEqual(payload.exclusionFor(parsed, 'a/b.md'), {
		group: 'docs',
		pattern: '**/*.md'
	});
	assert.equal(payload.exclusionFor(parsed, 'a/b.lua'), null);
});

test('external paths are below the static root or its parent', () => {
	assert.equal(payload.externalPath({ target: 'a/b' }), 'a/b');
	assert.equal(payload.externalPath({ target: 'a/b', root: 'resources' }), '../a/b');
});
