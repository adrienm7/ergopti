// tools/test/test-package-size-budgets.cjs

/**
 * ==============================================================================
 * MODULE: Package Size Budget Guard
 * DESCRIPTION:
 * Runs check-package-sizes.cjs on real files, and proves that each package the
 * site offers is weighed by the job that builds it, after its last change.
 *
 * ROOT CAUSE ENCODED:
 * Every Linux package shipped the test suites for weeks: no job read a size. A
 * budget only one format has, or a check that runs before the package is final,
 * would leave the same hole.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { REPO_ROOT } = require('../lib/paths.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');
const {
	BUDGETS_PATH,
	platformPackages,
	judge,
	table
} = require('../ci/publishing/check-package-sizes.cjs');

const budgets = JSON.parse(fs.readFileSync(BUDGETS_PATH, 'utf8'));

// ======================================
// ======= 1/ The verdict ===============
// ======================================

assert.deepEqual(judge(10, [{ name: 'a.zip', recorded: 1000, bytes: 1100 }]).errors, []);
assert.match(
	judge(10, [{ name: 'a.zip', recorded: 1000, bytes: 1101 }]).errors[0],
	/^a\.zip is 1101 bytes, 1 over its budget of 1100:/
);
assert.throws(() => judge(undefined, []), /margin_percent/);
assert.throws(() => judge(-1, []), /margin_percent is not a percentage: -1/);
assert.deepEqual(judge(0, [{ name: 'a.zip', recorded: 1, bytes: 1 }]).errors, []);
const planted = (size) => ({ platforms: { x: { folder: 'x', packages: { a: size } } } });
assert.equal(platformPackages(planted(1), 'x')[0].recorded, 1);
for (const size of [0, -1, 1.5])
	assert.throws(() => platformPackages(planted(size), 'x'), /^Error: a: \S+ is no recorded size$/);
for (const platform of ['beos', 'toString'])
	assert.throws(() => platformPackages(budgets, platform), /no packages are declared/);
// Megabytes are decimal: on ten billion bytes another divisor would show.
assert.match(
	table([{ name: 'a', bytes: 1e10, recorded: 1e10, budget: 1e10 }]),
	/\| a \| 10000000000 \| 10000\.00 MB \| 0\.0 % \| 10000\.00 MB \|$/
);
assert.throws(
	() => platformPackages({ platforms: { x: { folder: 'x', packages: { a: null } } } }, 'x'),
	/is no recorded size/
);

// The command line, over a copy of its folder whose packages the test writes.
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-sizes-'));
try {
	const copy = (...segments) => {
		const to = path.join(scratch, path.relative(REPO_ROOT, path.join(...segments)));
		fs.mkdirSync(path.dirname(to), { recursive: true });
		fs.cpSync(path.join(...segments), to, { recursive: true });
		return to;
	};
	const tool = copy(repoPaths.abs('tools.ci', 'publishing/check-package-sizes.cjs'));
	copy(BUDGETS_PATH);
	copy(repoPaths.abs('tools.lib'));
	copy(REPO_ROOT, 'manifest');
	const summary = path.join(scratch, 'summary.md');
	const environment = { ...process.env, GITHUB_STEP_SUMMARY: summary };
	const run = (...args) =>
		spawnSync(process.execPath, [tool, ...args], { encoding: 'utf8', env: environment });
	const packages = platformPackages(budgets, 'macos').map((one) => ({
		...one,
		file: path.join(scratch, path.relative(REPO_ROOT, one.file))
	}));
	const write = ({ file }, bytes) => {
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, '');
		fs.truncateSync(file, bytes);
	};
	assert.notEqual(run('macos').status, 0, 'a package the job did not build is no pass');
	for (const one of packages) write(one, one.recorded);
	const within = run('macos');
	assert.equal(within.status, 0, within.stdout + within.stderr);
	// Every row is printed before the verdict.
	write(packages[0], packages[0].recorded * 2);
	const over = run('macos');
	assert.equal(over.status, 1);
	assert.equal(over.stdout.match(/^::error /gm).length, 1, over.stdout);
	for (const { name } of packages) {
		assert.ok(over.stdout.includes(`| ${name} |`), over.stdout);
		assert.ok(fs.readFileSync(summary, 'utf8').includes(`| ${name} |`));
	}
	// The table a developer reads: megabytes of a million bytes, the change in percent.
	const { recorded } = packages[0];
	const budget = Math.floor(recorded * (1 + budgets.margin_percent / 100));
	const megabytes = (bytes) => `${(bytes / 1000000).toFixed(2)} MB`;
	const [header, rule, first] = over.stdout.split('\n');
	assert.equal(header, '| Package | Bytes | Size | Against the recorded size | Budget |');
	assert.equal(rule, '| --- | ---: | ---: | ---: | ---: |');
	assert.equal(
		first,
		`| ${packages[0].name} | ${recorded * 2} | ${megabytes(recorded * 2)} | 100.0 % | ${megabytes(budget)} |`
	);
	assert.ok(fs.readFileSync(summary, 'utf8').includes(`### Package sizes\n\n${header}\n`));
	delete environment.GITHUB_STEP_SUMMARY;
	write(packages[0], recorded);
	const unsummarised = run('macos');
	assert.equal(unsummarised.status, 0, unsummarised.stderr);
	for (const args of [[], ['macos', 'linux']]) {
		const usage = run(...args);
		assert.equal(usage.status, 2);
		assert.equal(usage.stderr, 'Usage: check-package-sizes.cjs windows|macos|linux\n');
	}
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}

// ======================================
// ======= 2/ The packaging jobs ========
// ======================================

let weighed = 0;
for (const [platform, upload] of [
	['windows', '- name: Upload the application and layout'],
	['macos', '- name: Upload the package'],
	['linux', '- name: Upload packages']
]) {
	const action = readSpelled(repoPaths.abs('github', 'actions', `build-${platform}`, 'action.yml'));
	const command = action.indexOf(
		`run: node ${repoPaths.rel('tools.ci')}/publishing/check-package-sizes.cjs ${platform}\n`
	);
	assert.ok(command > 0, `build-${platform} weighs its packages`);
	assert.ok(command < action.indexOf(upload), `build-${platform} weighs them before the upload`);
	// Each declared package is one the job uploads: a renamed asset would leave the table.
	const uploads = action.slice(action.indexOf(upload));
	for (const { name } of platformPackages(budgets, platform)) {
		const asset = name.endsWith('.tar.gz') ? '${{ env.LINUX_BUNDLE_ASSET }}' : name;
		assert.ok(uploads.includes(`/${asset}\n`), `build-${platform} uploads no ${name}`);
		weighed += 1;
	}
}

console.log(`[OK] package sizes: ${weighed} packages weighed against their budget before upload.`);
