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
	'codegen-terminal-chords.cjs': 2,
	'codegen-terminators.cjs': 3,
	'codegen-unicode-names.cjs': 1,
	'codegen-update-channels.cjs': 3,
	'codegen-value-schema.cjs': 3,
	'codegen-video-captions.cjs': 3,
	'codegen-web-theme-scale.cjs': 3,
	'codegen-window-titles.cjs': 3,
	'codegen-windows-keyboard-layout.cjs': 4
});
