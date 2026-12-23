// tools/ci/plan-summary.cjs

/**
 * ==============================================================================
 * MODULE: Change Impact Summary
 * DESCRIPTION:
 * Renders the decisions of the change impact planner for the run summary: what
 * each part runs and why, and the older reds the run carries, by name.
 * ==============================================================================
 */

'use strict';

const UnitScope = require('./unit-scope.cjs');
const CommonScope = require('./common-scope.cjs');
const { LANE_TITLES } = require('./part-plan.cjs');

/**
 * Renders the plan for the run summary.
 * @param {{narrow: boolean, reason: string}} scope
 * @param {object} plan The lanes, the site chain, Common and the features touched.
 * @param {string[]} reds Older reds this run runs again.
 * @returns {string}
 */
function summaryTable(scope, { lanes, site, common, features }, reds) {
	const row = (...cells) =>
		'| ' + cells.map((text) => String(text).replace(/\|/g, '\\|')).join(' | ') + ' |';
	const units = ({ mode, rows, whole, files }) =>
		mode === UnitScope.FULL
			? 'every row'
			: 'rows: ' +
				rows.map((name) => name + (whole.includes(name) ? ' (whole)' : '')).join(', ') +
				(files.length ? '; ' + files.length + ' listed file(s)' : '');
	const lines = [
		'## Change impact plan',
		'',
		'Scope: ' +
			(scope.narrow
				? 'narrowed to the changed files (' + scope.reason + ')'
				: 'full (' + scope.reason + ')') +
			'.',
		'A nightly full run on dev catches what a narrowed run left out.',
		'',
		row('Part', 'Decision', 'Why'),
		row('---', '---', '---')
	];
	for (const lane of Object.keys(LANE_TITLES)) {
		const { runs, tail, reason } = lanes[lane];
		lines.push(row(LANE_TITLES[lane], runs ? 'runs' : 'skipped', reason));
		if (runs)
			lines.push(
				row(LANE_TITLES[lane] + ' Unit tests', units(lanes[lane].scope), ''),
				row(LANE_TITLES[lane] + ' later stages', tail ? 'run' : 'skipped', '')
			);
	}
	lines.push(
		row('Common site chain', site.runs ? 'runs' : 'skipped', site.reason),
		row(
			'Common checks',
			common.scope.mode === CommonScope.FULL ? 'every lot' : 'the lots listed',
			common.reasons.join('; ') || 'nothing to check'
		),
		'',
		reds.length
			? 'Still red from an older run, run again whole: ' + reds.join(', ') + '.'
			: 'No older red to carry.',
		'',
		features.length
			? 'Features touched: ' + features.join(', ') + '.'
			: 'No feature domain touched.',
		''
	);
	return lines.join('\n');
}

module.exports = { summaryTable };
