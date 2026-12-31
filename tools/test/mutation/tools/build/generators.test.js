// tools/test/mutation/tools/build/generators.test.js

/**
 * ==============================================================================
 * MODULE: Generator Registry Mutation Suite
 * DESCRIPTION:
 * Pins what every entry of the registry (generators.cjs and the
 * lists it splices) must state, whichever generators are listed: a runnable
 * script, named outputs, expanded paths. The parts computed from other modules
 * are pinned exactly over fakes, so no Git and no file is read.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { loadScript } from './lib/load-script.js';

const LISTS = {
	'./web-generators.cjs': ['web-generators.cjs', 'WEB_GENERATORS'],
	'./hotstring-generators.cjs': ['hotstring-generators.cjs', 'HOTSTRING_GENERATORS'],
	'./shortcut-generators.cjs': ['shortcut-generators.cjs', 'SHORTCUT_GENERATORS'],
	'./metrics-generators.cjs': ['metrics-generators.cjs', 'METRICS_GENERATORS'],
	'./feature-generators.cjs': ['feature-generators.cjs', 'FEATURE_GENERATORS']
};
const SCRIPT = /^(?:build|codegen)(?:\/[a-z0-9-]+)+\.(?:cjs|js)$/;
// A repository path, a folder id in braces allowed first; an output names a file.
const SEGMENT = String.raw`[\w.][\w. -]*`;
const PATH = new RegExp(
	String.raw`^(?:\{[a-z0-9_.]+\}|[a-z0-9_.]+@|${SEGMENT})(?:/${SEGMENT})*/?$`
);
const FILE = /(?:^|\/)(?:[^/]+\.\w+|[A-Z]+)$/;

/** One spliced list as its own file exports it. */
function list(specifier) {
	const [file, name] = LISTS[specifier];
	const modules = {
		'../../lib/features/user-feature-outputs.cjs': { outputPaths: () => ['features/written.json'] }
	};
	return loadScript(`generators/${file}`, { modules }).module.exports[name];
}

/**
 * Loads the registry over fakes of the modules it computes entries from.
 * @param {object} [options]
 * @param {string[]} [options.mirrors] Outputs of the remote mirrors.
 * @param {object} [options.scopes] The commit scope source.
 * @returns {{GENERATORS: object[], allOutputs: () => string[]}}
 */
function registry({ mirrors = [], scopes = {} } = {}) {
	const modules = {
		// The marked id stands for its path: an unexpanded brace stays visible.
		'../../lib/repo-paths.cjs': { expand: (text) => text.replace(/\{([\w.]+)\}/g, '$1@') },
		'../../codegen/repository/codegen-workflow-path-filters.cjs': {
			outputs: () => ['workflows/ci.yml']
		},
		'../../codegen/repository/codegen-embedded-paths.cjs': { outputs: () => ['app/Paths.swift'] },
		'../mounts/build-remote-mirrors.cjs': { mirrorOutputs: () => mirrors },
		'../mounts/build-module-mounts.cjs': {
			mountList: () => 'the mounts',
			passMounts: (mounts, pass) => {
				assert.equal(mounts, 'the mounts');
				return [
					{ from: [`${pass}/a`, `${pass}/b`], to: `${pass}/mount` },
					{ from: [`${pass}/c`], to: `${pass}/other` }
				];
			},
			mountOutputs: (pass) => [`mounted/${pass}.txt`],
			ROOTS_OUTPUT: 'mounted/roots.lua'
		},
		'../../lib/modules/commit-scopes.cjs': { readSource: () => scopes },
		'../../lib/product/products.cjs': { name: (product, form) => `${product}-${form}` }
	};
	for (const specifier of Object.keys(LISTS))
		modules[specifier] = { [LISTS[specifier][1]]: list(specifier) };
	return loadScript('generators/generators.cjs', { modules }).module.exports;
}

/** The entries of one script. */
function entriesOf(generators, script) {
	return generators.filter((entry) => entry.script === script);
}

/** Checks what every entry of a list must state. */
function assertEntries(entries, { expanded }) {
	assert.ok(entries.length > 0);
	for (const entry of entries) {
		assert.match(entry.script, SCRIPT);
		assert.ok(entry.outputs.length > 0, `${entry.script} declares no output`);
		for (const output of entry.outputs) {
			assert.match(output, PATH, entry.script);
			assert.match(output, FILE, entry.script);
			if (expanded) assert.doesNotMatch(output, /[{}]/);
		}
		if (Object.hasOwn(entry, 'precommitInputs')) {
			assert.ok(entry.precommitInputs.length > 0, `${entry.script} has no input`);
			for (const input of entry.precommitInputs) {
				assert.match(input, PATH, entry.script);
				if (expanded) assert.doesNotMatch(input, /[{}]/);
			}
		}
		for (const field of ['note', 'precommitSkip'])
			if (Object.hasOwn(entry, field)) assert.match(entry[field], /\w+ \w+ \w+/);
	}
	assert.equal(new Set(entries.map((entry) => entry.script)).size, entries.length);
}

for (const specifier of Object.keys(LISTS)) {
	test(`${LISTS[specifier][0]}: every entry names a script and its files`, () => {
		assertEntries(list(specifier), { expanded: false });
	});
}

test('every registered entry names a script and expanded paths', () => {
	assertEntries(registry().GENERATORS, { expanded: true });
});

test('the spliced lists run in their own order, inside the registry', () => {
	const scripts = registry().GENERATORS.map((entry) => entry.script);
	for (const specifier of Object.keys(LISTS)) {
		const own = list(specifier).map((entry) => entry.script);
		const start = scripts.indexOf(own[0]);
		assert.ok(start > 0);
		assert.deepEqual(scripts.slice(start, start + own.length), own);
	}
});

test('the two mount passes run around the others, each on its own folders', () => {
	const { GENERATORS } = registry();
	const inputs = (pass) => [
		'manifest/paths.json',
		'tools@/build/mounts/build-module-mounts.cjs',
		'tools@/build/mounts/build-generated-mounts.cjs',
		`${pass}/a/`,
		`${pass}/b/`,
		`${pass}/mount/`,
		`${pass}/c/`,
		`${pass}/other/`
	];
	assert.deepEqual(GENERATORS[0], {
		script: 'build/mounts/build-module-mounts.cjs',
		precommitInputs: inputs('sources'),
		outputs: ['mounted/sources.txt', 'mounted/roots.lua']
	});
	assert.deepEqual(entriesOf(GENERATORS, 'build/mounts/build-generated-mounts.cjs'), [
		{
			script: 'build/mounts/build-generated-mounts.cjs',
			precommitInputs: inputs('generated'),
			outputs: ['mounted/generated.txt']
		}
	]);
});

test('the remote mirrors are registered once they write something', () => {
	const script = 'build/mounts/build-remote-mirrors.cjs';
	assert.deepEqual(entriesOf(registry().GENERATORS, script), []);
	const { GENERATORS } = registry({ mirrors: ['old/contract.json'] });
	assert.deepEqual(entriesOf(GENERATORS, script), [{ script, outputs: ['old/contract.json'] }]);
	assert.equal(GENERATORS.length, registry().GENERATORS.length + 1);
});

test('the computed outputs come from their owners', () => {
	const { GENERATORS } = registry();
	const outputs = (script) => entriesOf(GENERATORS, script).flatMap((entry) => entry.outputs);
	assert.deepEqual(outputs('codegen/repository/codegen-embedded-paths.cjs'), ['app/Paths.swift']);
	assert.deepEqual(outputs('codegen/repository/codegen-workflow-path-filters.cjs'), [
		'workflows/ci.yml'
	]);
	assert.ok(
		outputs('codegen/site/codegen-video-captions.cjs').includes(
			'site@/content/data/_generated/film-captions.json'
		)
	);
	assert.deepEqual(
		outputs('codegen/layouts/codegen-keyviz-bundle.cjs').map((output) => output.split('/').at(-1)),
		['keyviz_bundle.js', 'keyviz_drawing.js', 'keyviz_drawing.css']
	);
});

test('the Linux menu has a flag for each locale the shell messages cover', () => {
	const { allOutputs } = registry();
	const codes = (pattern) => allOutputs().flatMap((output) => pattern.exec(output)?.slice(1) ?? []);
	const locales = codes(/\/shell_messages\/(\w+)\.msg$/);
	assert.ok(locales.length > 1);
	assert.deepEqual(codes(/\/flags\/(\w*)\.png$/), locales);
});

test('the commit scopes follow the transition areas when there are some', () => {
	const inputs = (scopes) =>
		entriesOf(registry({ scopes }).GENERATORS, 'codegen/repository/codegen-commit-scopes.cjs')[0]
			.precommitInputs;
	const fixed = ['manifest/', 'apps/', 'packages@/'];
	assert.deepEqual(inputs({}), fixed);
	assert.deepEqual(inputs({ transition: {} }), fixed);
	assert.deepEqual(inputs({ transition: { areas: ['x/y', 'z'] } }), [...fixed, 'x/y/', 'z/']);
});

test('allOutputs sorts every declared output and lists a shared one once', () => {
	const { GENERATORS, allOutputs } = registry({ mirrors: ['zz/last.json', 'workflows/ci.yml'] });
	const declared = GENERATORS.flatMap((entry) => entry.outputs);
	const outputs = allOutputs();
	assert.deepEqual(outputs, [...new Set(declared)].sort());
	assert.equal(outputs.filter((output) => output === 'workflows/ci.yml').length, 1);
	assert.notDeepEqual(declared, [...declared].sort(), 'the registry order is not the sorted one');
	assert.equal(outputs.at(-1), 'zz/last.json');
});
