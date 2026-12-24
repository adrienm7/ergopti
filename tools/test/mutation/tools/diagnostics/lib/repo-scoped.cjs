// tools/test/mutation/tools/diagnostics/lib/repo-scoped.cjs

/**
 * ==============================================================================
 * MODULE: Scoped Receipt Checkout
 * DESCRIPTION: The fake checkout under the item 36 inventory which the logger and
 * PAC source receipts extend with their own inputs.
 * ==============================================================================
 */
'use strict';

const { rel } = require('#paths');
const r = require('./repo.cjs');

// Independent copy of the item 36 inventory the underlying receipt verifies.
const ITEM36 = {
	ReleaseArchiveStagingTests: [
		'testBothNativeArchivesKeepSignedBundleBytesModesSymlinksAndMetadata',
		'testPreferredArchiveChecksRejectDigestVersionCorruptionAndUnknownFormat',
		'testPrivateArchiveChildEnvironmentPreservesParentAndExecutableSearchPath',
		'testRequirementDisplayEvidenceRetainsBoundedEscapedOwnedStreams',
		'testActualNativeRequirementDisplayKeepsBothStreamsAndExitStatus',
		'testCIInstallSelectsDeclaredArchiveAndPreservesIndependentSignedSource',
		'testCIPreferredArchiveNeverFallsBackAfterDigestExtractionOrSignatureRefusal',
		'testActualSparkleFileKeyBindsBothArchivesAndRefusesCrossedSameLengthSignatures'
	],
	SparkleArchiveUpdateAcceptanceTests: [
		'testPhysicalFixtureDirectoryUsesNativeRealpathThroughOwnedAlias',
		'testChildRefusalCaptureProjectsOnlyOneCompleteClosedCategory',
		'testSignatureAndApplicationFactsContainOnlyClosedObservations',
		'testUpdateProgressRequiresCompleteClosedFramesAndTheActualChildPID',
		'testStartupAdmissionRefusalIdentityRequiresExactRetiredProgressAndFixedTypedFields',
		'testRefusalErrorChainAdmitsOnlyBoundReceiptAndClosedDomainLabels',
		'testRefusalErrorChainRejectsForeignRecipientEventVersionAndNonce',
		'testRefusalErrorChainRejectsMalformedOrExcessiveIdentityRecords',
		'testNetworkProgressCounterDoesNotInventSuccessfulDelivery',
		'testServerExitRefusalMessageProjectsOnlyClosedFacts',
		'testDirectNativeChildExitACKAndCaptureRetirementAreIdempotent',
		'testSignaledOwnedChildProvidesTerminalCapturesWithoutAdmittingFinish',
		'testOwnedCensusPathAdmitsParentAliasWithoutAdoptingDirectoryReplacement',
		'testStartupFramesDistinguishActualPrefixEmptyAndRefusedCapture',
		'testActualSparkleTarXZUpdateRefusesWrongKeyPreservesOldAppAndRetriesThroughRelaunch'
	],
	HomebrewArchiveAcceptanceTests: [
		'testRealBrewZIPInstallXZUpgradeAndRefusalsPreserveInstalledState'
	]
};

/** Files the item 36 receipt tracks, by relative path. */
function item36Files() {
	const files = {
		[r.LAUNCHER + '/Package.swift']: 'package\n',
		[rel('tools.build', 'b.cjs')]: 'b\n'
	};
	for (const [suite, methods] of Object.entries(ITEM36))
		files[`${r.TESTS}/${suite}.swift`] = r.swiftClass(suite, methods);
	return files;
}

/** A clean checkout holding the item 36 inputs, the extra inputs and the given files. */
function checkout(t, inputs, files = {}) {
	const all = item36Files();
	for (const input of inputs) all[input] = input + '\n';
	return r.repository(t, { ...all, ...files });
}

module.exports = { checkout, ITEM36 };
