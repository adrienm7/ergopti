// tools/test/mutation/tools/diagnostics/lib/managed-pac.cjs

/**
 * ==============================================================================
 * MODULE: Managed PAC Cohort Fixtures
 * DESCRIPTION: The frozen PAC/WPAD cohort and its passing transcript.
 * ==============================================================================
 */
'use strict';

const assert = require('node:assert/strict');
const h = require('./harness.cjs');
const { open, close, start, pass, ROOT, BUNDLE } = require('./envelope.cjs');
const { EXPIRY, SOURCE, STABLE_ID, fakeQualification } = require('./fake-qualification.cjs');
fakeQualification({ owned: null });
const swift = h.fresh('swift_xctest_evidence.cjs');
const pac = require(h.diagnostics('managed_http_pac_xctest_evidence.cjs'));

const WORKERS = [
	'testExactURLAndOptionalAbsoluteBudgetRemainSeparateFromReadIdleTimeout',
	'testInvalidRequestsRefuseBeforeAnyNativeDispatch',
	'testBinaryFrameLengthAndNULPayloadAreExact',
	'testNativeErrorsNeverReturnPrivateDiagnosticPayload',
	'testActualCFNetworkPACReceivesDistinctHTTPSPathsAndQueries',
	'testActualCFNetworkPACPreservesHTTPPathAndOrderedNativeChoices',
	'testWPADMetadataUsesDHCPOwnerOrNativeResolverWithoutSuffixConstruction',
	'testWPADNativeDNSAdmissionIncludesSingleLabelCompanyDomains',
	'testWPADUnresolvedNativeStateNeverFallsBackToInitialDirectOrFixedProxy',
	'testResolvedNativePACOwnsDiscoveryWithoutReadingForeignMetadata',
	'testActualCFNetworkHTTPPACArgumentShapeObservation',
	'testActualCFNetworkHTTPSPACArgumentShapeObservation'
];
const COHORT = {
	ManagedHTTPWorkerTests: WORKERS,
	ManagedHTTPWireTests: ['testRealNativeTLSFullURLPACOrderedFallbackAndOwnedClosure'],
	ManagedHTTPWPADWireTests: [
		'testDHCPMetadataOwnsRealPACURLRoutesAndRefusesInvalidDiscoveryBeforeNetwork'
	]
};
const NAMES = Object.entries(COHORT).flatMap(([s, m]) => m.map((x) => h.caseName(s, x)));
const SHAPES = [
	'PAC_ARGUMENT_SHAPE purpose=http type=https port=20000',
	'PAC_ARGUMENT_SHAPE purpose=https type=http port=20075'
];

/** The passing transcript with both argument observations. */
const PASSING = (cohort = COHORT) => [...SHAPES, ...h.run(cohort)];
const judge = (lines, a = 0, b = 0, admission) => pac.evaluate(h.text(lines), a, b, admission);
const errors = (lines) => judge(lines).errors;
const at = (lines, needle) => {
	const index = lines.findIndex((line) => line.includes(needle));
	assert(index >= 0, needle);
	return index;
};

module.exports = {
	EXPIRY,
	SOURCE,
	STABLE_ID,
	swift,
	pac,
	WORKERS,
	COHORT,
	NAMES,
	SHAPES,
	PASSING,
	judge,
	errors,
	at
};
