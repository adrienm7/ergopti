// tools/test/test-ci-linux-install-matrix.cjs

/**
 * ==============================================================================
 * MODULE: Linux Install Matrix Tests
 * DESCRIPTION:
 * Holds the reader of the Linux install map: which lots a dev push and a
 * complete run install, the image and preparation each distribution row takes,
 * and every map it refuses before a container is chosen from it.
 *
 * ROOT CAUSE ENCODED:
 * Only slow workflow tests reached this reader, so a map that dropped a lot or
 * a distribution row could pass every quick check.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const Matrix = require('../ci/linux-install-matrix.cjs');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');

const SCRIPT = path.join(__dirname, '..', 'ci', 'linux-install-matrix.cjs');

/** A small map with one lot of every kind, and the coverage that requires it. */
function planted() {
	const install = (distro) => ({
		id: `install-${distro}`,
		kind: 'install',
		container: `${distro}:1`,
		distro,
		image: `${distro}:1`,
		prep: `${distro}-prep`
	});
	const plain = (kind) => ({ id: `lot-${kind}`, kind, container: '' });
	const metadata = {
		'Debian (x)': install('debian'),
		'Arch.1': install('arch'),
		'First start': {
			id: 'first',
			kind: 'first',
			container: '',
			distro: 'debian',
			image: 'debian:1',
			prep: 'p',
			known: 'webkit'
		},
		'First plain': { id: 'first-plain', kind: 'first', container: '', distro: 'd', image: 'i' }
	};
	for (const kind of ['deb', 'rpm', 'appimage', 'archive', 'pkgbuild', 'flatpak', 'update'])
		metadata[`Lot: ${kind}`] = plain(kind);
	const distros = ['debian', 'arch'];
	const named = (stage) => Object.fromEntries(distros.map((d) => [d, [`${stage}-${d}`]]));
	const coverage = {
		jobs: {
			'install-linux': {
				subjects: Object.fromEntries(Object.values(metadata).map((cell) => [cell.id, 1]))
			},
			'test-linux': {
				shards: ['core', ...distros],
				deferrable_shards: ['core'],
				shard_subjects: named('unit')
			},
			'integration-linux-distros': {
				shards: distros,
				shard_subjects: named('integration')
			}
		}
	};
	return { metadata, coverage };
}

function theMapIsAccepted() {
	const { metadata, coverage } = planted();
	const plan = Matrix.validateMap(metadata, coverage);
	assert.deepEqual(plan, { matrix: { lot: Object.keys(metadata) }, metadata });
	assert.deepEqual(Matrix.lotsOfRun(plan, true), Object.keys(metadata));
	assert.deepEqual(Matrix.lotsOfRun(plan, false), ['Lot: deb', 'Lot: appimage', 'Lot: archive']);
	assert.equal(Matrix.selectDistro(plan, 'arch', 'image'), 'arch:1');
	assert.equal(Matrix.selectDistro(plan, 'debian', 'prep'), 'debian-prep');
	assert.throws(
		() => Matrix.selectDistro(plan, 'gentoo', 'image'),
		/Unknown Linux archive distribution: gentoo/
	);
	assert.throws(
		() => Matrix.selectDistro(plan, 'arch', 'id'),
		/Unknown Linux distribution field: id/
	);
	const whole = JSON.stringify(metadata);
	assert.equal(Matrix.selectLot(plan, 'Arch.1', whole), metadata['Arch.1']);
	assert.throws(() => Matrix.selectLot(plan, 'Arch.1', '{}'), /retain the whole authored map/);
	for (const lot of ['Nothing', 'toString', 1])
		assert.throws(() => Matrix.selectLot(plan, lot, whole), /Unknown Linux lot/, String(lot));
}

/** Each change makes a map the reader must refuse. */
const REFUSED = {
	'a lot named with a slash': (p) => rename(p, 'Arch.1', 'a/b'),
	'a lot named from a space': (p) => rename(p, 'Arch.1', ' a'),
	'a lot that is no object': (p) => (p.metadata['Lot: deb'] = null),
	'a lot that is a list': (p) =>
		(p.metadata['Lot: deb'] = Object.assign([], p.metadata['Lot: deb'])),
	'an unknown kind': (p) => (p.metadata['Lot: deb'].kind = 'snap'),
	'a missing field': (p) => delete p.metadata['Arch.1'].prep,
	'a foreign field': (p) => (p.metadata['Lot: deb'].image = 'x'),
	'a known defect of another kind': (p) => (p.metadata['First start'].known = 'gtk'),
	'a number': (p) => (p.metadata['Arch.1'].prep = 1),
	'a new line': (p) => (p.metadata['Arch.1'].prep = 'a\nb'),
	'a carriage return': (p) => (p.metadata['Arch.1'].prep = 'a\rb'),
	'a zero byte': (p) => (p.metadata['Arch.1'].prep = 'a\0b'),
	'an empty field': (p) => (p.metadata['Arch.1'].prep = ''),
	'a subject counted twice': (p) => (p.coverage.jobs['install-linux'].subjects['lot-deb'] = 2),
	'another image than the container': (p) => (p.metadata['Arch.1'].container = 'other'),
	'a subject left out': (p) => delete p.metadata['Lot: deb'],
	'a Unit row left out': (p) => p.coverage.jobs['test-linux'].shards.pop(),
	'a Unit row that records another name': (p) =>
		(p.coverage.jobs['test-linux'].shard_subjects.arch = ['unit-debian']),
	'an Integration row that may defer': (p) =>
		(p.coverage.jobs['integration-linux-distros'].deferrable_shards = []),
	'an Integration row left out': (p) =>
		(p.coverage.jobs['integration-linux-distros'].shards = ['debian']),
	'an Integration row that records another name': (p) =>
		(p.coverage.jobs['integration-linux-distros'].shard_subjects.arch = [])
};

/** Renames one lot, keeping its place. */
function rename(p, from, to) {
	p.metadata = Object.fromEntries(
		Object.entries(p.metadata).map(([lot, cell]) => [lot === from ? to : lot, cell])
	);
}

function aWrongMapIsRefused() {
	for (const [what, change] of Object.entries(REFUSED)) {
		const p = planted();
		change(p);
		assert.throws(() => Matrix.validateMap(p.metadata, p.coverage), assert.AssertionError, what);
	}
	const { coverage } = planted();
	for (const metadata of [null, 'map', []])
		assert.throws(() => Matrix.validateMap(metadata, coverage), assert.AssertionError);
}

function theFilesAreReadInTheirOneForm() {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'install-matrix-'));
	try {
		const { metadata, coverage } = planted();
		const folder = path.join(root, rel('github'));
		fs.mkdirSync(folder, { recursive: true });
		const map = path.join(folder, 'linux-install-matrix.json');
		fs.writeFileSync(map, JSON.stringify(metadata, null, '\t') + '\n');
		fs.writeFileSync(path.join(folder, 'linux-ci-coverage.json'), JSON.stringify(coverage));
		assert.deepEqual(Matrix.loadPlan(root).metadata, metadata);
		fs.writeFileSync(map, JSON.stringify(metadata));
		assert.throws(() => Matrix.loadPlan(root), /canonical closed JSON bytes/);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

/** Runs the command on the repository's own map. */
function theCommandAnswersTheWorkflow() {
	const plan = Matrix.loadPlan(REPO_ROOT);
	const [first] = Object.values(plan.metadata).filter((cell) => cell.kind === 'install');
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'install-output-'));
	try {
		const output = path.join(work, 'output');
		const run = (args, env = {}) => {
			const clean = { ...process.env };
			delete clean.GITHUB_OUTPUT;
			delete clean.COMPLETE;
			return spawnSync(process.execPath, [SCRIPT, ...args], {
				encoding: 'utf8',
				env: { ...clean, ...env }
			});
		};
		for (const field of ['image', 'prep'])
			assert.equal(run(['distro', first.distro, field]).stdout, `${first[field]}\n`);
		for (const [complete, isComplete] of [
			['true', true],
			['false', false]
		]) {
			fs.writeFileSync(output, 'kept=1\n');
			const done = run([], { GITHUB_OUTPUT: output, COMPLETE: complete });
			assert.equal(done.status, 0, done.stderr);
			const lot = Matrix.lotsOfRun(plan, isComplete);
			assert.equal(
				fs.readFileSync(output, 'utf8'),
				`kept=1\nmatrix=${JSON.stringify({ lot })}\nmetadata=${JSON.stringify(plan.metadata)}\n`
			);
		}
		const noLevel = run([], { GITHUB_OUTPUT: output, COMPLETE: 'yes' });
		assert.equal(noLevel.status, 1);
		assert.match(noLevel.stderr, /COMPLETE must say the level of the run/);
		for (const [args, env] of [
			[[], {}],
			[['distro', first.distro], {}],
			[['lot', first.distro, 'image'], {}],
			[['extra'], { GITHUB_OUTPUT: output, COMPLETE: 'true' }]
		]) {
			const refused = run(args, env);
			assert.equal(refused.status, 1, args.join(' '));
			assert.match(refused.stderr, /Usage: node .* distro <distro> <image\|prep>/);
		}
		const imported = spawnSync(process.execPath, ['-e', `require(${JSON.stringify(SCRIPT)})`], {
			encoding: 'utf8'
		});
		assert.deepEqual([imported.status, imported.stdout, imported.stderr], [0, '', '']);
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

theMapIsAccepted();
aWrongMapIsRefused();
theFilesAreReadInTheirOneForm();
theCommandAnswersTheWorkflow();
console.log('PASS Linux install map: its lots, its distribution rows and its refusals');
