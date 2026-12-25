// tools/test/mutation/tools/diagnostics/swift-admission.test.js

/**
 * ==============================================================================
 * MODULE: Swift XCTest Admission Tests
 * DESCRIPTION: Scope admissions, their joint rules, the skip patterns and the
 * closed provenance of swift_xctest_evidence.cjs.
 * ==============================================================================
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { MODULE } = require('./lib/harness.cjs');
const { fresh, tmp, write, patch } = require('./lib/harness.cjs');
const { EXPIRY, SOURCE, STABLE_ID, fakeQualification } = require('./lib/fake-qualification.cjs');

const state = fakeQualification({ owned: null });
const swift = fresh('swift_xctest_evidence.cjs');

const PAC_METHODS = { ManagedHTTPWireTests: ['testWire'], Other: ['testA', 'testB'] };
const FIXED_PAC = {
	ManagedBootstrapDownloadTests: ['testActualNativeBootstrapTLSFullURLPACAndArtifactPublication']
};
const CLASSES = ['ManagedHTTPWorkerTests', 'ManagedHTTPWireTests', 'ManagedHTTPWPADWireTests'];
const OWNED = {
	id: STABLE_ID,
	expires_at: EXPIRY,
	scopes: { 'macos-owned-runtime': { methods: { OwnedSuite: ['testOwned'] } } }
};
const NOW = new Date('2026-12-24T00:00:00Z');

/** Admits one PAC receipt of the given mode and profile. */
function pac(mode, profile = STABLE_ID, sha = SOURCE) {
	return swift.pacQualification(
		{ mode, profile_id: profile, expires_at: EXPIRY, artifact: { methods: PAC_METHODS } },
		{ GITHUB_SHA: sha },
		NOW
	);
}

/** Admits one Brew receipt, with the owned-runtime profile currently resolved. */
function brew(mode, { owned = null, profile = STABLE_ID, sha = SOURCE, expiry = EXPIRY } = {}) {
	state.owned = owned;
	return swift.brewQualification(
		{
			mode,
			profile_id: profile,
			expires_at: expiry,
			artifact: { path: 'some/dir/BrewTests.swift', name: 'testBrewArchive' }
		},
		{ GITHUB_SHA: sha },
		NOW
	);
}

/** The Brew provenance, only reachable through a judged verdict. */
const brewDetails = (admission, brewAdmission) =>
	swift.evaluate('', 0, 0, undefined, admission, brewAdmission).brew_qualification ?? null;

const MISMATCH = {
	name: 'TypeError',
	message: 'The package scope receipts do not own the same publication.'
};

test('a PAC admission asks for its own scope with the current source and clock', () => {
	state.calls.length = 0;
	const admission = pac('deferred');
	assert.deepEqual(state.calls, [
		['disposition', 'macos-native-pac', SOURCE, { context_of: SOURCE }, NOW]
	]);
	assert.deepEqual(admission, {
		mode: 'deferred',
		source_sha: SOURCE,
		profile_id: STABLE_ID,
		expires_at: EXPIRY,
		methods: PAC_METHODS
	});
	assert(Object.isFrozen(admission));
	assert(Object.isFrozen(admission.methods));
	assert(Object.isFrozen(admission.methods.Other));
	assert.notEqual(admission.methods.Other, PAC_METHODS.Other);
});

test('an unstable profile captures neither methods nor expiry', () => {
	assert.deepEqual(pac('full', 'auto'), {
		mode: 'full',
		source_sha: SOURCE,
		profile_id: 'auto'
	});
});

test('the environment and clock default to the running process', (t) => {
	patch(t, process.env, { GITHUB_SHA: 'b'.repeat(40) });
	const before = Date.now();
	state.calls.length = 0;
	state.owned = null;
	const receipt = {
		mode: 'full',
		profile_id: 'auto',
		expires_at: EXPIRY,
		artifact: { path: 'x.swift', name: 'n' }
	};
	assert.equal(swift.pacQualification(receipt).source_sha, 'b'.repeat(40));
	assert.equal(swift.brewQualification(receipt).source_sha, 'b'.repeat(40));
	for (const call of state.calls.filter((c) => c[0] === 'disposition')) {
		assert(call[4] instanceof Date);
		assert(call[4].getTime() >= before && call[4].getTime() <= Date.now());
	}
});

test('receipt files are read through the closed JSON parser', (t) => {
	const directory = tmp(t);
	patch(t, process.env, { GITHUB_SHA: SOURCE });
	const raw = JSON.stringify({
		mode: 'full',
		profile_id: 'auto',
		expires_at: EXPIRY,
		artifact: { path: 'é.swift', name: 'n' }
	});
	const file = write(directory, 'receipt.json', raw);
	state.owned = null;
	for (const read of [swift.readPacQualification, swift.readBrewQualification]) {
		state.calls.length = 0;
		assert.equal(read(file).source_sha, SOURCE);
		assert.deepEqual(state.calls[0], ['parse', raw]);
	}
});

test('a Brew admission captures the artifact and the owned-runtime methods', () => {
	state.calls.length = 0;
	const deferred = brew('deferred');
	assert.deepEqual(state.calls, [
		['disposition', 'macos-brew-archive', SOURCE, { context_of: SOURCE }, NOW],
		['resolve', { context_of: SOURCE }, NOW, 'macos-owned-runtime']
	]);
	assert.deepEqual(deferred, {
		mode: 'deferred',
		source_sha: SOURCE,
		profile_id: STABLE_ID,
		expires_at: EXPIRY,
		methods: { BrewTests: ['testBrewArchive'] }
	});
	assert(Object.isFrozen(deferred));
	const owned = brew('full', { owned: { ...OWNED, id: 'owned-id', expires_at: 'later' } });
	assert.deepEqual(owned, {
		mode: 'full',
		source_sha: SOURCE,
		profile_id: STABLE_ID,
		expires_at: EXPIRY,
		owned_runtime_methods: { OwnedSuite: ['testOwned'] },
		owned_runtime_profile_id: 'owned-id',
		owned_runtime_expires_at: 'later'
	});
	assert(Object.isFrozen(owned.owned_runtime_methods.OwnedSuite));
});

test('a Brew deferral needs a stable profile shared with the owned runtime', () => {
	assert.throws(() => brew('deferred', { profile: 'auto' }), {
		name: 'TypeError',
		message: 'Only a stable native profile admits this Brew routing.'
	});
	assert.equal(brew('full', { profile: 'auto' }).mode, 'full');
	assert.throws(() => brew('deferred', { owned: { ...OWNED, id: 'other' } }), {
		name: 'TypeError',
		message: 'The Brew and owned-runtime deferrals must share one profile.'
	});
	assert.equal(brew('deferred', { owned: OWNED }).owned_runtime_profile_id, STABLE_ID);
});

test('receipts the collector never admitted are refused', () => {
	const forged = { ...pac('deferred') };
	assert.throws(() => swift.pacQualificationDetails(forged), {
		name: 'TypeError',
		message: 'Unadmitted PAC qualification.'
	});
	const forgedBrew = { ...brew('deferred') };
	assert.throws(() => brewDetails(pac('full'), forgedBrew), {
		name: 'TypeError',
		message: 'Unadmitted Brew qualification.'
	});
	const admitted = pac('full');
	assert.throws(() => brewDetails(admitted, admitted), /Unadmitted Brew/);
	assert.throws(() => swift.pacQualificationDetails(brew('deferred')), /Unadmitted PAC/);
});

test('PAC provenance is narrow for a stable profile and whole for another', () => {
	assert.equal(swift.pacQualificationDetails(null), null);
	assert.equal(swift.pacQualificationDetails(pac('full')), null);
	assert.deepEqual(swift.pacQualificationDetails(pac('deferred')), {
		scope: 'macos-native-pac',
		status: 'deferred',
		qualified: false,
		classes: [],
		methods: PAC_METHODS,
		source_sha: SOURCE,
		profile_id: STABLE_ID,
		expires_at: EXPIRY
	});
	assert.deepEqual(swift.pacQualificationDetails(pac('deferred', 'auto')), {
		scope: 'macos-native-pac',
		status: 'deferred',
		qualified: false,
		classes: CLASSES,
		methods: FIXED_PAC,
		source_sha: SOURCE,
		profile_id: 'auto'
	});
});

test('Brew and owned-runtime provenance are exact and absent when nothing is deferred', () => {
	const full = pac('full');
	assert.equal(brewDetails(full, null), null);
	assert.equal(brewDetails(full, brew('full')), null);
	assert.deepEqual(brewDetails(full, brew('deferred')), {
		scope: 'macos-brew-archive',
		status: 'deferred',
		qualified: false,
		methods: { BrewTests: ['testBrewArchive'] },
		source_sha: SOURCE,
		profile_id: STABLE_ID,
		expires_at: EXPIRY
	});
	assert.equal(swift.packageSkipPattern(full, brew('full')), '');
	assert.equal(
		swift.pacSkipPattern(full, brew('deferred')),
		`^${MODULE}Tests[.](?:BrewTests/testBrewArchive$)`
	);
});

test('the joined receipts must own one publication', () => {
	const owned = { owned: OWNED };
	assert.throws(() => brewDetails(null, brew('deferred')), MISMATCH);
	assert.throws(() => brewDetails(null, brew('full', owned)), MISMATCH);
	assert.equal(brewDetails(null, brew('full')), null);
	const other = 'c'.repeat(40);
	assert.throws(
		() => swift.pacSkipPattern(pac('full'), brew('deferred', { sha: other })),
		MISMATCH
	);
	assert.equal(swift.packageSkipPattern(pac('full'), brew('full', { sha: other })), '');
	// An unstable deferred PAC receipt can never be joined with another deferral.
	assert.throws(() => swift.pacSkipPattern(pac('deferred', 'auto'), brew('deferred')), MISMATCH);
	// Profile and expiry are compared across every deferred row.
	const otherProfile = { owned: { ...OWNED, id: 'other' } };
	assert.throws(() => swift.pacSkipPattern(pac('deferred'), brew('full', otherProfile)), MISMATCH);
	const otherExpiry = { owned: { ...OWNED, expires_at: 'other' } };
	assert.throws(() => swift.pacSkipPattern(pac('deferred'), brew('full', otherExpiry)), MISMATCH);
	assert.throws(
		() => swift.pacSkipPattern(pac('deferred'), brew('deferred', { expiry: 'other' })),
		MISMATCH
	);
});

test('the owned-runtime provenance names its own profile and expiry', () => {
	const full = pac('full', 'auto');
	const admission = brew('full', { owned: { ...OWNED, id: 'owned-id', expires_at: 'later' } });
	assert.equal(
		swift.packageSkipPattern(full, admission),
		`^${MODULE}Tests[.](?:OwnedSuite/testOwned$)`
	);
	assert.equal(
		swift.pacSkipPattern(full, admission),
		`^${MODULE}Tests[.](?:OwnedSuite/testOwned$)`
	);
});

test('the skip pattern names exactly the deferred methods', () => {
	assert.equal(
		swift.pacSkipPattern(pac('deferred')),
		`^${MODULE}Tests[.](?:ManagedHTTPWireTests/testWire$|Other/testA$|Other/testB$)`
	);
	assert.equal(
		swift.pacSkipPattern(pac('deferred', 'auto')),
		`^${MODULE}Tests[.](?:(?:ManagedHTTPWorkerTests|ManagedHTTPWireTests|ManagedHTTPWPADWireTests)/|` +
			'ManagedBootstrapDownloadTests/testActualNativeBootstrapTLSFullURLPACAndArtifactPublication$)'
	);
	assert.equal(
		swift.pacSkipPattern(pac('deferred'), brew('deferred', { owned: OWNED })),
		`^${MODULE}Tests[.](?:ManagedHTTPWireTests/testWire$|Other/testA$|Other/testB$` +
			'|BrewTests/testBrewArchive$|OwnedSuite/testOwned$)'
	);
});

test('a skip pattern is refused when nothing is deferred', () => {
	const refusal = {
		name: 'Error',
		message: 'Package tests may only be omitted under an active scope.'
	};
	assert.throws(() => swift.pacSkipPattern(null), refusal);
	assert.throws(() => swift.pacSkipPattern(pac('full')), refusal);
	for (const pair of [
		[null, brew('full')],
		[pac('full'), null],
		[null, null]
	])
		assert.throws(() => swift.packageSkipPattern(...pair), {
			name: 'TypeError',
			message: 'The package step needs both scope receipts.'
		});
	assert.equal(
		swift.packageSkipPattern(pac('deferred'), brew('full')),
		swift.pacSkipPattern(pac('deferred'))
	);
});
