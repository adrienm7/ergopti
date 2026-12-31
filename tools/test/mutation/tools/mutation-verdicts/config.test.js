// tools/test/mutation/tools/mutation-verdicts/config.test.js

/**
 * ==============================================================================
 * MODULE: Mutation Configurations Read and Refused
 * DESCRIPTION:
 * What a module's configuration selects, and every mistake it is refused for,
 * each on both sides of its limit.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import configModule from '../../../../mutation/config.cjs';
import products from '../../../../lib/product/products.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const { CONFIG_SUFFIX, readConfig } = configModule;
const { expand, REPO_ROOT } = repoPaths;

const REASON = 'Twenty characters!!!';
const target = (more = {}) => ({ lane: 'node', mutate: ['a/*.cjs'], ...more });
const equivalent = (more = {}) => ({
	file: 'a/b.cjs',
	source: 's',
	original: 'o',
	replacement: 'r',
	reason: REASON,
	...more
});

/** Writes a configuration outside the checkout and reads it. */
function read(value) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-config-test-'));
	const file = path.join(folder, `shop${CONFIG_SUFFIX}`);
	try {
		fs.writeFileSync(file, JSON.stringify(value));
		return readConfig(file);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}
const config = (more = {}) => ({ schema: 1, targets: [target()], ...more });

test('a configuration is named by its path from the repository', () => {
	const file = expand('{tools}/mutation/modules/tools-maintainer-mutation.mutation.json');
	assert.equal(CONFIG_SUFFIX, '.mutation.json');
	assert.equal(readConfig(path.join(REPO_ROOT, file)).file, path.normalize(file));
});

test('the lists a configuration may hold are optional only for equivalents', () => {
	const parsed = read(config());
	assert.deepEqual(parsed.equivalents, []);
	assert.equal(parsed.targets.length, 1);
	assert.equal(parsed.targets[0].lane, 'node');
});

test('globs include, then `!` excludes, and placeholders are expanded', () => {
	const [{ mutate, tests }] = read(
		config({ targets: [target({ mutate: ['{tools}/*.cjs', '!{tools}/skip.cjs'] })] })
	).targets;
	const tools = expand('{tools}');
	assert.equal(mutate(`${tools}/kept.cjs`), true);
	assert.equal(mutate(`${tools}/skip.cjs`), false);
	assert.equal(mutate(`${tools}/deeper/kept.cjs`), false);
	assert.equal(mutate('elsewhere.cjs'), false);
	assert.equal(tests('anything'), true, 'a target without tests lets its lane own them all');
});

test('a file named after a product is written with the name its manifest gives', () => {
	const entry = `${expand('{tools}')}/${products.name('app', 'file_stem')}.ahk`;
	const { targets, equivalents } = read(
		config({
			targets: [target({ mutate: ['{tools}/{app.file_stem}.ahk'] })],
			equivalents: [equivalent({ file: '{tools}/{app.file_stem}.ahk' })]
		})
	);
	assert.equal(targets[0].mutate(entry), true);
	assert.equal(equivalents[0].file, entry);
	assert.throws(
		() => read(config({ equivalents: [equivalent({ file: '{app.no_such_name}.ahk' })] })),
		/products\.app has no "no_such_name"/
	);
	assert.throws(
		() => read(config({ equivalents: [equivalent({ file: '{no.such.place}/a.ahk' })] })),
		/unknown path id "no\.such\.place"/
	);
});

test('a plain path is one file, not a nested repository git lists with a slash', () => {
	const [{ mutate }] = read(config({ targets: [target({ mutate: ['a/b'] })] })).targets;
	assert.equal(mutate('a/b'), true);
	assert.equal(mutate('a/b/'), false);
});

test('a path spelled with an empty or a dot segment still selects its file', () => {
	const [{ mutate }] = read(
		config({ targets: [target({ mutate: ['a//b.cjs', 'a/./c.cjs', 'a/d.cjs'] })] })
	).targets;
	for (const file of ['a/b.cjs', 'a/c.cjs', 'a/d.cjs']) assert.equal(mutate(file), true, file);
	assert.equal(mutate('a/e.cjs'), false);
});

test('a pattern that leaves the folder it opens with still selects its file', () => {
	for (const [glob, file] of [
		['a/{..,b}/c.cjs', 'c.cjs'],
		['a/b{/..,}/c.cjs', 'a/c.cjs'],
		['a/{b,..}/c.cjs', 'c.cjs'],
		['a/{.,b}{.,c}/d.cjs', 'd.cjs'],
		['a/b{/.,}./c.cjs', 'a/c.cjs'],
		['a/{b,c}/..', 'a'],
		['a\\..\\*.cjs', 'b.cjs'],
		['a//*.cjs', 'a/b.cjs']
	]) {
		const [{ mutate }] = read(config({ targets: [target({ mutate: [glob] })] })).targets;
		assert.equal(mutate(file), true, glob);
	}
});

test('a `!` inside a glob is not an exclusion', () => {
	const [{ mutate }] = read(config({ targets: [target({ mutate: ['a!.cjs'] })] })).targets;
	assert.equal(mutate('a!.cjs'), true);
});

test('the tests named select test files and nothing else', () => {
	const [{ tests }] = read(config({ targets: [target({ tests: ['t/test_*.py'] })] })).targets;
	assert.equal(tests('t/test_a.py'), true);
	assert.equal(tests('t/other.py'), false);
});

test('every lane is accepted, and those of the scripts must name their tests', () => {
	for (const lane of ['linux', 'macos', 'windows', 'node', 'go'])
		assert.equal(read(config({ targets: [target({ lane })] })).targets[0].lane, lane);
	for (const lane of ['python', 'shell', 'powershell']) {
		const named = read(config({ targets: [target({ lane, tests: ['t'] })] }));
		assert.equal(named.targets[0].lane, lane);
		assert.throws(() => read(config({ targets: [target({ lane })] })), /"tests" is required/);
	}
});

test('an unknown lane, key or schema is refused and says where', () => {
	assert.throws(
		() => read(config({ targets: [target(), target({ lane: 'web' })] })),
		/shop\.mutation\.json target 2: unknown lane "web"/
	);
	assert.throws(
		() => read(config({ threshold: 90 })),
		/shop\.mutation\.json: unknown key "threshold"/
	);
	assert.throws(
		() => read(config({ targets: [target({ score: 90 })] })),
		/target 1: unknown key "score"/
	);
	assert.throws(() => read(config({ schema: 2 })), /unsupported schema 2/);
});

test('a list of globs that is missing, empty or no list is refused', () => {
	for (const mutate of [undefined, [], 'a.cjs'])
		assert.throws(
			() => read(config({ targets: [target({ mutate })] })),
			/target 1 mutate: a list is required/,
			String(mutate)
		);
	assert.throws(
		() => read(config({ targets: [target({ tests: [] })] })),
		/target 1 tests: a list is required/
	);
});

test('an equivalent keeps its fields, its place, and its expanded file', () => {
	const [plain] = read(
		config({ equivalents: [equivalent({ file: '{tools}/a.cjs' })] })
	).equivalents;
	assert.equal(plain.file, expand('{tools}/a.cjs'));
	assert.equal(plain.reason, REASON);
	assert.equal('occurrence' in plain, false);
	const [second] = read(config({ equivalents: [equivalent({ occurrence: 2 })] })).equivalents;
	assert.equal(second.occurrence, 2);
});

test('each field of an equivalent must be a text, and no other is known', () => {
	for (const key of ['file', 'source', 'original', 'replacement', 'reason']) {
		const missing = equivalent();
		delete missing[key];
		assert.throws(
			() => read(config({ equivalents: [equivalent(), missing] })),
			new RegExp(`equivalent 2: "${key}" is required`)
		);
		assert.throws(() => read(config({ equivalents: [equivalent({ [key]: 1 })] })), /is required/);
	}
	assert.throws(
		() => read(config({ equivalents: [equivalent({ line: 3 })] })),
		/equivalent 1: unknown key "line"/
	);
});

test('an empty original or replacement is a text', () => {
	const [kept] = read(config({ equivalents: [equivalent({ replacement: '' })] })).equivalents;
	assert.equal(kept.replacement, '');
});

test('the place counts from 1 and is a whole number', () => {
	assert.equal(
		read(config({ equivalents: [equivalent({ occurrence: 1 })] })).equivalents.length,
		1
	);
	for (const occurrence of [0, -1, 1.5, '2'])
		assert.throws(
			() => read(config({ equivalents: [equivalent({ occurrence })] })),
			/"occurrence" counts from 1/,
			String(occurrence)
		);
});

test('a reason shorter than twenty characters explains nothing', () => {
	assert.equal(REASON.length, 20);
	assert.throws(
		() => read(config({ equivalents: [equivalent({ reason: REASON.slice(1) })] })),
		/the reason explains nothing/
	);
});

test('a file that is no JSON is refused', () => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-config-test-'));
	try {
		const file = path.join(folder, `bad${CONFIG_SUFFIX}`);
		fs.writeFileSync(file, '{');
		assert.throws(() => readConfig(file), SyntaxError);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});

test('an exclusion is no pattern to include', () => {
	const [{ mutate }] = read(config({ targets: [target({ mutate: ['a.cjs', '!b.cjs'] })] })).targets;
	assert.equal(mutate('!b.cjs'), false);
});
