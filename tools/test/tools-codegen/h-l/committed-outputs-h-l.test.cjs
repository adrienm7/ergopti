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
	'layouts/codegen-hid-key-identity-hs.cjs': 1,
	'hotstrings/codegen-hotstring-catalogue-js.cjs': 1,
	'hotstrings/codegen-hotstring-import-sources.cjs': 3,
	'app/codegen-identifiers.cjs': 6,
	'hotstrings/codegen-insertion-policy.cjs': 2,
	'layouts/codegen-kbd-setup-stub-js.cjs': 2,
	'layouts/codegen-key-legend-js.cjs': 1,
	'layouts/codegen-key-names.cjs': 3,
	'layouts/codegen-keycode-data-js.cjs': 1,
	'metrics/codegen-keystats-queries.cjs': 2,
	'metrics/codegen-keystats-roi-case.cjs': 2,
	'metrics/codegen-keystats-roi-policy.cjs': 1,
	'metrics/codegen-keystats-tokens.cjs': 3,
	'layouts/codegen-layer-editor-data-js.cjs': 1,
	'layouts/codegen-layout-composer-check.cjs': 1,
	'layouts/codegen-layout-composer-corpus.cjs': 1,
	'layouts/codegen-layout-composer-data-js.cjs': 1,
	'layouts/codegen-layout-editor-export-assets-js.cjs': 1,
	'layouts/codegen-layout-editor-kbd-dll-js.cjs': 1,
	'layouts/codegen-layout-editor-klc-js.cjs': 1,
	'layouts/codegen-layout-editor-tables-js.cjs': 1,
	'layouts/codegen-layout-source-emulation.cjs': 5,
	'network/codegen-linux-native-runtime.cjs': 7,
	'app/codegen-linux-shell-messages.cjs': 21,
	'ai/codegen-llm-profiles-data-ahk.cjs': 1,
	'app/codegen-locale-tables.cjs': 3,
	'metrics/codegen-log-export.cjs': 2
});
