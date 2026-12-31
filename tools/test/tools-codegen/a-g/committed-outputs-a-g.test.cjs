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
	'codegen-ai-tables-lua.cjs': 1,
	'codegen-emulation-defaults-lua.cjs': 1,
	'actions/codegen-action-catalogue.cjs': 6,
	'app/codegen-adapter-errors.cjs': 1,
	'app/codegen-app-dirs.cjs': 3,
	'network/codegen-bootstrap-retry.cjs': 2,
	'actions/codegen-brightness-actions.cjs': 1,
	'settings/codegen-config-keys.cjs': 4,
	'settings/codegen-config-migration-ops.cjs': 1,
	'settings/codegen-contracts-json.cjs': 1,
	'app/codegen-exe-version-info.cjs': 1,
	'settings/codegen-feature-inventory.cjs': 2,
	'settings/codegen-feature-requirements.cjs': 1,
	'app/codegen-file-system-ports.cjs': 1,
	'hotstrings/codegen-function-words.cjs': 2,
	'actions/codegen-game-keys.cjs': 2,
	'actions/codegen-gesture-emit-actions-hs.cjs': 1,
	'actions/codegen-gesture-emit-actions-linux.cjs': 1,
	'actions/codegen-gesture-emit-actions.cjs': 1,
	'repository/gen-architecture-diagram.cjs': 1,
	'repository/gen-architecture-svg.cjs': 1
});
