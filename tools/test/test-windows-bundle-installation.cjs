// tools/test/test-windows-bundle-installation.cjs

/**
 * ==============================================================================
 * MODULE: Windows Bundle Installation Guard
 * DESCRIPTION:
 * Builds the archive the Windows executable embeds from the real files of the
 * repository, installs it as a first launch does, and compares every installed
 * file with the inventory the executable is compiled with.
 *
 * FEATURES & RATIONALE:
 * 1. On every host: only the native parts need Windows, and a stand-in takes the
 *    place of each. Two steps of the builder that no longer agreed (the interface
 *    texts compacted, then given back the keys of the texts before that) were
 *    seen by the Windows build of the CI alone, hours after the push.
 * 2. As the installation: the inventory names the files that get their keys back,
 *    and a length or a digest that differs refuses the installation.
 * 3. Can fail: a damaged file, a missing one and one too many are each planted.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('#paths');
const { pythonExecutable } = require('../lib/host/python.cjs');
const { restoreKeys } = require('../lib/product/bundle-key-template.cjs');
const { readZip } = require('../ci/security/windows-exe-av-surface.cjs');

const BUILDER = repoPaths.abs('tools.build', 'release/build_static_bundle.py');
const MANIFEST = repoPaths.rel('tools.build', 'windows/windows_bundle_manifest.json');
const OUTPUT_LIMIT = 64 * 1024 * 1024;
const INVENTORY_ROW = /^\s*\["((?:[^"`]|`.)*)", (\d+), "([0-9a-f]{64})"\],?$/gm;
const KEYLESS_FILES = /_Bundle_CompiledKeyless\(\) \{[^[]*\[([^\]]*)\]/;

// =====================================
// =====================================
// ======= 1/ Build and install ========
// =====================================
// =====================================

/**
 * Runs the bundle builder with the Python of the host.
 * @param {...string} args Its arguments.
 * @returns {string} Its output.
 */
function builder(...args) {
	const run = spawnSync(pythonExecutable(), [BUILDER, ...args], {
		encoding: 'utf8',
		maxBuffer: OUTPUT_LIMIT
	});
	assert.equal(run.status, 0, `${args.join(' ')}: ${run.stderr}`);
	return run.stdout;
}

/**
 * Stages what the bundle ships, a stand-in in place of each native part.
 * @param {string} root The empty folder it goes in.
 */
function stage(root) {
	const write = (file, put) => {
		const target = path.join(root, file);
		fs.mkdirSync(path.dirname(target), { recursive: true });
		put(target);
	};
	const copy = (file) =>
		write(file, (target) => fs.copyFileSync(path.join(repoPaths.REPO_ROOT, file), target));
	const { files } = JSON.parse(builder('--list'));
	for (const { source, built_by: builtBy } of files) {
		if (builtBy) write(source, (target) => fs.writeFileSync(target, `stand-in of ${source}`));
		else copy(source);
	}
	for (const file of new Set([MANIFEST, ...files.flatMap((row) => row.built_by ?? [])])) copy(file);
}

/**
 * What the executable is compiled with.
 * @param {string} source The generated inventory.
 * @returns {{rows: Map<string, {size: number, digest: string}>, keyless: string[]}} It, read.
 */
function readInventory(source) {
	const rows = [...source.matchAll(INVENTORY_ROW)];
	return {
		rows: new Map(rows.map(([, name, size, digest]) => [name, { size: Number(size), digest }])),
		keyless: [...(KEYLESS_FILES.exec(source)?.[1] ?? '').matchAll(/"([^"]+)"/g)].map(
			([, name]) => name
		)
	};
}

/**
 * Compares an installation with the inventory of its build.
 * @param {Array<{name: string, data: Buffer}>} installed The files, their keys back.
 * @param {Map<string, {size: number, digest: string}>} rows The inventory.
 * @returns {string[]} Each reason the installation is refused for.
 */
function refusals(installed, rows) {
	const left = new Map(rows);
	const wrong = installed.flatMap(({ name, data }) => {
		const row = left.get(name);
		left.delete(name);
		if (!row) return [`${name}: not in the inventory`];
		if (row.size !== data.length) return [`${name}: ${data.length} bytes, not ${row.size}`];
		const digest = crypto.createHash('sha256').update(data).digest('hex');
		return digest === row.digest ? [] : [`${name}: other bytes than those of the build`];
	});
	return [...wrong, ...[...left.keys()].map((name) => `${name}: missing`)];
}

// ==================================
// ==================================
// ======= 2/ The real bundle =======
// ==================================
// ==================================

const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-bundle-installation-'));
try {
	const root = path.join(work, 'repository');
	stage(root);
	const archive = path.join(work, 'build', 'static_bundle.zip');
	builder('--repo-root', root, '--output', archive);

	const { rows, keyless } = readInventory(
		fs.readFileSync(path.join(work, 'build', 'bundle_inventory.ahk'), 'utf8')
	);
	const manifest = repoPaths.expandData(
		JSON.parse(fs.readFileSync(path.join(root, MANIFEST), 'utf8'))
	);
	const members = readZip(fs.readFileSync(archive));
	const installed = restoreKeys(members, manifest);
	assert.deepEqual(refusals(installed, rows), [], 'the installation would be refused');

	const restored = installed.filter(({ data }, at) => !data.equals(members[at].data));
	assert.ok(restored.length > 0, 'no file shipped without its keys');
	assert.deepEqual(
		restored.map(({ name }) => name).sort(),
		[...keyless].sort(),
		'the executable gives their keys back to other files than those that lost them'
	);

	// Each refusal can happen.
	const [first, ...others] = installed;
	const damaged = Buffer.from(first.data);
	damaged[0] ^= 1;
	assert.deepEqual(refusals(others, rows), [`${first.name}: missing`]);
	assert.deepEqual(refusals([{ name: first.name, data: damaged }, ...others], rows), [
		`${first.name}: other bytes than those of the build`
	]);
	assert.deepEqual(refusals([...installed, { name: 'more', data: damaged }], rows), [
		'more: not in the inventory'
	]);
	assert.equal(refusals(members, rows).length, keyless.length, 'the archive before its keys');
	console.log(
		`[OK] The ${installed.length} files of the Windows bundle install as they were built, ${keyless.length} of them given their keys back.`
	);
} finally {
	fs.rmSync(work, { recursive: true, force: true });
}
