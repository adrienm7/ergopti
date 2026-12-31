// tools/test/outside_lots/releases/records/desktop_record_writer.test.cjs

/**
 * ==============================================================================
 * MODULE: Desktop Record Writer Test
 * DESCRIPTION:
 * How the record of a start is written, and read back: the measures of its scenario,
 * the downloaded package it started, the upgrade that joins it once.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const {
	currentSchemaVersion,
	readColdBootstrapEvidence,
	readEvidence,
	readGuardianEvidence,
	recordMac,
	recordWindows,
	recordWindowsUpgrade
} = require('../../../desktop-ci-evidence.cjs');
const {
	APP_EXE,
	EXECUTABLE,
	SHA,
	changed,
	karabiner,
	sha256,
	timer,
	upgrade,
	windowsStartup
} = require('../../support/evidence_records.cjs');
const { OTHER, inFolder, write } = require('../../support/desktop_records.cjs');

/** A Windows package at the path the start names, as this host spells it. */
function windowsResult(at) {
	const archive = at(APP_EXE);
	fs.writeFileSync(archive, 'package');
	const startup = windowsStartup();
	for (const owner of [startup, startup.receipt]) owner.executable = `C:${archive}`;
	startup.launched_sha256 = sha256('package');
	return { archive, startup };
}

/**
 * What a hosted Windows start leaves, and the two commands that record it. The
 * path of this host has no drive: the resolved one is given one, as on Windows.
 */
function windowsRecorder(at) {
	const { archive, startup } = windowsResult(at);
	const output = at('evidence.json');
	const recorded = (record, name, value) => {
		const { resolve } = path;
		write(at(name), value);
		path.resolve = (...words) => (words[0] === archive ? `C:${archive}` : resolve(...words));
		try {
			record(at(name), archive, output);
		} finally {
			path.resolve = resolve;
		}
	};
	const result = {
		marker_seen: true,
		crashed_early: false,
		marker_seconds: 3,
		native_startup: startup
	};
	const foreign = structuredClone(result);
	for (const owner of [foreign.native_startup, foreign.native_startup.receipt])
		owner.executable = EXECUTABLE;
	const wanted = {
		schema_version: 1,
		platform: 'windows',
		sha: SHA,
		runner: 'windows-latest',
		scenario: 'startup',
		package_sha256: sha256('package'),
		marker_seen: true,
		crashed_early: false,
		marker_seconds: 3,
		failures: [],
		native_startup: startup
	};
	return {
		archive,
		output,
		result,
		foreign,
		wanted,
		record: (value) => recorded(recordWindows, 'result.json', value),
		join(upgraded, existing = wanted) {
			write(output, existing);
			recorded(recordWindowsUpgrade, 'upgrade.json', upgraded);
		}
	};
}

test('a macOS launch record keeps the measures of its scenario alone', () => {
	inFolder({ GITHUB_SHA: SHA, MATRIX_RUNNER: 'macos-15' }, (at, folder) => {
		fs.writeFileSync(at('app.zip'), 'package');
		const measures = { native_delayed_timer: timer(), native_karabiner_config: karabiner() };
		const record = (result) => {
			write(at('result.json'), result);
			recordMac(at('result.json'), at('app.zip'), at('evidence.json'));
			return fs.readFileSync(at('evidence.json'), 'utf8');
		};
		for (const [scenario, kept] of [
			['clean', { native_delayed_timer: timer() }],
			['karabiner_config', { native_karabiner_config: karabiner() }],
			['other', {}]
		]) {
			const wanted = {
				schema_version: 1,
				platform: 'macos',
				sha: SHA,
				runner: 'macos-15',
				scenario,
				package_sha256: sha256('package'),
				failures: [],
				...kept
			};
			assert.equal(record({ scenario, failures: [], ...measures }), `${JSON.stringify(wanted)}\n`);
			assert.deepEqual(readEvidence(folder), [wanted]);
		}
		assert.ok(
			record({ scenario: 'other', failures: [] }).includes('"other"'),
			'it measures nothing'
		);
		for (const [result, message] of [
			[{ scenario: 'clean', failures: ['one'], ...measures }, 'Launch reported failures'],
			[{ failures: [], ...measures }, 'Missing scenario'],
			[{ scenario: 'clean', failures: [] }, 'Missing native delayed-timer evidence'],
			[{ scenario: 'karabiner_config', failures: [] }, 'Missing native Karabiner evidence']
		])
			assert.throws(
				() => record(result),
				(error) => error.message.split('\n')[0] === message
			);
	});
});

test('a Windows launch record is the start of the downloaded package', () => {
	inFolder({ GITHUB_SHA: SHA }, (at) => {
		const { output, result, foreign, wanted, record } = windowsRecorder(at);
		for (const [value, message] of [
			[{ ...result, marker_seen: false }, 'Bundle was not extracted'],
			[{ ...result, crashed_early: true }, 'Startup failed before readiness'],
			[{ ...result, native_startup: null }, 'Missing native Windows readiness evidence'],
			[foreign, 'The recorded package was not the launched executable']
		])
			assert.throws(
				() => record(value),
				(error) => error.message.split('\n')[0] === message,
				message
			);
		for (const sha of [`${SHA}0`, `x${SHA}`])
			inFolder({ GITHUB_SHA: sha }, () =>
				assert.throws(() => record(result), { message: 'Invalid commit' })
			);
		assert.equal(fs.existsSync(output), false);
		record(result);
		assert.equal(fs.readFileSync(output, 'utf8'), `${JSON.stringify(wanted)}\n`);
	});
});

test('an upgrade joins the record of the same start, once', () => {
	inFolder({ GITHUB_SHA: SHA }, (at) => {
		const { archive, output, foreign, wanted, join } = windowsRecorder(at);
		const summary = upgrade(currentSchemaVersion());
		for (const { native_startup: one, full_save: save } of summary.launches) {
			Object.assign(one, { launched_sha256: sha256('package'), executable: `C:${archive}` });
			one.receipt.executable = `C:${archive}`;
			save.executable = `C:${archive}`;
		}
		const elsewhere = changed(wanted, 'native_startup', foreign.native_startup);
		const borrowed = windowsStartup('d'.repeat(32));
		for (const owner of [borrowed, borrowed.receipt]) owner.executable = `C:${archive}`;
		borrowed.launched_sha256 = sha256('package');
		for (const [existing, message] of [
			[{ ...wanted, sha: 'f'.repeat(40) }, 'Fresh startup evidence belongs to another commit'],
			[{ ...wanted, package_sha256: OTHER }, 'Upgrade uses a different packaged executable'],
			[{ ...wanted, failures: ['one'] }, undefined],
			[{ ...wanted, native_startup: null }, 'Missing native Windows readiness evidence'],
			[elsewhere, 'The upgrade package was not the admitted executable'],
			[{ ...wanted, native_startup: borrowed }, 'Upgrade borrowed the fresh-startup nonce'],
			[{ ...wanted, compiled_upgrade: {} }, 'Compiled upgrade evidence is already owned']
		]) {
			assert.throws(
				() => join(summary, existing),
				(error) =>
					error instanceof assert.AssertionError &&
					(message === undefined || error.message.split('\n')[0] === message),
				message
			);
			assert.equal(fs.readFileSync(output, 'utf8'), JSON.stringify(existing));
		}
		assert.throws(() => join({ ...summary, launches: [] }), /warm launches are required/);
		for (const sha of [`${SHA}0`, `x${SHA}`])
			inFolder({ GITHUB_SHA: sha }, () =>
				assert.throws(() => join(summary), { message: 'Invalid commit' })
			);
		join(summary);
		assert.equal(
			fs.readFileSync(output, 'utf8'),
			`${JSON.stringify({ ...wanted, compiled_upgrade: summary })}\n`
		);
	});
});

test('records are read one by one from every folder, by their exact name', () => {
	inFolder({}, (at, folder) => {
		for (const name of ['b/deep', 'a']) fs.mkdirSync(at(name), { recursive: true });
		write(at('a/evidence.json'), 1);
		write(at('b/deep/evidence.json'), 2);
		write(at('b/cold-bootstrap-evidence.json'), 3);
		write(at('b/guardian-evidence.json'), 4);
		write(at('other.json'), 5);
		assert.deepEqual(readEvidence(folder), [1, 2]);
		assert.deepEqual(readColdBootstrapEvidence(folder), [3]);
		assert.deepEqual(readGuardianEvidence(folder), [4]);
	});
});
