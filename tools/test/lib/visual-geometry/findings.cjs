// tools/test/lib/visual-geometry/findings.cjs

/**
 * ==============================================================================
 * MODULE: Visual Geometry Findings
 * DESCRIPTION:
 * Gathers what the renderings found into one row per defect: a panel shifted
 * in three languages and four widths is one thing to fix. A row is named by
 * its screen, its rule and its element, without a size or a text, so it keeps
 * its name from one machine to the next, and lists where it was seen.
 * ==============================================================================
 */

'use strict';

const { compareKnownDebt } = require('../known-debt.cjs');

/** The parts of the site repeated on every page, one screen each. */
const REPEATED = Object.freeze({
	header: 'site header',
	footer: 'site footer',
	settings: 'reading settings',
	ribbon: 'development ribbon'
});

const nameOf = (row) => [row.screen, row.rule, row.element].join(' | ');

/** Collects findings and excuses across renderings. */
function collector() {
	const rows = new Map();
	const excuses = new Map();
	return {
		/**
		 * Adds one rendering's result.
		 * @param {{screen: string, state: string, language: string, view: string}} where
		 * @param {{found: object[], excuses: object[]}} result
		 * @returns {object[]} The rows seen here for the first time.
		 */
		add(where, result) {
			const added = [];
			const seen = [where.state, where.language, where.view].join('/');
			for (const { region, ...finding } of result.found) {
				const row = { screen: REPEATED[region] || where.screen, ...finding };
				const name = nameOf(row);
				if (!rows.has(name)) {
					rows.set(name, { ...row, seen: [] });
					added.push(rows.get(name));
				}
				if (!rows.get(name).seen.includes(seen)) rows.get(name).seen.push(seen);
			}
			for (const { id, used } of result.excuses) {
				const name = where.screen + ' | ' + id;
				excuses.set(name, used || excuses.get(name) === true);
			}
			return added;
		},
		/** Every defect, by screen then rule. */
		rows: () => Array.from(rows.values()).sort((a, b) => nameOf(a).localeCompare(nameOf(b))),
		/** The exceptions written in the source that excused nothing anywhere. */
		staleExcuses: () =>
			Array.from(excuses)
				.filter(([, used]) => !used)
				.map(([name]) => name)
	};
}

/** The list of what is left, by screen: { screen: ["rule | element", …] }. */
function listOf(rows) {
	const list = {};
	for (const row of rows) (list[row.screen] ??= []).push(`${row.rule} | ${row.element}`);
	return list;
}

/**
 * Compares the defects with the committed list of what is left to fix.
 * @param {object[]} rows - The defects found.
 * @param {Object<string, string[]>} left - The committed list.
 * @returns {{added: string[], fixed: string[]}}
 */
function compareWithList(rows, left) {
	const ledger = {};
	for (const [screen, entries] of Object.entries(left))
		for (const entry of entries) ledger[`${screen} | ${entry}`] = 'left to fix';
	return compareKnownDebt(rows.map(nameOf), ledger);
}

module.exports = { REPEATED, collector, compareWithList, listOf, nameOf };
