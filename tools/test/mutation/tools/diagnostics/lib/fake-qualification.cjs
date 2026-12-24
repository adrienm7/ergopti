// tools/test/mutation/tools/diagnostics/lib/fake-qualification.cjs

/**
 * ==============================================================================
 * MODULE: Fake Release Qualification
 * DESCRIPTION: A literal, date independent stand-in for the release scope owner,
 * installed in the require cache, in this process or in a child through `-r`.
 * ==============================================================================
 */
'use strict';

const { QUALIFICATION, stubModule } = require('./harness.cjs');

const EXPIRY = '2026-12-31T00:00:00Z';
const SOURCE = 'a'.repeat(40);
const STABLE_ID = 'stable-profile';
const POLICY = {
	id: STABLE_ID,
	expires_at: EXPIRY,
	scopes: { 'macos-brew-archive': { path: 'dir/BrewArchiveTests.swift', name: 'testBrew' } }
};

/**
 * Builds the fake and records every call.
 * @param {object} state Editable: owned (the owned-runtime profile or null), calls.
 */
function fakeQualification(state = { owned: null }) {
	state.calls = [];
	const q = {
		environmentContext: (env) => ({ context_of: env.GITHUB_SHA }),
		scopeDisposition: (receipt, scope, sha, context, now) => {
			state.calls.push(['disposition', scope, sha, context, now]);
			return receipt.mode;
		},
		stableNativeProfile: (id) => (id === STABLE_ID ? POLICY : null),
		resolveQualificationProfile: (context, now, scope) => {
			state.calls.push(['resolve', context, now, scope]);
			return state.owned;
		},
		parseClosedJson: (raw) => {
			state.calls.push(['parse', raw]);
			return JSON.parse(raw);
		}
	};
	stubModule(QUALIFICATION, q);
	return state;
}

module.exports = { EXPIRY, SOURCE, STABLE_ID, POLICY, fakeQualification };

if (process.env.DIAG_FAKE_QUALIFICATION)
	fakeQualification({ owned: JSON.parse(process.env.DIAG_FAKE_QUALIFICATION).owned });
