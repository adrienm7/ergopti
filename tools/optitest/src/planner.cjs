// src/planner.cjs

/**
 * ==============================================================================
 * MODULE: Checks Of A Change
 * DESCRIPTION:
 * Says which checks a list of changed files must run, each with its reason, and which
 * ones nobody can judge because their record is missing or old.
 *
 * FEATURES & RATIONALE:
 * 1. A check whose record is missing or old and that nothing else selects is named: it
 *    is never left out in silence.
 * 2. Too many rather than too few: the record, the check's own scripts, a path its
 *    source writes, and the rules of the repository each select on their own.
 * ==============================================================================
 */

'use strict';

const { createSelection, isValid } = require('./selection.cjs');

/**
 * Prepares the planner of a repository.
 * @param {object} configuration readConfiguration's.
 * @param {{checks: object, known: string[]}} record What each check was seen reading.
 * @param {{root: string, sourcesOf: (check: object) => {file: string, source: string, depth: number}[]}} repository
 * @returns {{plan: (files: string[]) => {selected: Map<string, string>, unjudged: string[]}, selects: (check: object, file: string) => boolean}}
 */
function createPlanner({ checks, rules, isEverywhere }, record, { root, sourcesOf }) {
	const repository = { root, expand: (entry) => entry };
	const reading = createSelection(record, repository);
	const ownReason = (check, files) => {
		const sources = sourcesOf(check);
		const own = files.find((file) => sources.some((source) => source.file === file));
		if (own) return `runs ${own}`;
		const named = files.find((file) => sources.some(({ source }) => source.includes(file)));
		return named && `names ${named}`;
	};
	const ruleReason = ({ id, group }, files) =>
		rules.find(
			({ run, files: pattern }) =>
				(run.includes(id) || run.includes(group)) && files.some((file) => pattern.test(file))
		)?.why;
	const reasonOf = (check, files) => {
		if (check.always) return 'runs for every change';
		return ownReason(check, files) ?? ruleReason(check, files);
	};
	return {
		plan(files) {
			const everywhere = files.find(isEverywhere);
			if (everywhere !== undefined)
				return {
					selected: new Map(checks.map(({ id }) => [id, `every check depends on ${everywhere}`])),
					unjudged: []
				};
			const read = new Set(reading(checks, files, sourcesOf));
			const selected = new Map();
			const unjudged = [];
			for (const check of checks) {
				const reason =
					reasonOf(check, files) ?? (read.has(check.id) ? 'reads a changed file' : undefined);
				if (reason) selected.set(check.id, reason);
				else if (
					files.length > 0 &&
					!isValid(record.checks[check.id], sourcesOf(check), repository)
				)
					unjudged.push(check.id);
			}
			return { selected, unjudged };
		},
		selects: (check, file) =>
			isEverywhere(file) ||
			reasonOf(check, [file]) !== undefined ||
			reading([check], [file], sourcesOf).length > 0
	};
}

module.exports = { createPlanner };
