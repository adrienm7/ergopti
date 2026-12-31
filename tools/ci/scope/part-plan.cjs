// tools/ci/scope/part-plan.cjs

/**
 * ==============================================================================
 * MODULE: CI Part Plan
 * DESCRIPTION:
 * Turns the job ledger and the change impact of each part's own changes into
 * what a narrowed run executes: the Unit rows and the tail of each lane, the
 * lots of Common and its site chain, each with the reason it runs or not.
 *
 * FEATURES & RATIONALE:
 * 1. A part runs whole when a newer run left it red or no recent run proves
 *    it, runs what covers its changes when they reach it, and is left out only
 *    when it is green and nothing since reaches it.
 * 2. A lane whose tail runs keeps one Unit row at least: its later stages admit
 *    a Unit stage that ran.
 * 3. The distribution rows of Linux run the whole suite on another interpreter.
 *    The complete run makes them; a push runs one only while it is red.
 * ==============================================================================
 */

'use strict';

const UnitScope = require('./unit-scope.cjs');
const CommonScope = require('./common-scope.cjs');
const { lotScope } = require('./common-lots.cjs');

const LANE_TITLES = Object.freeze({ windows: 'Windows', macos: 'macOS', linux: 'Linux' });
const VERDICT_JOB = 'Verdict (All mandatory results)';
// The visible stages after a lane's or Common's Unit rows.
const TAIL_STAGES = ' / (?:Integration tests|E2E tests|Build|Install and launch)';
const SITE_STAGES = /^Common \/ (?:E2E tests|Build|Install and launch)/;
/** The job whose success proves a run's whole site chain green. */
const SITE_BASELINE_JOB = 'Common / Install and launch (Site accessibility judge)';
/** The job that builds and tests the Android app (ci.yml). */
const ANDROID_JOB = 'Android';
/** The job that tests the iOS keyboard without a screen (ci.yml). */
const IOS_JOB = 'iOS';
// The row a lane keeps when only its tail runs: the source-reading tests.
const GATE_ROW = 'meta';

/**
 * The parts of a dev run the planner decides apart, each with the job that
 * proves it and the jobs whose failure makes it red.
 * @param {object[]} lots lotsOf.
 * @returns {Record<string, {proof: string, red: (name: string) => boolean}>}
 */
function runParts(lots) {
	const parts = {};
	const exact = (name) => ({ proof: name, red: (candidate) => candidate === name });
	for (const lane of Object.keys(LANE_TITLES)) {
		const title = LANE_TITLES[lane];
		for (const row of UnitScope.everyRow(lane))
			parts[lane + ':' + row] = exact(title + ' / Unit tests (' + row + ')');
		const stages = new RegExp('^' + title + TAIL_STAGES);
		parts[lane] = { proof: title + ' / ' + VERDICT_JOB, red: (name) => stages.test(name) };
	}
	for (const lot of lots) parts['common:' + lot.feature] = exact(lot.job);
	parts.android = exact(ANDROID_JOB);
	parts.ios = exact(IOS_JOB);
	parts.site = { proof: SITE_BASELINE_JOB, red: (name) => SITE_STAGES.test(name) };
	return parts;
}

/** The short commit a reason names. */
const short = (sha) => sha.slice(0, 12);

/**
 * Decides one part from its ledger entry.
 * @param {{base: string|null, red: object|null}} entry
 * @param {(base: string) => object|null} planOf The plan of the changes since a
 *   base, or null when HEAD does not descend from it.
 * @returns {{whole: boolean, reason: string, plan: object|null}} plan null when
 *   the part runs whole or nothing changed since its proof.
 */
function standing(entry, planOf) {
	if (entry.red !== null)
		return {
			whole: true,
			plan: null,
			reason:
				'red since run ' + entry.red.run + ' (' + entry.red.job + ': ' + entry.red.conclusion + ')'
		};
	if (entry.base === null)
		return { whole: true, plan: null, reason: 'no recent dev run proves it green' };
	const plan = planOf(entry.base);
	if (plan === null)
		return { whole: true, plan: null, reason: 'HEAD does not descend from ' + short(entry.base) };
	if (plan.files.length === 0)
		return { whole: false, plan: null, reason: 'no change since ' + short(entry.base) };
	return { whole: false, plan, reason: plan.files.length + ' file(s) since ' + short(entry.base) };
}

/**
 * Decides the Unit rows of one lane, each from its own proof.
 * @param {string} lane
 * @param {object} io See planLane.
 * @param {(part: string, reason: string) => void} because Records a reason.
 * @returns {{whole: string[], scoped: string[], files: string[], reds: string[]}}
 */
function planRows(lane, { rowEntry, planOf, unitScope }, because) {
	const distros = new Set(UnitScope.distroRows(lane));
	const result = { whole: [], scoped: [], files: [], reds: [] };
	const scopes = new Map();
	const scopeAt = (base, plan) => {
		if (!scopes.has(base)) scopes.set(base, unitScope(lane, plan, base));
		return scopes.get(base);
	};
	for (const row of UnitScope.everyRow(lane)) {
		const entry = rowEntry(row);
		const state = standing(entry, planOf);
		if (entry.red !== null) result.reds.push(entry.red.job);
		if (state.whole) {
			result.whole.push(row);
			because(row, state.reason);
		}
		if (state.plan === null || distros.has(row) || !state.plan.lanes[lane]) continue;
		const { mode, reason, rows, files } = scopeAt(entry.base, state.plan);
		const full = mode === UnitScope.FULL;
		if (!full && !rows.includes(row)) continue;
		result[full ? 'whole' : 'scoped'].push(row);
		// The files of a row proven at another commit are not this one's to run.
		if (!full) result.files.push(...UnitScope.filesOfRow(lane, row, files));
		because(row, (full ? reason : state.plan.reasons[lane]) + ' — ' + state.reason);
	}
	return result;
}

/**
 * Plans one native lane.
 * @param {string} lane
 * @param {object} io
 * @param {(row: string) => object} io.rowEntry Ledger entry of a Unit row.
 * @param {object} io.tailEntry Ledger entry of the lane's tail.
 * @param {(base: string) => object|null} io.planOf
 * @param {(lane: string, plan: object, base: string) => object} io.unitScope
 * @returns {{runs: boolean, tail: boolean, scope: object, reason: string, reds: string[]}}
 */
function planLane(lane, io) {
	// Rows by reason: most rows of a lane run for the same one.
	const reasons = new Map();
	const because = (part, reason) => reasons.set(reason, [...(reasons.get(reason) || []), part]);
	const { whole, scoped, files, reds } = planRows(lane, io, because);
	const state = standing(io.tailEntry, io.planOf);
	if (io.tailEntry.red !== null) reds.push(io.tailEntry.red.job);
	const reaching = state.plan?.tail[lane] || '';
	const tail = state.whole || reaching !== '';
	if (tail) because('later stages', (state.whole ? '' : reaching + ' — ') + state.reason);
	if (tail && whole.length + scoped.length === 0) whole.push(GATE_ROW);
	const runs = whole.length + scoped.length > 0;
	return {
		runs,
		tail,
		scope: UnitScope.composed(lane, whole, scoped, [...new Set(files)].sort()),
		reason: runs
			? [...reasons].map(([why, parts]) => parts.join(', ') + ': ' + why).join('; ')
			: 'not affected (' + state.reason + ')',
		reds
	};
}

/**
 * Plans the lots of Common.
 * @param {object[]} lots CommonScope.lotsOf.
 * @param {object} io
 * @param {(feature: string) => object} io.lotEntry Ledger entry of a lot.
 * @param {(base: string) => object|null} io.planOf
 * @param {(plan: object, base: string) => Set<string>} io.checksOf Selected check ids.
 * @returns {{scope: object, reasons: string[], left: string[], reds: string[]}} left:
 *   the lots no change reaches.
 */
function planCommon(lots, { lotEntry, planOf, checksOf }) {
	const decided = {};
	const reasons = [];
	const reds = [];
	const selections = new Map();
	for (const lot of lots) {
		const entry = lotEntry(lot.feature);
		const state = standing(entry, planOf);
		if (entry.red !== null) reds.push(entry.red.job);
		let scope = state.whole ? CommonScope.FULL : [];
		if (state.plan !== null) {
			if (!selections.has(entry.base)) selections.set(entry.base, checksOf(state.plan, entry.base));
			scope = lotScope(lot, state.plan, selections.get(entry.base));
		}
		decided[lot.feature] = scope;
		if (scope === CommonScope.FULL) reasons.push(lot.lot + ': whole, ' + state.reason);
		else if (scope.length > 0)
			reasons.push(lot.lot + ': ' + scope.length + ' check(s), ' + state.reason);
	}
	const scope = CommonScope.scopeOf(decided);
	const left = lots.filter(({ feature }) => !CommonScope.decisionOf(scope, feature).run);
	return { scope, reasons, left: left.map(({ lot }) => lot), reds };
}

/**
 * Whether a plan runs one part of runParts.
 * @param {string} part
 * @param {{lanes: object, site: object, android: object, ios: object, common: object}} plan
 * @returns {boolean}
 */
function partRuns(part, plan) {
	const [owner, name] = part.split(':');
	if (owner === 'common') return CommonScope.decisionOf(plan.common.scope, name).run;
	if (!Object.hasOwn(LANE_TITLES, owner)) return plan[owner].runs;
	const lane = plan.lanes[owner];
	return name === undefined ? lane.tail : lane.runs && lane.scope.rows.includes(name);
}

module.exports = {
	ANDROID_JOB,
	IOS_JOB,
	LANE_TITLES,
	SITE_BASELINE_JOB,
	runParts,
	standing,
	planLane,
	planCommon,
	partRuns
};
