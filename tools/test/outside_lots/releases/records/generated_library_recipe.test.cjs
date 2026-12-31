// tools/test/outside_lots/releases/records/generated_library_recipe.test.cjs

/**
 * ==============================================================================
 * MODULE: Generated Library Recipe Test
 * DESCRIPTION:
 * The Linux package holds two programs that no source file is: they are admitted
 * only while the scripts that build them say, line by line, that they are built,
 * from what, and that the package is refused without them. This takes each of
 * these lines out of the real recipe, one at a time.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { ROOT, linked } = require('../../support/native_run_world.cjs');
const { isolatedGitEnv } = require('../../../lib/isolated-git-env.cjs');
const { PACKAGE_TREES } = require('../../../../lib/paths.cjs');
const {
	BUILDER,
	DEFAULT_OUTPUT,
	DRIVER,
	OUTPUT,
	RELAY_BUILDER,
	RELAY_GENERATE,
	RELAY_OUTPUT,
	classifyGeneratedNativeArtifacts,
	generatedNativeRecipe,
	isGeneratedLinuxAsset
} = require('../../../generated-linux-native-artifacts.cjs');

const { sources, artifacts } = generatedNativeRecipe(ROOT);
const [, , SOURCE, HEADER, , MODULE, MAIN] = Object.keys(sources);
const REFUSED = { message: 'Generated native artifact source recipe refused.' };
/** The recipe with a piece of one of its files replaced. */
const changed = (file, from, to = '') => {
	assert.ok(sources[file].includes(from), `${file} holds ${from}`);
	return { ...sources, [file]: sources[file].replaceAll(from, to) };
};
const refuses = (recipe, why) =>
	assert.throws(() => classifyGeneratedNativeArtifacts(recipe), REFUSED, why);

test('the recipe of this commit builds both programs', () => {
	assert.deepEqual([...artifacts], [OUTPUT, RELAY_OUTPUT]);
	assert.deepEqual([...classifyGeneratedNativeArtifacts(sources)], [OUTPUT, RELAY_OUTPUT]);
});

test('each line of the build is needed for the library to be admitted', () => {
	const lines = {
		[DRIVER]: [
			'set -euo pipefail',
			'BUILD_DIR="${ERGOPTI_LINUX_BUILD_DIR:-${REPO_ROOT}/build/linux}"',
			'copy_tree "${LINUX_SRC}/" "${BUILD_DIR}/linux/" --exclude-groups "${BUNDLE_MANIFEST}" --target linux',
			'bash "${SCRIPT_DIR}/build-linux-native-output.sh" --output-directory "${BUILD_DIR}/linux/bin"',
			`"${OUTPUT}"`,
			`"${RELAY_OUTPUT}"`,
			'REQUIRED_FILES=(',
			'for f in "${REQUIRED_FILES[@]}"; do',
			'if [ ! -f "${BUILD_DIR}/${f}" ]; then',
			'MISSING=$((MISSING + 1))',
			'if [ $MISSING -gt 0 ]; then',
			'exit 1',
			RELAY_GENERATE
		],
		[BUILDER]: [
			'set -euo pipefail',
			'SOURCE_DIR="${REPO_ROOT}/',
			DEFAULT_OUTPUT,
			'for source_name in archive_publication.c archive_publication.h; do',
			'[[ -f "${SOURCE_DIR}/${source_name}" && ! -L "${SOURCE_DIR}/${source_name}" ]]',
			'DESTINATION="${OUTPUT_DIR}/libergopti_archive_publication.so"',
			'-Wl,-soname,libergopti_archive_publication.so',
			'-I "$SOURCE_DIR" "$SOURCE_DIR/archive_publication.c"',
			'-o "${STAGE_DIR}/libergopti_archive_publication.so"',
			'ln -T -- "${STAGE_DIR}/libergopti_archive_publication.so" "$DESTINATION"'
		],
		[SOURCE]: ['#include "archive_publication.h"'],
		[HEADER]: ['ergopti_archive_publication_abi_version'],
		[RELAY_BUILDER]: [
			'set -euo pipefail',
			'SOURCE_DIR="${REPO_ROOT}/',
			'[[ ! -e "$OUTPUT" && ! -L "$OUTPUT" ]]',
			'export GOTOOLCHAIN=local GOPROXY=off GOFLAGS=-mod=readonly GOWORK=off CGO_ENABLED=1',
			'go build -trimpath -buildvcs=false -ldflags=\'-s -w\' -o "$STAGE" ./cmd/',
			'mv -- "$STAGE" "$OUTPUT"'
		],
		[MODULE]: ['module github.com/'],
		[MAIN]: ['package main']
	};
	for (const [file, texts] of Object.entries(lines))
		for (const text of texts) {
			refuses(changed(file, text, 'nothing'), `${file}: ${text}`);
			// The same line in a comment builds nothing.
			if (/\.sh$/.test(file)) refuses(changed(file, text, `\n  # ${text}\n`), `# ${text}`);
		}
});

test('the library is built where the packages take it from', () => {
	// Written out: the name the recipe exports would agree with itself whatever it says.
	const [ours, other] = ['linux/linux', 'linux'].map(
		(folder) => `OUTPUT_DIR="\${REPO_ROOT}/build/${folder}/bin"`
	);
	refuses(changed(BUILDER, ours, other), other);
});

test('a required file is one whole word of the list', () => {
	for (const output of [OUTPUT, RELAY_OUTPUT]) {
		refuses(changed(DRIVER, `"${output}"`, `"${output}`), output);
		refuses(changed(DRIVER, `"${output}"`, `${output}"`), output);
	}
});

test('the library is copied, built and checked in that order', () => {
	const driver = sources[DRIVER];
	const line = (text) => driver.split('\n').find((one) => one.includes(text));
	const copy = line('copy_tree "${LINUX_SRC}/" "${BUILD_DIR}/linux/" --exclude-groups');
	const generate = line('build-linux-native-output.sh" --output-directory');
	const relay = line(RELAY_GENERATE);
	const check = 'for f in "${REQUIRED_FILES[@]}"; do';
	const moved = (text, before) => {
		const rest = driver.replace(`${text}\n`, '');
		assert.notEqual(rest, driver, text);
		return { ...sources, [DRIVER]: rest.replace(before, `${text}\n${before}`) };
	};
	refuses(moved(generate, copy), 'the library before the copy');
	refuses(moved(relay, copy), 'the relay before the copy');
	const last = (text) => ({
		...sources,
		[DRIVER]: `${driver.replace(`${text}\n`, '')}\n${text}\n`
	});
	refuses(last(generate), 'the library after the check');
	refuses(last(relay), 'the relay after the check');
	refuses(last(copy), 'the copy after the library');
	// The copy may be the very first line that is no comment.
	const first = `${copy}\n${driver.replace(`${copy}\n`, '')}`;
	assert.deepEqual(
		[...classifyGeneratedNativeArtifacts({ ...sources, [DRIVER]: first })],
		[OUTPUT, RELAY_OUTPUT]
	);
	assert.ok(driver.includes(check));
});

test('a file of the recipe that is missing refuses it, once one of them is there', () => {
	const none = Object.fromEntries(Object.keys(sources).map((name) => [name, null]));
	assert.deepEqual([...classifyGeneratedNativeArtifacts(none)], []);
	assert.deepEqual([...classifyGeneratedNativeArtifacts({ ...none, [DRIVER]: 'x' })], []);
	for (const name of Object.keys(sources))
		for (const value of [null, '', 7]) refuses({ ...sources, [name]: value }, `${name} ${value}`);
	for (const name of [BUILDER, SOURCE, HEADER]) refuses({ ...none, [name]: sources[name] }, name);
	// Before the relay, neither its files nor its line were there.
	const relay = { [RELAY_BUILDER]: null, [MODULE]: null, [MAIN]: null };
	const before = { ...sources, ...relay };
	refuses(before, 'the driver builds a relay without a source');
	const driver = sources[DRIVER].replace(RELAY_GENERATE, 'true');
	assert.deepEqual(
		[...classifyGeneratedNativeArtifacts({ ...before, [DRIVER]: driver })],
		[OUTPUT]
	);
	for (const name of Object.keys(relay))
		refuses({ ...before, [DRIVER]: driver, [name]: sources[name] }, name);
});

test('the recipe is read from the followed files, or from a commit', () => {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-recipe-'));
	const git = (...words) => {
		const env = {
			...isolatedGitEnv(),
			GIT_CONFIG_GLOBAL: '/dev/null',
			GIT_CONFIG_NOSYSTEM: '1'
		};
		const who = ['-c', 'user.name=Test', '-c', 'user.email=test@example.invalid'];
		return execFileSync('git', [...who, ...words], { cwd: root, env, encoding: 'utf8' });
	};
	const at = (name) => path.join(root, name);
	try {
		git('init', '-q');
		assert.deepEqual([...generatedNativeRecipe(root).artifacts], []);
		for (const [name, text] of Object.entries(sources)) {
			fs.mkdirSync(path.dirname(at(name)), { recursive: true });
			fs.writeFileSync(at(name), text);
		}
		assert.equal(generatedNativeRecipe(root).sources[DRIVER], null, 'not followed yet');
		git('add', '.');
		git('commit', '-qm', 'one');
		fs.appendFileSync(at(DRIVER), '# é\n');
		const now = generatedNativeRecipe(root);
		assert.equal(now.sources[DRIVER], `${sources[DRIVER]}# é\n`);
		assert.deepEqual([...now.artifacts], [OUTPUT, RELAY_OUTPUT]);
		assert.deepEqual(generatedNativeRecipe(root, 'HEAD').sources, sources);
		git('rm', '-q', '--cached', MAIN);
		git('commit', '-qm', 'two');
		assert.equal(generatedNativeRecipe(root, 'HEAD~1').sources[MAIN], sources[MAIN]);
		assert.throws(() => generatedNativeRecipe(root, 'HEAD'), REFUSED);
		git('add', '.');
		linked(at(HEADER));
		const odd = { message: 'Literal generated artifact source required.' };
		assert.throws(() => generatedNativeRecipe(root), odd);
		fs.rmSync(at(HEADER));
		fs.mkdirSync(at(HEADER));
		assert.throws(() => generatedNativeRecipe(root), odd);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
});

test('only a file of the package of Linux may be one of them', () => {
	assert.equal(isGeneratedLinuxAsset(`${PACKAGE_TREES}/${OUTPUT}`, artifacts), true);
	for (const target of [
		OUTPUT,
		`${PACKAGE_TREES}/other/${OUTPUT}`,
		`${PACKAGE_TREES}/linux/other.so`,
		`x${PACKAGE_TREES}/${OUTPUT}`,
		undefined
	])
		assert.equal(isGeneratedLinuxAsset(target, artifacts), false, String(target));
	const elsewhere = new Set(['macos/bin/x']);
	assert.equal(isGeneratedLinuxAsset(`${PACKAGE_TREES}/macos/bin/x`, elsewhere), false);
});
