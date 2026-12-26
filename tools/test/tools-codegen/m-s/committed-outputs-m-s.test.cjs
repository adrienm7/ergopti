// tools/test/tools-codegen/m-s/committed-outputs-m-s.test.cjs

/**
 * ==============================================================================
 * MODULE: Committed Outputs of Generators M to S
 * DESCRIPTION:
 * A generator run on the repository's sources writes exactly the files that are
 * committed: every header, row and escape.
 * ==============================================================================
 */

'use strict';

const { testCommittedOutputs } = require('../helpers/committed-outputs.cjs');

testCommittedOutputs({
	'codegen-managed-bootstrap.cjs': 4,
	'codegen-managed-python-release.cjs': 3,
	'codegen-menu-capabilities.cjs': 1,
	'codegen-menu-row-order.cjs': 2,
	'codegen-menu-section-header.cjs': 2,
	'codegen-native-http-failure-stages.cjs': 3,
	'codegen-native-theme.cjs': 2,
	'codegen-onboarding-catalogue.cjs': 2,
	'codegen-personal-file-descriptors.cjs': 2,
	'codegen-personal-info-defaults.cjs': 2,
	'codegen-prompt-builder-ahk.cjs': 1,
	'codegen-reference-keylayouts.cjs': 1,
	'codegen-registry-constants.cjs': 4,
	'codegen-second-launch.cjs': 1,
	'codegen-secure-apps.cjs': 2,
	'codegen-shortcut-sequences.cjs': 3,
	'codegen-slot-roles.cjs': 2,
	'codegen-studio-ngrams-contract.cjs': 1,
	'codegen-subject-hues.cjs': 1
});
