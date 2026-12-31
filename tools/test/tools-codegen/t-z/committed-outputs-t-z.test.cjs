// tools/test/tools-codegen/t-z/committed-outputs-t-z.test.cjs

/**
 * ==============================================================================
 * MODULE: Committed Outputs of Generators T to Z
 * DESCRIPTION:
 * A generator run on the repository's sources writes exactly the files that are
 * committed: every header, row and escape.
 * ==============================================================================
 */

'use strict';

const { testCommittedOutputs } = require('../helpers/committed-outputs.cjs');

testCommittedOutputs({
	'hotstrings/codegen-terminators.cjs': 3,
	'hotstrings/codegen-unicode-case.cjs': 2,
	'hotstrings/codegen-unicode-names.cjs': 1,
	'settings/codegen-value-schema.cjs': 3,
	'site/codegen-video-captions.cjs': 3,
	'app/codegen-web-theme-scale.cjs': 3,
	'menu/codegen-window-titles.cjs': 3,
	'layouts/codegen-windows-keyboard-layout.cjs': 4,
	'metrics/codegen-wpm-canon.cjs': 1
});
