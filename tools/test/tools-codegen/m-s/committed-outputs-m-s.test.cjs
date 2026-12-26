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
	'network/codegen-managed-bootstrap.cjs': 4,
	'network/codegen-managed-python-release.cjs': 3,
	'menu/codegen-menu-capabilities.cjs': 1,
	'menu/codegen-menu-row-order.cjs': 2,
	'menu/codegen-menu-section-header.cjs': 2,
	'network/codegen-native-http-failure-stages.cjs': 3,
	'app/codegen-native-theme.cjs': 2,
	'settings/codegen-onboarding-catalogue.cjs': 2,
	'hotstrings/codegen-personal-file-descriptors.cjs': 2,
	'hotstrings/codegen-personal-info-defaults.cjs': 2,
	'ai/codegen-prompt-builder-ahk.cjs': 1,
	'layouts/codegen-reference-keylayouts.cjs': 1,
	'app/codegen-registry-constants.cjs': 4,
	'app/codegen-second-launch.cjs': 1,
	'app/codegen-secure-apps.cjs': 2,
	'actions/codegen-shortcut-sequences.cjs': 3,
	'actions/codegen-slot-roles.cjs': 2,
	'layouts/codegen-studio-ngrams-contract.cjs': 1,
	'site/codegen-subject-hues.cjs': 1
});
