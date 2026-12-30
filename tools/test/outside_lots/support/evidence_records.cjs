// tools/test/outside_lots/support/evidence_records.cjs

/**
 * ==============================================================================
 * MODULE: Launch Evidence Records
 * DESCRIPTION:
 * The records a healthy Windows or macOS launch leaves, and the check that one
 * changed field of a record is refused with the sentence that names it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const timerContract = require('../../../diagnostics/hs_delayed_timer_contract.json');
const karabinerContract = require('../../../diagnostics/hs_karabiner_config_contract.json');
const prior = require('../../fixtures/windows-upgrade-prior.json');
const products = require('../../../lib/product/products.cjs');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { INSTALLED_ENGINE } = require('../../lib/installed-macos-engine.cjs');

const SHA = 'a'.repeat(40);
const PACKAGE = 'b'.repeat(64);
const NONCE = 'c'.repeat(32);
/** The program of the application, by the name it has and by the one before. */
const APP_EXE = `${products.name('app', 'file_stem')}.exe`;
const FORMER_EXE = `${products.manifest.products.app.former.find((one) => !one.folder_only).file_stem}.exe`;
const EXECUTABLE = `C:\\private\\${APP_EXE}`;
/** A field taken out of the record. */
const ABSENT = Symbol('absent');

const sha256 = (data) => crypto.createHash('sha256').update(data).digest('hex');
const digestOf = (relative) => sha256(fs.readFileSync(path.join(repoPaths.REPO_ROOT, relative)));

/** What the parent saw of a compiled start, and the receipt of the started program. */
function windowsStartup(nonce = NONCE, pid = 42) {
	return {
		nonce,
		pid,
		executable: EXECUTABLE,
		launched_sha256: PACKAGE,
		exit_code: 0,
		log_files: 1,
		logged_errors: [],
		receipt: {
			schema_version: 1,
			nonce,
			pid,
			executable: EXECUTABLE,
			compiled: true,
			build_commit: SHA,
			bundle_identity: `0.0.0-dev\n${SHA}`,
			phase: 'ready',
			driver_ready: true,
			menu_ready: true,
			logs_flushed: true
		}
	};
}

/** One start of the upgraded program, with the full save it acknowledged. */
function upgradedLaunch(nonce, pid, schema) {
	return {
		native_startup: windowsStartup(nonce, pid),
		full_save: {
			schema_version: 1,
			nonce,
			pid,
			executable: EXECUTABLE,
			compiled: true,
			build_commit: SHA,
			bundle_identity: `0.0.0-dev\n${SHA}`,
			requested: 2,
			committed: 2,
			settled: 2,
			pending: false
		},
		tree_closed: true,
		wal_absent: true,
		bundle_workspace_absent: true,
		saved_profile: { sha256: '5'.repeat(64), preserved_records: 5, schema_version: schema },
		created_utc: '2026-10-07T12:00:00.0000000Z'
	};
}

/** The upgrade from the released program to this one, both launches included. */
function upgrade(schema) {
	const [before, after, untouched] = ['4', '9', '6'].map((digit) => digit.repeat(64));
	return {
		schema_version: 1,
		prior_install: {
			package_sha256: prior.sha256,
			asset_id: prior.asset_id,
			version: prior.version,
			commit: prior.commit,
			bundle_identity: `${prior.version}\n${prior.commit}`,
			pid: 20,
			executable: `C:\\private\\prior\\${FORMER_EXE}`,
			created_utc: '2026-10-07T12:00:00.0000000Z',
			exit_code: 0,
			tree_closed: true,
			native_profile_before_edit: {
				sha256: before,
				schema_version: prior.config_schema_version,
				metrics_enabled: false,
				metrics_shortcut_typing: 'Ctrl+Alt+M',
				metrics_shortcut_apps: 'Ctrl+Alt+A',
				future_dashboard: { keep: 9, enabled: false },
				source_records_observed: 1
			},
			installed_user_edit: {
				schema_version: 1,
				contract: 'offline-installed-user-edit',
				before_sha256: before,
				after_sha256: after,
				untouched_before_sha256: untouched,
				untouched_after_sha256: untouched,
				profile_schema_version: prior.config_schema_version,
				preserved_records: 5,
				changed: true
			},
			saved_profile: {
				sha256: after,
				preserved_records: 5,
				schema_version: prior.config_schema_version
			},
			extracted_assets: structuredClone(prior.extracted_assets)
		},
		launches: [
			upgradedLaunch('d'.repeat(32), 43, schema),
			upgradedLaunch('e'.repeat(32), 44, schema)
		]
	};
}

/** What a clean Mac measured of the delayed timer. */
const timer = () => ({
	schema_version: 1,
	contract: timerContract.contract,
	runtime: 'native Hammerspoon',
	version: timerContract.runtime_version,
	complete: true,
	checks: 18,
	nonce: 'a'.repeat(32),
	pid: 42,
	executable: INSTALLED_ENGINE,
	preference_restored: true
});

/** What a Mac measured of the private Karabiner graphs. */
const karabiner = () => ({
	...karabinerContract.summary_fixed,
	version: timerContract.runtime_version,
	nonce: 'a'.repeat(32),
	pid: 42,
	executable: INSTALLED_ENGINE,
	variant_count: 8,
	manipulator_count: 240,
	preference_restored: true
});

/** One receipt of the guardian's registration, read back and retired. */
const guardian = () => ({
	kind: 'native-helper-registration',
	rejected: { exit: 64 },
	registered: { exit: 0 },
	observed: { exit: 0, stdout: 'ready\n' },
	repeated: { exit: 0 },
	rejected_unregister: { exit: 64 },
	unregistered: { exit: 0, stdout: 'unregistered\n' },
	repeated_unregister: { exit: 0 },
	job_status_after_rejected_unregister: 0,
	initial_job_status: 113,
	job_status_after_unregister: 113,
	job_status_after_repeated_unregister: 113,
	final_job_status: 113,
	unregistration_verified: true,
	job_absent_after_cleanup: true,
	cleanup_errors: []
});

/** A copy of a record with one field changed; a path reads « a.b.0 ». */
function changed(record, field, value) {
	const copy = structuredClone(record);
	if (field === '') return value;
	const names = field.split('.');
	const last = names.pop();
	const owner = names.reduce((one, name) => one[name], copy);
	if (value === ABSENT) delete owner[last];
	else owner[last] = value;
	return copy;
}

/**
 * Every changed record is refused with its own sentence. A case is
 * [field, value, sentence]; without a sentence, the refusal is an assertion's.
 * @param {(record: object) => void} admit What judges a record.
 * @param {object} healthy A record it admits.
 * @param {Array} cases
 */
function refusesEach(admit, healthy, cases) {
	admit(structuredClone(healthy));
	for (const [field, value, sentence] of cases) {
		const said = `${field} = ${String(typeof value === 'object' ? JSON.stringify(value) : String(value))}`;
		assert.throws(
			() => admit(changed(healthy, field, value)),
			(error) => {
				assert.ok(error instanceof assert.AssertionError, `${said}: ${error.stack}`);
				// A refused comparison writes its difference below its sentence.
				if (sentence !== undefined)
					assert.equal(
						`${error.message}\n`.startsWith(`${sentence}\n`),
						true,
						`${said}: ${error.message}`
					);
				return true;
			},
			`${said} was admitted`
		);
	}
}

module.exports = {
	APP_EXE,
	FORMER_EXE,
	ABSENT,
	EXECUTABLE,
	NONCE,
	PACKAGE,
	SHA,
	changed,
	digestOf,
	guardian,
	karabiner,
	prior,
	refusesEach,
	sha256,
	timer,
	upgrade,
	upgradedLaunch,
	windowsStartup
};
