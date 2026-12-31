// tools/test/test-linux-canonical-pack-refusals.cjs

/**
 * ==============================================================================
 * MODULE: Linux Canonical Pack Migration Refusals
 * DESCRIPTION:
 * Runs install/canonical_packs.sh on planted folders: what it takes for a
 * completion marker to be trusted, which user files a migration may move, and
 * what it leaves behind when a step fails.
 *
 * FEATURES & RATIONALE:
 * 1. A file the user owns is never moved on a doubt: an unreadable pack, a
 *    foreign backup or a link stops or skips.
 * 2. A migration that cannot record itself fails and leaves no temporary file.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { openCases, posixOnly } = require('./lib/planted-cases.cjs');
const { bashExecutable, bashPath } = require('../lib/host/git-bash.cjs');
const { appPath } = require('../lib/paths.cjs');

posixOnly('Linux canonical pack refusals', 'its cases plant links and FIFOs');

const MIGRATOR = appPath('linux', 'install', 'canonical_packs.sh');
const HANG_BOUND_MS = 30000;
const MARKER = 'marker';

const { check, folder, plant, finish } = openCases('linux canonical pack refusals');

/**
 * Makes one case: bundled, installed and user folders, and a stub folder.
 * @returns {{source: string, installed: string, config: string, bin: string, root: string}}
 */
function folders() {
	const root = folder();
	const made = { root };
	for (const name of ['source', 'installed', 'config', 'bin']) {
		made[name] = path.join(root, name);
		fs.mkdirSync(made[name], { recursive: true });
	}
	return made;
}

/**
 * Replaces one program with a bash body; "$REAL" names the program it hides.
 * @param {Object} made Case folders.
 * @param {string} name Program name.
 * @param {string} body Bash body.
 */
function stub(made, name, body) {
	const real = spawnSync(bashExecutable(), ['-c', `command -v ${name}`], { encoding: 'utf8' });
	fs.writeFileSync(
		path.join(made.bin, name),
		`#!/bin/bash\nREAL='${real.stdout.trim()}'\n${body}\n`,
		{ mode: 0o755 }
	);
}

/**
 * Calls one function of the script, errexit off, with the case's stubs.
 * @param {Object} made Case folders.
 * @param {string} name Function name.
 * @param {...string} args Its arguments.
 * @returns {{status: number, stderr: string}}
 */
function call(made, name, ...args) {
	const result = spawnSync(
		bashExecutable(),
		[
			'-c',
			'source "$1" || exit 90\nPATH="$2:$PATH"\nshift 2\n"$@"',
			'call',
			bashPath(MIGRATOR),
			bashPath(made.bin),
			name,
			...args
		],
		{
			encoding: 'utf8',
			env: { PATH: process.env.PATH, LC_ALL: 'C', CASE: made.root },
			timeout: HANG_BOUND_MS
		}
	);
	assert.ifError(result.error);
	return { status: result.status, stderr: result.stderr };
}

const migrate = (made) =>
	call(made, 'migrate_canonical_packs', made.source, made.installed, made.config);

/**
 * Plants a pack the user never edited: the installed bytes in both places.
 * @param {Object} made Case folders.
 * @param {string} name Pack file name.
 * @param {string} [body] Bytes.
 * @returns {string} The user's file.
 */
function seed(made, name, body = `${name}\n`) {
	fs.writeFileSync(path.join(made.installed, name), body);
	fs.writeFileSync(path.join(made.config, name), body);
	return path.join(made.config, name);
}

const backupOf = (made, name) =>
	path.join(made.config, '.ergopti-migrations', 'canonical-seeds', `${name}.legacy-seed`);
const markerOf = (made) => path.join(made.config, '.ergopti-canonical-packs-v2');
const rightsOf = (folder) => fs.statSync(folder).mode & 0o777;
const temporaries = (made) => fs.readdirSync(made.config).filter((name) => name.includes('.tmp.'));

/**
 * Asks whether a planted marker is trusted.
 * @param {Function} arrange Plants the marker and stubs of one case.
 * @returns {{status: number, stderr: string}}
 */
function admits(arrange) {
	const made = folders();
	const marker = path.join(made.root, MARKER);
	arrange(marker, made);
	return call(made, 'canonical_pack_marker_valid', marker);
}

const written = (marker) => fs.writeFileSync(marker, '2\n');

/** A marker is trusted only as a plain file read whole and unchanged. */
function markers() {
	const refused = (arrange) => assert.equal(admits(arrange).status, 1);
	check('the record a finished migration writes is trusted', () => {
		assert.deepEqual(admits(written), { status: 0, stderr: '' });
	});
	check('another content is not the record', () => {
		refused((marker) => fs.writeFileSync(marker, '1\n'));
		refused((marker) => fs.writeFileSync(marker, '2\n2'));
	});
	check('a link, a folder or a pipe is refused without being read', () => {
		for (const arrange of [
			(marker) => {
				written(`${marker}.real`);
				fs.symlinkSync(`${marker}.real`, marker);
			},
			(marker) => fs.mkdirSync(marker),
			(marker) => assert.equal(spawnSync('mkfifo', [marker]).status, 0)
		])
			assert.deepEqual(admits(arrange), { status: 1, stderr: '' });
	});
	const trusted = (name, programs) =>
		check(name, () => {
			refused((marker, made) => {
				written(marker);
				for (const [program, body] of Object.entries(programs)) stub(made, program, body);
			});
		});
	trusted('a marker whose metadata cannot be read is not trusted', { stat: 'exit 1' });
	trusted('a marker whose metadata cannot be read again is not trusted', {
		stat: 'echo x >> "$CASE/stats"; [ "$(wc -l < "$CASE/stats")" = 1 ] || exit 1; echo same'
	});
	trusted('a read that fails is not trusted, whatever it printed', {
		dd: 'printf "2\\n"; exit 1'
	});
	trusted('a digest that cannot be computed is not trusted', {
		sha256sum: 'echo x >> "$CASE/sums"; [ "$(wc -l < "$CASE/sums")" = 1 ] || exit 1; exec "$REAL"'
	});
	trusted('a marker that changes while it is read is not trusted', {
		stat: 'echo x >> "$CASE/stats"; wc -l < "$CASE/stats"'
	});
	// The read succeeds, then the file is gone or became a link with equal metadata.
	trusted('a marker removed while it is read is not trusted', {
		stat: 'echo same',
		dd: '"$REAL" "$@"; rm -- "$CASE/marker"'
	});
	trusted('a marker turned into a link while it is read is not trusted', {
		stat: 'echo same',
		dd: '"$REAL" "$@"; mv -- "$CASE/marker" "$CASE/real"; ln -s real "$CASE/marker"'
	});
	check('a comparison that cannot read a file says so', () => {
		const made = folders();
		const present = seed(made, 'a.toml');
		for (const pair of [
			[present, `${present}.absent`],
			[`${present}.absent`, present]
		])
			assert.equal(call(made, 'same_bytes', ...pair).status, 2);
	});
}

/** Which user files a migration may move. */
function moves() {
	check('an untrusted marker stops the migration by name', () => {
		const made = folders();
		const pack = seed(made, 'a.toml');
		fs.writeFileSync(markerOf(made), 'other\n');
		const run = migrate(made);
		assert.equal(run.status, 1);
		assert.match(run.stderr, /code=invalid-canonical-pack-marker/);
		assert.ok(fs.existsSync(pack));
	});
	check('a new bundle without packs still retires the old seeds', () => {
		const made = folders();
		seed(made, 'a.toml');
		assert.equal(migrate(made).status, 0);
		assert.ok(fs.existsSync(backupOf(made, 'a.toml')));
	});
	check('private packs stay, and the packs after them are still seen', () => {
		const made = folders();
		const hidden = seed(made, '_local.toml');
		const pack = seed(made, 'b.toml');
		assert.equal(migrate(made).status, 0);
		assert.deepEqual([fs.existsSync(hidden), fs.existsSync(pack)], [true, false]);
	});
	check('a pack the user never had changes nothing for the next one', () => {
		const made = folders();
		fs.writeFileSync(path.join(made.installed, 'a.toml'), 'a\n');
		const pack = seed(made, 'b.toml');
		assert.equal(migrate(made).status, 0);
		assert.ok(!fs.existsSync(pack));
	});
	check('a user file without an installed plain seed is left, the next one still moved', () => {
		const made = folders();
		const own = path.join(made.config, 'a.toml');
		fs.writeFileSync(own, 'mine\n');
		fs.writeFileSync(path.join(made.source, 'a.toml'), 'mine\n');
		const linked = path.join(made.config, 'b.toml');
		fs.writeFileSync(linked, 'b\n');
		fs.writeFileSync(path.join(made.installed, 'target'), 'b\n');
		fs.symlinkSync('target', path.join(made.installed, 'b.toml'));
		const pack = seed(made, 'c.toml');
		assert.equal(migrate(made).status, 0);
		assert.deepEqual(
			[own, linked, pack].map((file) => fs.existsSync(file)),
			[true, true, false]
		);
	});
	check('a pack that cannot be compared stops before anything moves', () => {
		const made = folders();
		const first = seed(made, 'a.toml');
		seed(made, 'b.toml', 'unreadable\n');
		stub(made, 'sha256sum', 'bytes="$(cat)"; [ "$bytes" != unreadable ] || exit 1; echo "$bytes"');
		assert.equal(migrate(made).status, 1);
		assert.ok(fs.existsSync(first));
		assert.ok(!fs.existsSync(markerOf(made)));
	});
}

/** The folders a migration finds or makes. */
function rights() {
	check('the folders already there keep the rights the user gave them', () => {
		for (const closed of [0o700, 0o750]) {
			const made = folders();
			seed(made, 'a.toml');
			const backups = path.dirname(backupOf(made, 'a.toml'));
			fs.mkdirSync(backups, { recursive: true });
			for (const kept of [backups, made.config]) fs.chmodSync(kept, closed);
			assert.equal(migrate(made).status, 0);
			assert.deepEqual([rightsOf(made.config), rightsOf(backups)], [closed, closed]);
		}
	});
	check('folders not there yet are made with ordinary rights', () => {
		const made = folders();
		fs.rmdirSync(made.config);
		assert.equal(migrate(made).status, 0);
		const backups = path.dirname(backupOf(made, 'a.toml'));
		assert.deepEqual([rightsOf(made.config), rightsOf(backups)], [0o755, 0o755]);
	});
	check('a backup folder that cannot be made moves nothing', () => {
		const made = folders();
		const pack = seed(made, 'a.toml');
		fs.writeFileSync(path.join(made.config, '.ergopti-migrations'), 'a file\n');
		assert.equal(migrate(made).status, 1);
		assert.ok(fs.existsSync(pack));
		assert.ok(!fs.existsSync(markerOf(made)));
	});
}

/** Backups and the completion record. */
function records() {
	check('a seed already backed up is removed, its backup left as it is', () => {
		const made = folders();
		const pack = seed(made, 'a.toml');
		fs.mkdirSync(path.dirname(backupOf(made, 'a.toml')), { recursive: true });
		fs.writeFileSync(backupOf(made, 'a.toml'), 'a.toml\n');
		const kept = fs.statSync(backupOf(made, 'a.toml')).ino;
		assert.equal(migrate(made).status, 0);
		assert.ok(!fs.existsSync(pack));
		assert.equal(fs.statSync(backupOf(made, 'a.toml')).ino, kept);
		assert.equal(fs.readFileSync(backupOf(made, 'a.toml'), 'utf8'), 'a.toml\n');
		assert.equal(fs.readFileSync(markerOf(made), 'utf8'), '2\n');
		assert.equal(fs.statSync(markerOf(made)).mode & 0o777, 0o644);
		assert.deepEqual(temporaries(made), []);
	});
	check('a backup that is not a plain equal file stops the migration', () => {
		for (const arrange of [
			(backup) => fs.symlinkSync('nowhere', backup),
			(backup) => fs.writeFileSync(backup, 'other\n')
		]) {
			const made = folders();
			const pack = seed(made, 'a.toml');
			fs.mkdirSync(path.dirname(backupOf(made, 'a.toml')), { recursive: true });
			arrange(backupOf(made, 'a.toml'));
			assert.equal(migrate(made).status, 1);
			assert.ok(fs.existsSync(pack));
		}
	});
	check('a record that cannot be written fails the migration and leaves no temporary', () => {
		for (const program of ['mktemp', 'chmod']) {
			const made = folders();
			stub(made, program, 'exit 1');
			assert.deepEqual(migrate(made), { status: 1, stderr: '' }, program);
			assert.ok(!fs.existsSync(markerOf(made)), program);
			assert.deepEqual(temporaries(made), [], program);
		}
	});
	check('a temporary that cannot be removed still fails the migration', () => {
		const made = folders();
		stub(made, 'chmod', 'exit 1');
		stub(made, 'rm', 'exit 1');
		assert.equal(migrate(made).status, 1);
	});
}

try {
	markers();
	moves();
	rights();
	records();
} finally {
	finish();
}
