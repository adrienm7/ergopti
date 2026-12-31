// tools/test/outside_lots/releases/records/compiled_upgrade_record.test.cjs

/**
 * ==============================================================================
 * MODULE: Upgrade Record Refusals Test
 * DESCRIPTION:
 * A Windows release is published once the upgrade from the released program is
 * proved to keep a user's settings. Every field of that proof, changed alone, is
 * refused with the sentence that names it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	verifyFullSave,
	verifyInstalledUserBoundary,
	verifyUpgrade
} = require('../../../compiled-upgrade-contract.cjs');
const { verifyWindowsStartup } = require('../../../desktop-ci-evidence.cjs');
const {
	ABSENT,
	APP_EXE,
	FORMER_EXE,
	PACKAGE,
	SHA,
	changed,
	prior,
	refusesEach,
	upgrade,
	upgradedLaunch
} = require('../../support/evidence_records.cjs');

const SCHEMA = prior.config_schema_version + 1;
const OTHER = '7'.repeat(64);
const admit = (record) => verifyUpgrade(record, SHA, PACKAGE, verifyWindowsStartup, SCHEMA);

test('the released program was installed, ran and ended', () => {
	const install = (field, ...rest) => [`prior_install.${field}`, ...rest];
	refusesEach(admit, upgrade(SCHEMA), [
		['', null, 'Missing compiled upgrade evidence'],
		['', 'text', 'Missing compiled upgrade evidence'],
		['schema_version', 2],
		['prior_install', null, 'Missing genuine prior installation'],
		['prior_install', 'text', 'Missing genuine prior installation'],
		install('package_sha256', OTHER, 'Prior package is not the trusted release'),
		install('asset_id', 1),
		install('version', '1.0.8'),
		install('commit', SHA),
		install(
			'bundle_identity',
			`${prior.version} ${prior.commit}`,
			'The actual released old bundle was not installed'
		),
		install('pid', 0),
		install('pid', -1),
		install('pid', '20'),
		install('executable', 7),
		install('executable', FORMER_EXE),
		install('executable', 'C:\\private\\Other.exe'),
		install('created_utc', '26-10-07T12:00'),
		install('created_utc', 'at 2026-10-07T12:00'),
		install('created_utc', '2026-10-07 12:00'),
		install('exit_code', 1),
		install('tree_closed', false, 'Prior installation process ownership is unresolved'),
		install('saved_profile', ABSENT),
		install('saved_profile.sha256', `x${'9'.repeat(64)}`),
		install('saved_profile.sha256', `${'9'.repeat(64)}x`),
		install('saved_profile.preserved_records', 4),
		install(
			'saved_profile.schema_version',
			SCHEMA,
			'The edited installed upgrade input did not retain the pinned prior schema'
		),
		install('native_profile_before_edit', null, 'Missing native prior profile before edit'),
		install(
			'extracted_assets.0.bytes',
			1,
			'Prior extracted assets differ from the verified released payload'
		)
	]);
	// A path is read as Windows reads it: the case of a name is not a difference.
	admit(changed(upgrade(SCHEMA), 'prior_install.executable', 'c:/x/ERGOPTIPLUS.EXE'));
	admit(changed(upgrade(SCHEMA), 'prior_install.pid', 1));
});

test('the current program never stands in for the released one', () => {
	assert.throws(() => verifyUpgrade(upgrade(SCHEMA), SHA, prior.sha256, () => {}, SCHEMA), {
		message: 'The current binary cannot stand in for the old release'
	});
});

test('the current schema is a whole number past the released one', () => {
	for (const schema of [undefined, String(SCHEMA), prior.config_schema_version, SCHEMA + 0.5])
		assert.throws(
			() => verifyUpgrade(upgrade(SCHEMA), SHA, PACKAGE, verifyWindowsStartup, schema),
			{
				message: 'Missing current canonical configuration schema'
			}
		);
});

test('both starts of the upgraded program saved, and left nothing behind', () => {
	const healthy = upgrade(SCHEMA);
	const [first, second] = healthy.launches;
	const count = 'Both upgraded and installed warm launches are required';
	refusesEach(admit, healthy, [
		['launches', ABSENT, count],
		['launches', [first], count],
		['launches', [first, second, upgradedLaunch('f'.repeat(32), 45, SCHEMA)], count],
		[
			'launches.0.native_startup.exit_code',
			1,
			'The compiled readiness probe did not exit successfully'
		],
		['launches.1.full_save', null, 'Missing compiled full-save receipt'],
		['launches.0.tree_closed', false, 'Compiled upgrade process tree is still owned'],
		['launches.0.wal_absent', false, 'Compiled save retained WAL debt'],
		[
			'launches.0.bundle_workspace_absent',
			false,
			'Installed bundle retained staging or rollback debt'
		],
		['launches.0.saved_profile', ABSENT],
		['launches.0.saved_profile.sha256', `x${'5'.repeat(64)}`],
		['launches.0.saved_profile.sha256', `${'5'.repeat(64)}x`],
		['launches.0.saved_profile.preserved_records', 6],
		[
			'launches.1.saved_profile.schema_version',
			SCHEMA - 1,
			'Installed saved profile differs from the current canonical schema'
		],
		['launches.0.created_utc', '2026-10-07 12:00'],
		['launches.0.created_utc', 'at 2026-10-07T12:00'],
		['launches.0.created_utc', '2026-1-07T12:00'],
		[
			'launches.1',
			upgradedLaunch('d'.repeat(32), 44, SCHEMA),
			'The installed warm launch borrowed an earlier nonce'
		],
		[
			'launches.1',
			upgradedLaunch('e'.repeat(32), 43, SCHEMA),
			'The installed warm launch borrowed an earlier native process'
		]
	]);
	// Windows gives a number back to a later process: its start tells them apart.
	const again = upgradedLaunch('e'.repeat(32), 43, SCHEMA);
	admit(changed(healthy, 'launches.1', { ...again, created_utc: '2026-10-07T12:01:00Z' }));
});

test('a full save is the acknowledgment of this very start', () => {
	const { full_save: healthy, native_startup: startup } = upgradedLaunch(
		'd'.repeat(32),
		43,
		SCHEMA
	);
	const foreign = (key) => `Foreign or incomplete compiled full save: ${key}`;
	refusesEach((receipt) => verifyFullSave(receipt, startup, SHA), healthy, [
		['', undefined, 'Missing compiled full-save receipt'],
		['', 'text', 'Missing compiled full-save receipt'],
		...Object.keys(healthy).map((key) => [key, ABSENT, 'Malformed compiled full-save receipt']),
		['more', 1, 'Malformed compiled full-save receipt'],
		['schema_version', 2, foreign('schema_version')],
		['nonce', 'e'.repeat(32), foreign('nonce')],
		['pid', 44, foreign('pid')],
		['compiled', false, foreign('compiled')],
		['build_commit', 'f'.repeat(40), foreign('build_commit')],
		['bundle_identity', `old\n${SHA}`, foreign('bundle_identity')],
		['pending', true, foreign('pending')],
		['executable', 7],
		['executable', 'C:\\private\\Other.exe', 'Full save came from another executable'],
		...['requested', 'committed', 'settled'].flatMap((key) =>
			[0, '2', 1.5].map((value) => [key, value, `Invalid full-save generation: ${key}`])
		),
		['committed', 1, 'Full save is uncommitted'],
		['settled', 1, 'Full save is unsettled']
	]);
	for (const [key, value] of [
		['executable', `c:/PRIVATE/x/../${APP_EXE.toLowerCase().replace('exe', 'EXE')}`],
		['requested', 1],
		['committed', 3],
		['settled', 3]
	])
		verifyFullSave(changed(healthy, key, value), startup, SHA);
});

test('the edit of the installed settings starts from what the released program wrote', () => {
	const { prior_install: healthy } = upgrade(SCHEMA);
	const native = (field, ...rest) => [`native_profile_before_edit.${field}`, ...rest];
	const edit = (field, ...rest) => [`installed_user_edit.${field}`, ...rest];
	const count = 'Invalid native source-record observation';
	refusesEach(verifyInstalledUserBoundary, healthy, [
		['native_profile_before_edit', ABSENT, 'Missing native prior profile before edit'],
		['native_profile_before_edit', 'text', 'Missing native prior profile before edit'],
		...Object.keys(healthy.native_profile_before_edit).map((key) =>
			native(key, ABSENT, 'Malformed native prior profile')
		),
		native('sha256', `x${'4'.repeat(64)}`),
		native('sha256', `${'4'.repeat(64)}x`),
		native('schema_version', SCHEMA),
		native('metrics_enabled', true),
		native('metrics_shortcut_typing', 'Ctrl+Alt+A'),
		native('metrics_shortcut_apps', 'Ctrl+Alt+M'),
		native('future_dashboard', { keep: 9, enabled: true }),
		native('future_dashboard', { keep: 8, enabled: false }),
		...[-1, 6, 1.5, '1'].map((value) => native('source_records_observed', value, count)),
		['installed_user_edit', ABSENT, 'Missing offline installed-user edit boundary'],
		['installed_user_edit', 'text', 'Missing offline installed-user edit boundary'],
		...Object.keys(healthy.installed_user_edit).map((key) =>
			edit(key, ABSENT, 'Malformed installed-user edit boundary')
		),
		edit('schema_version', 2),
		edit('contract', 'another'),
		edit('before_sha256', OTHER, 'Boundary borrowed another native profile'),
		edit('after_sha256', OTHER, 'Upgrade input differs from the edited native profile'),
		edit('untouched_before_sha256', `${'6'.repeat(64)}x`),
		edit('untouched_before_sha256', `x${'6'.repeat(64)}`),
		edit('untouched_after_sha256', OTHER, 'Offline edit lost unrelated native bytes'),
		edit('profile_schema_version', SCHEMA),
		edit('preserved_records', 4),
		edit('changed', false)
	]);
	for (const observed of [0, 5])
		verifyInstalledUserBoundary(
			changed(healthy, 'native_profile_before_edit.source_records_observed', observed)
		);
	for (const [field, twin, value] of [
		['native_profile_before_edit.sha256', 'before_sha256', 'text'],
		['installed_user_edit.untouched_before_sha256', 'untouched_after_sha256', 'text']
	]) {
		const record = changed(healthy, field, value);
		record.installed_user_edit[twin] = value;
		assert.throws(() => verifyInstalledUserBoundary(record), assert.AssertionError, field);
	}
	// An edit that found every line in place changed nothing, and says so.
	const same = changed(healthy, 'saved_profile.sha256', '4'.repeat(64));
	Object.assign(same.installed_user_edit, { after_sha256: '4'.repeat(64), changed: false });
	verifyInstalledUserBoundary(same);
});
