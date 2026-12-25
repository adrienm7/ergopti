// tools/test/tools-codegen/a-g/committed-outputs-a-g.test.cjs

/**
 * ==============================================================================
 * MODULE: Committed Outputs of Generators A to G
 * DESCRIPTION:
 * A generator run on the repository's sources writes exactly the files that are
 * committed: every header, row and escape.
 * ==============================================================================
 */

'use strict';

const { testCommittedOutputs } = require('../helpers/committed-outputs.cjs');

testCommittedOutputs({
	'codegen-action-catalogue.cjs': 6,
	'codegen-adapter-errors.cjs': 1,
	'codegen-app-dirs.cjs': 3,
	'codegen-bootstrap-retry.cjs': 2,
	'codegen-brightness-actions.cjs': 1,
	'codegen-config-keys.cjs': 4,
	'codegen-config-migration-ops.cjs': 1,
	'codegen-contracts-json.cjs': 1,
	'codegen-exe-version-info.cjs': 1,
	'codegen-feature-inventory.cjs': 7,
	'codegen-feature-requirements.cjs': 1,
	'codegen-file-system-ports.cjs': 1,
	'codegen-function-words.cjs': 2,
	'codegen-game-keys.cjs': 2,
	'codegen-gesture-emit-actions-hs.cjs': 1,
	'codegen-gesture-emit-actions-linux.cjs': 1,
	'codegen-gesture-emit-actions.cjs': 1,
	'gen-architecture-diagram.cjs': 1,
	'gen-architecture-svg.cjs': 1
});
