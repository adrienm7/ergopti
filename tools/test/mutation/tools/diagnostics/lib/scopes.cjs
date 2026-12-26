// tools/test/mutation/tools/diagnostics/lib/scopes.cjs

/**
 * ==============================================================================
 * MODULE: Logger Scope Inventories
 * DESCRIPTION: Independent literal copies of the frozen native logger inventories
 * and the inputs each source receipt binds.
 * ==============================================================================
 */
'use strict';

const { rel } = require('#paths');
const { MODULE } = require('./harness.cjs');
const methods = `
		testNativeSplitRecordsAndFinalTailsUseWriteTimeDay
		testInheritedWriterBlocksEOFAndFinalTailSettlement
		testPipeCloseUncertaintyRemainsStickyWithoutNumericRetry
		testSinkCloseUncertaintyBlocksSuccessfulRetirement
		testInvalidUTF8RefusesLogSuccessButClosesRealPipes
		testReplacedConfiguredDirectoryRefusesBothOldAndForeignSink
		testActualGuardianMappedShellBothStreamsAndFinalTailsPersistBeforeRetirement
	`
	.trim()
	.split(/\s+/);

const SCOPES = {
	daemon: {
		cls: 'SuspendedImageLogCaptureTests',
		scope: 'native-daemon-log-seven',
		count: 7,
		methods
	},
	numeric: {
		cls: 'LoggerDatagramNumericTests',
		scope: 'native-logger-numeric-three',
		count: 3,
		methods: `
		testUnrepresentableEnvelopeNumbersRefuseWithoutCrashingOrConfiguring
		testUnrepresentableConfigureNumbersCannotCreateAConfiguredDirectory
		testUnrepresentableRecordAndBatchSequencesCannotWriteOrAdvance
	`
			.trim()
			.split(/\s+/)
	}
};

const REGRESSION = {
	LoggerDatagramWorkerTests: `
		testAcceptedRecordFansOutOnceAndDuplicateOnlyAcknowledges
		testBatchValidatesEveryRecordBeforeWritingAndAcknowledgesTheFinalSequence
		testBatchRetrySkipsTheDurablePrefixAndResumesAtExpectedSequence
		testBatchBoundsAndContiguityRejectBeforeAnyWrite
		testGapAndStaleSessionCannotWriteWhileNewSessionRestartsAtOne
		testDelayedOldConfigureCannotRollBackTheActiveReloadSession
		testFreshLauncherAcceptsPersistedPreviousSessionFromPriorProcess
		testWrongTokenAndNonLoopbackSourceReceiveNoProtocolOracle
		testConfigureRefusalEchoesTheAuthenticatedRequestSession
		testMalformedDateAndTopicCannotEscapeOrMutateAnySink
		testNULInDiagnosticIsEscapedWithoutBlockingTheSequenceQueue
		testRetryAfterPartialFanoutDoesNotDuplicateCompletedFiles
		testShortWriteRollbackLeavesOneRecordInEverySink
		testFailedShortWriteRollbackRetainsDebtBeforeRetry
		testFailedRollbackSynchronizationRetainsDebtBeforeRetry
		testDrainReceiveLoopBoundsZeroLengthDatagrams
		testBoundLoopbackWorkerAcknowledgesPersistedRecord
		testConfigurePurgesExpiredDailyAndRetiredTopicalFiles
		testConfigurePurgesTheDailyLogsOfTheFormerAppName
		testFirstRecordOnNewWallClockDayRearmsRetentionWithoutReconfigure
		testSinkReusesADescriptorAcrossAppendsAndReopensAfterUnlink
		testSlowDatagramIsReportedWithItsCostBreakdown
		testFastDatagramIsNotReported
	`
		.trim()
		.split(/\s+/),
	OwnedLogDirectoryTests: `
		testSymlinkedLogsFolderIsAcceptedAndWrittenThrough
		testSymlinkedConfigRootCreatesTheMissingLogsFolderInsideTheTarget
		testSymlinkedDriverFolderIsAccepted
		testOnlyTheApplicationFolderIsRestrictedToItsOwner
		testPreexistingSourceRunLogsAreReused
		testDanglingLogsLinkIsRefusedAndItsTargetIsNeverCreated
		testDanglingAncestorLinkNamesTheAncestor
		testRegularFileInPlaceOfTheFolderIsNotADirectory
		testRelativePathIsInvalid
		testNoFollowAnyRefusesAnIntermediateLink
		testProcessorNamesTheRefusalInTheNackAndReportsIt
		testEveryRefusalHasALocalizedAlertInTheSharedCatalog
		testLocaleChoiceFollowsTheDriverThenTheSystemThenEnglish
	`
		.trim()
		.split(/\s+/)
};

const INPUTS = {
	daemon: [
		rel('github.workflows', 'ci-macos.yml'),
		rel('tools', 'diagnostics', 'macos/xctest/native_daemon_log_xctest_evidence.cjs'),
		rel('tools', 'diagnostics', 'macos/xctest/swift_xctest_evidence.cjs'),
		rel('tools', 'diagnostics', 'macos/xctest/native_pac_source_evidence.cjs'),
		rel('tools', 'diagnostics', 'macos/xctest/item36_xctest_evidence.cjs'),
		rel('tools.ci', 'release/dev-release-qualification.cjs')
	],
	numeric: [
		rel('github.workflows', 'ci-macos.yml'),
		rel('github', 'ci', 'dev_release_qualification_exceptions.json'),
		rel('github', 'ci', 'stable_release_qualification_exception.json'),
		rel('tools', 'diagnostics', 'macos/xctest/native_logger_numeric_xctest_evidence.cjs'),
		rel('tools', 'diagnostics', 'macos/xctest/run_logger_numeric_native.sh'),
		rel('tools', 'diagnostics', 'macos/xctest/native_daemon_log_xctest_evidence.cjs'),
		rel('tools', 'diagnostics', 'macos/xctest/swift_xctest_evidence.cjs'),
		rel('tools', 'diagnostics', 'macos/xctest/native_pac_source_evidence.cjs'),
		rel('tools', 'diagnostics', 'macos/xctest/item36_xctest_evidence.cjs'),
		rel('tools.ci', 'release/dev-release-qualification.cjs'),
		rel('ergoptia.macos', 'launcher', 'Sources', `${MODULE}`, 'LoggerDatagramWorker.swift'),
		rel('ergoptia.macos', 'launcher', 'Tests', `${MODULE}Tests`, 'LoggerDatagramNumericTests.swift')
	],
	regression: [
		rel('github.workflows', 'ci-macos.yml'),
		rel('github', 'ci', 'dev_release_qualification_exceptions.json'),
		rel('github', 'ci', 'stable_release_qualification_exception.json'),
		rel('tools', 'diagnostics', 'macos/xctest/native_logger_regression_xctest_evidence.cjs'),
		rel('tools', 'diagnostics', 'macos/xctest/native_daemon_log_xctest_evidence.cjs'),
		rel('tools', 'diagnostics', 'macos/xctest/swift_xctest_evidence.cjs'),
		rel('tools', 'diagnostics', 'macos/xctest/native_pac_source_evidence.cjs'),
		rel('tools', 'diagnostics', 'macos/xctest/item36_xctest_evidence.cjs'),
		rel('tools.ci', 'release/dev-release-qualification.cjs'),
		rel('ergoptia.macos', 'launcher', 'Sources', `${MODULE}`, 'LoggerDatagramWorker.swift'),
		rel('ergoptia.macos', 'launcher', 'Sources', `${MODULE}`, 'OwnedLogDirectory.swift'),
		rel('ergoptia.macos', 'launcher', 'Tests', `${MODULE}Tests`, 'LoggerDatagramWorkerTests.swift'),
		rel('ergoptia.macos', 'launcher', 'Tests', `${MODULE}Tests`, 'OwnedLogDirectoryTests.swift')
	]
};

const PAC_SOURCE = `
	testStrictUTF8AndBOMAdmission
	testStrictUTF16RejectsMalformedSurrogatesAndNUL
	testAuthorityScopeIncludesCanonicalSchemeHostEffectivePort
	testBindingEscapesRequestDataAndRefusesInvalidSource
	testRealPACSourceDecodersRetireEverySession
	testRealPACSourceStatusSizeAndEncodingRefusalsRetire
	testRealPACSourceRedirectsHaveFreshCredentialFreeOwners
	testRealPACSourceTrustAnchorsPreserveHostnameAndDowngradeRefusal
	testRealPACSourceDeadlineRefusesAndRetiresBeforeReplacement
	testOriginalLookupBudgetIncludesSettingsPreparation
`
	.trim()
	.split(/\s+/);

module.exports = {
	REGRESSION,
	INPUTS,
	SCOPES,
	PAC_SOURCE
};
