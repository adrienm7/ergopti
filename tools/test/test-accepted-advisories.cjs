// tools/test/test-accepted-advisories.cjs

/**
 * ==============================================================================
 * MODULE: Accepted Advisories Stay Out Of Reach
 * DESCRIPTION:
 * A dependency whose flaw no release fixes yet is accepted only because our code
 * never reaches it (accepted-advisories.json). This gate fails when
 * product code starts to hold the forbidden call, and it holds the judgement of
 * the daily check (check-advisories.cjs) on records written here, since
 * no CI lane asks the network.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const {
	REGISTER,
	actionable,
	judge,
	pinnedDependencies
} = require('../ci/security/check-advisories.cjs');

const ROOT = repoPaths.REPO_ROOT;
const CODE = /\.(?:py|lua|ahk|cjs|mjs|js|ts|sh|ps1|go|swift)$/;
const { advisories } = JSON.parse(fs.readFileSync(REGISTER, 'utf8'));

// 1/ Each entry says why, and names what would make it wrong.
for (const { id, why, forbidden } of advisories) {
	assert.ok(why.length > 80, `${id}: says why our code cannot reach it`);
	assert.ok(forbidden.length > 4, `${id}: names the call that would reach it`);
}

// 2/ No product file makes a forbidden call.
const files = execFileSync('git', ['ls-files', '-z', 'apps', 'packages'], {
	cwd: ROOT,
	encoding: 'utf8',
	maxBuffer: 1 << 26
})
	.split('\0')
	.filter((file) => CODE.test(file));
assert.ok(files.length > 3000, `${files.length} product files read`);
/** The product files that hold a text. */
const holding = (needle) =>
	files.filter((file) => fs.readFileSync(path.join(ROOT, file)).includes(needle));
for (const { id, forbidden } of advisories)
	assert.deepEqual(holding(forbidden), [], `${id}: ${forbidden} is reached`);
assert.ok(holding('snapshot_download').length > 0, 'the search finds a call that is there');

// 3/ The daily check reads every kind of pin.
const pins = pinnedDependencies();
for (const ecosystem of ['npm', 'PyPI', 'SwiftURL', 'Go'])
	assert.ok(
		pins.some((pin) => pin.ecosystem === ecosystem),
		`${ecosystem} pins are read`
	);
for (const name of ['uv', 'python', 'sqlite', 'Microsoft.Web.WebView2', 'github.com/ollama/ollama'])
	assert.ok(
		pins.some((pin) => pin.name === name),
		`the ${name} we ship is read`
	);
/** The versions pinned by a file, by name. */
const pinnedBy = (file) =>
	Object.fromEntries(
		pins.filter((pin) => pin.files.includes(file)).map((pin) => [pin.name, pin.version])
	);
// The browser libraries we ship as files are in no lock file: js-yaml and fflate kept
// their known flaws there for months while every lock file was clean.
const vendored = repoPaths.rel('lab.ui', 'vendor', 'vendor-manifest.json');
assert.deepEqual(
	pinnedBy(vendored),
	Object.fromEntries(
		JSON.parse(fs.readFileSync(path.join(ROOT, vendored), 'utf8')).assets.map((asset) => [
			asset.package,
			asset.version
		])
	),
	'every vendored browser library is read'
);
// So are the Python packages a workflow installs by name.
assert.ok(
	pinnedBy(repoPaths.rel('github', 'workflows', 'ci-macos.yml')).pillow,
	'the Pillow of the CI is read'
);

// 4/ Python counts once its own branch has the fix; everything else always does.
const python = { ecosystem: 'Bitnami', name: 'python', version: '3.11.16' };
assert.equal(actionable({ ...python, fixed: ['3.11.18', '3.12.16'] }), true);
assert.equal(actionable({ ...python, fixed: ['3.16.0'] }), false);
assert.equal(actionable({ ecosystem: 'PyPI', name: 'uv', version: '0.12.21', fixed: [] }), true);

const sqlite = { ecosystem: 'Bitnami', name: 'sqlite', version: '3.50.4' };
assert.equal(actionable({ ...sqlite, fixed: ['3.54.0'] }), true);
assert.equal(actionable({ ...sqlite, fixed: [] }), false);
const ollama = { ecosystem: 'Go', name: 'ollama', version: '0.40.6', fixed: [] };
assert.equal(actionable({ ...ollama, lastAffected: ['0.9.6'] }), false);
assert.equal(actionable({ ...ollama, lastAffected: ['0.40.6'] }), true);
assert.equal(actionable(ollama), true, 'an open range counts');

// 5/ It asks for a hand on a new flaw, a fixed one and a stale entry, and only then.
const pin = { ecosystem: 'PyPI', name: 'pillow', version: '13.0.0', files: ['uv.lock'] };
const entry = { id: 'GHSA-a', ecosystem: 'PyPI', package: 'pillow' };
assert.deepEqual(judge([{ ...pin, id: 'GHSA-a', fixed: [] }], [entry]), []);
assert.match(judge([{ ...pin, id: 'GHSA-b', fixed: [] }], [])[0], /GHSA-b: pillow .*no fixed/);
assert.match(judge([{ ...pin, id: 'GHSA-b', fixed: ['14.0'] }], [])[0], /fixed in 14\.0/);
assert.match(judge([{ ...pin, id: 'GHSA-a', fixed: ['14.0'] }], [entry])[0], /14\.0 fixes it/);
assert.match(judge([], [entry])[0], /drop its entry/);

console.log(`[OK] ${advisories.length} accepted advisory out of reach of ${files.length} files.`);
