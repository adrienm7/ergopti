// tools/test/test-native-missing-acl-is-empty.cjs

/**
 * ==============================================================================
 * MODULE: Native Missing ACL Is Empty
 * DESCRIPTION:
 * Apple's Libc answers NULL with ENOENT from acl_get_fd_np for a node that
 * has no extended ACL. Every native custody check of the owned runtime read
 * that NULL as a refusal, so the capture's `runtime` proof refused every
 * freshly published runtime (field report 2026-12-20) while the Swift install,
 * fixed earlier for the same answer, accepted it.
 *
 * FEATURES & RATIONALE:
 * 1. Every native source: each .hpp, .h, .mm, .cpp and .c under the build tools folder
 *    that calls acl_get_fd_np is read; none may be left out.
 * 2. One rule: the NULL answer must read errno == ENOENT as the empty ACL, set
 *    errno to 0 before the call, and never return a bare refusal.
 * 3. One copy: the SDK copies of the shared headers stay byte-identical to the
 *    headers the app module compiles.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '../..');
// The native sources live beside this test's own tools folder.
const BUILD = path.join(path.dirname(__dirname), 'build');
const SOURCE = /\.(hpp|h|mm|cpp|c)$/;

/**
 * Lists every native source file under a folder.
 * @param {string} folder Absolute folder.
 * @returns {string[]} Absolute file paths.
 */
function nativeSources(folder) {
	const found = [];
	for (const entry of fs.readdirSync(folder, { withFileTypes: true })) {
		const full = path.join(folder, entry.name);
		if (entry.isDirectory()) found.push(...nativeSources(full));
		else if (SOURCE.test(entry.name)) found.push(full);
	}
	return found;
}

const callers = nativeSources(BUILD).filter((file) =>
	fs.readFileSync(file, 'utf8').includes('acl_get_fd_np(')
);
assert.ok(callers.length >= 7, `expected the native ACL checks, found ${callers.length}`);

const problems = [];
for (const file of callers) {
	const lines = fs.readFileSync(file, 'utf8').split('\n');
	lines.forEach((line, index) => {
		if (!line.includes('acl_get_fd_np(')) return;
		const relative = path.relative(ROOT, file);
		if (!/^\s*errno = 0;\s*$/.test(lines[index - 1] || ''))
			problems.push(`${relative}:${index + 1}: errno is not cleared before the call`);
		const guard = lines.slice(index + 1, index + 5).find((next) => /if \(!acl\)/.test(next));
		if (!guard) problems.push(`${relative}:${index + 1}: no NULL answer guard follows the call`);
		else if (!/if \(!acl\) return errno == ENOENT;/.test(guard)) {
			problems.push(
				`${relative}:${index + 1}: the NULL answer is not read as the empty ACL: ${guard.trim()}`
			);
		}
	});
}
assert.deepEqual(problems, [], problems.join('\n'));

for (const name of ['InstalledRuntimePublisher.hpp', 'InstalledUserConfiguration.hpp']) {
	assert.equal(
		fs.readFileSync(path.join(BUILD, 'remap-runtime', 'publisher', name), 'utf8'),
		fs.readFileSync(path.join(BUILD, 'core_sdk', 'source', 'src', 'share', name), 'utf8'),
		`${name} copies differ`
	);
}

console.log(`OK: ${callers.length} native ACL checks read a missing ACL as the empty ACL.`);
