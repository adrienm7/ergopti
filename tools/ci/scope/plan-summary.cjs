// tools/ci/scope/plan-summary.cjs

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
const { COMPLETE_ONLY } = require('./complete-only.cjs');
const { LANE_TITLES } = require('./part-plan.cjs');

// The names a persisted plan field keeps, below publication-plan's bound.
const MAX_CARRIED = 3500;

/** What a branch run is compared with, and what that leaves unproven. */
function baseLines({ branch, sha }) {
	return [
		'Compared with `' + branch + '`, which this branch left at ' + sha.slice(0, 12) + '.',
		...(branch === 'dev'
			? []
			: ['What `' + branch + '` itself changes beside dev is not proven by this run.']),
		''
	];
}

/** The parts dev has red, as a branch run tells them: those it runs, then those it leaves out. */
function devRedLines(devReds) {
	const list = (runs, title) => {
		const reds = devReds.filter((red) => red.runs === runs);
		if (reds.length === 0) return [];
		return [
			title,
			'',
			...reds.flatMap(({ jobs, run, held }) =>
				jobs.map(
					(job) =>
						'- ' +
						job +
						' — red on dev too (run ' +
						run +
						(held ? '' : ', at a commit this branch does not hold') +
						')'
				)
			),
			''
		];
	};
	if (devReds.length === 0) return ['Nothing is red on dev.', ''];
	return [
		...list(true, 'Red on dev too, and run here: a red below may not come from this branch.'),
		...list(false, 'Red on dev and left out here: no change of this branch reaches it.')
	];
}

/** The older reds a dev push runs again. */
function carriedLines(reds) {
	if (reds.length === 0) return ['No older red to carry.', ''];
	return ['Still red from an older run, run again whole: ' + reds.join(', ') + '.', ''];
}

/** The row naming the lots of Common nothing reaches, if there is one. */
function leftLots({ left = [] }) {
	if (left.length === 0) return [];
	return [['Common lots left out', left.join(', '), 'no change reaches their checks']];
}

/**
 * Renders the plan for the run summary.
 * @param {{narrow: boolean, reason: string}} scope
 * @param {object} plan The lanes, the site chain, Common and the features touched;
 *   for a branch run, also the base it is compared with and what dev has red.
 * @param {string[]} reds Older reds this run runs again.
 * @returns {string}
 */
function summaryTable(scope, { lanes, site, android, ios, common, features, base, devReds }, reds) {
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
				: 'complete (' + scope.reason + ')') +
			'.',
		'',
		...(base ? baseLines(base) : []),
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
		row('Android app', android.runs ? 'runs' : 'skipped', android.reason),
		row('iOS keyboard', ios.runs ? 'runs' : 'skipped', ios.reason),
		row('Common site chain', site.runs ? 'runs' : 'skipped', site.reason),
		row(
			'Common checks',
			common.scope.mode === CommonScope.FULL ? 'every lot' : 'the lots listed',
			common.reasons.join('; ') || 'nothing to check'
		),
		...leftLots(common).map((cells) => row(...cells)),
		'',
		...(devReds ? devRedLines(devReds) : carriedLines(reds)),
		features.length
			? 'Features touched: ' + features.join(', ') + '.'
			: 'No feature domain touched.',
		''
	);
	if (scope.narrow)
		lines.push(
			'Left to the complete run of CI (main, a prerelease, or a manual run whose scope is complete):',
			'',
			...COMPLETE_ONLY.map((check) => '- ' + check),
			''
		);
	return lines.join('\n');
}

/** The older reds as one plan field: their names, cut with a count past its bound. */
function carriedNames(reds) {
	const kept = [];
	for (const red of reds) {
		if ([...kept, red].join(', ').length > MAX_CARRIED) break;
		kept.push(red);
	}
	const more = reds.length - kept.length;
	return kept.join(', ') + (more > 0 ? ' and ' + more + ' more' : '');
}

module.exports = { carriedNames, summaryTable };
