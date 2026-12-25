// tools/test/tools-codegen/h-l/committed-outputs-h-l.test.cjs

/**
 * ==============================================================================
 * MODULE: Committed Outputs of Generators H to L
 * DESCRIPTION:
 * A generator run on the repository's sources writes exactly the files that are
 * committed: every header, row and escape.
 * ==============================================================================
 */

'use strict';

const { testCommittedOutputs } = require('../helpers/committed-outputs.cjs');

testCommittedOutputs({
	'codegen-hid-key-identity-hs.cjs': 1,
	'codegen-hotstring-catalogue-js.cjs': 1,
	'codegen-hotstring-import-sources.cjs': 3,
	'codegen-identifiers.cjs': 6,
	'codegen-insertion-policy.cjs': 2,
	'codegen-kbd-setup-stub-js.cjs': 2,
	'codegen-key-legend-js.cjs': 1,
	'codegen-key-names.cjs': 3,
	'codegen-keycode-data-js.cjs': 1,
	'codegen-keystats-queries.cjs': 2,
	'codegen-keystats-roi-case.cjs': 2,
	'codegen-keystats-roi-policy.cjs': 1,
	'codegen-keystats-tokens.cjs': 3,
	'codegen-layer-editor-data-js.cjs': 1,
	'codegen-layout-composer-check.cjs': 1,
	'codegen-layout-composer-corpus.cjs': 1,
	'codegen-layout-composer-data-js.cjs': 1,
	'codegen-layout-editor-export-assets-js.cjs': 1,
	'codegen-layout-editor-kbd-dll-js.cjs': 1,
	'codegen-layout-editor-klc-js.cjs': 1,
	'codegen-layout-editor-tables-js.cjs': 1,
	'codegen-layout-source-emulation.cjs': 5,
	'codegen-linux-native-runtime.cjs': 7,
	'codegen-linux-shell-messages.cjs': 21,
	'codegen-llm-profiles-data-ahk.cjs': 1,
	'codegen-locale-tables.cjs': 3,
	'codegen-log-export.cjs': 2
});
