// tools/test/fixtures/full-run-plan.cjs

/**
 * ==============================================================================
 * MODULE: Plan of a Run That Leaves Nothing Out
 * DESCRIPTION:
 * The change impact outputs of a full run, as the workflow hands them to
 * publication-plan.cjs: every lane, every Unit row, every later stage, every
 * Common check and the site chain. A contract whose subject is not the
 * narrowing spreads it, so a new plan field is added here once.
 * ==============================================================================
 */

'use strict';

module.exports = Object.freeze({
	CI_PLAN_LANE_WINDOWS: 'true',
	CI_PLAN_LANE_MACOS: 'true',
	CI_PLAN_LANE_LINUX: 'true',
	CI_PLAN_UNIT_ROWS_WINDOWS: 'full',
	CI_PLAN_UNIT_ROWS_MACOS: 'full',
	CI_PLAN_UNIT_ROWS_LINUX: 'full',
	CI_PLAN_TAIL_WINDOWS: 'true',
	CI_PLAN_TAIL_MACOS: 'true',
	CI_PLAN_TAIL_LINUX: 'true',
	CI_PLAN_COMMON_CHECKS: 'full',
	CI_PLAN_COMMON_SITE: 'true'
});
