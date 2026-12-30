// tools/test/fixtures/ci-scoped-commands.cjs

/**
 * ==============================================================================
 * MODULE: Commands of the Scoped CI Steps
 * DESCRIPTION:
 * The exact text of the steps a narrowed run may leave out or cut to some
 * checks, for the pipeline wiring contract.
 * ==============================================================================
 */

'use strict';

const COMMON_DISPATCH = [
	'set -euo pipefail',
	'case "$SUITE" in',
	'    js) npm run test:js -- --feature "$FEATURE" ${LOT_CHECKS:+"--only=$LOT_CHECKS"} ;;',
	'    properties) npm run test:properties ;;',
	'    mutation) npm run test:mutation ;;',
	'    mutation-rehearsal) npm run test:mutation-rehearsal ;;',
	"    left-out) echo 'No change since this lot was last green reaches its checks.' ;;",
	'    hotstrings-format) test "${{ steps.hotstrings-format.outcome }}" = success ;;',
	'    *) exit 1 ;;',
	'esac'
].join('\n');

// A lot the change impact plan left out says so instead of running.
const INTEGRATION_DISPATCH = [
	'set -euo pipefail',
	'case "$SUITE" in',
	'    js) npm run test:js -- --feature "$FEATURE" ${LOT_CHECKS:+"--only=$LOT_CHECKS"} ;;',
	"    left-out) echo 'No change since this lot was last green reaches its checks.' ;;",
	'    *) exit 1 ;;',
	'esac'
].join('\n');

// A distribution row runs unless the change impact plan left it out.
const DISTRO_UNIT_IF = "        if: matrix.distro && steps.unit-scope.outputs.run == 'true'\n";

// A lot the change impact plan left out installs nothing.
const LEFT_OUT_CONDITIONS = [
	['shared-validation', "Restore the lots' Ubuntu archives"],
	['shared-validation', 'Install native validation tools'],
	['common-integration', 'Install native integration tools']
].map((step) => [...step, "steps.common-lot.outputs.suite != 'left-out'"]);

// Every stage but the verdict carries the default admission of its lane: the
// success of the stage before it, on a manual dispatch as well. The first stage
// after Unit also asks the change impact plan, and each verdict runs on its own
// answer, whatever failed before it.
const STAGE_CONDITIONS = {
	integration: 'inputs.tail',
	verdict: 'always() && inputs.tail',
	'rows-verdict': 'always() && !inputs.tail'
};

module.exports = {
	COMMON_DISPATCH,
	INTEGRATION_DISPATCH,
	DISTRO_UNIT_IF,
	LEFT_OUT_CONDITIONS,
	STAGE_CONDITIONS
};
