// tools/lib/product/deprecations.cjs

/**
 * ==============================================================================
 * MODULE: Deprecation Policy Checker
 * DESCRIPTION:
 * Checks manifest/deprecations.json against the policy of
 * deprecation-policy.md: a public surface of a module (an export
 * of its entry, or a root npm script) warns for at least one major version
 * before it is removed.
 *
 * FEATURES & RATIONALE:
 * 1. Each entry is checked against the tree: while the module's version is
 *    below the entry's `removal`, the surface must still exist and still
 *    warn (a JSDoc @deprecated naming the entry id beside the export, or the
 *    script running deprecated-script.cjs with the id first); a
 *    surface that vanished early is refused, and so is an entry whose
 *    removal version has come while the surface stays (remove it, or move
 *    the removal and say why).
 * 2. `removal` must be a major version (X.0.0) above the major of `since`,
 *    and `since` must not be ahead of the module's version.
 * 3. Pure: check() takes the register and accessors, so the gate proves
 *    every rule on planted entries while the real register is still empty.
 * ==============================================================================
 */

'use strict';

const repoPaths = require('../repo-paths.cjs');

const KINDS = Object.freeze(['export', 'npm-script']);
const SEMVER = /^(\d+)\.(\d+)\.(\d+)$/;
/** What a deprecated npm script runs first, before the entry's id. */
const SCRIPT_WARNING = `node ./${repoPaths.rel('tools', 'dev', 'deprecated-script.cjs')}`;
const FIELDS = Object.freeze(['id', 'module', 'kind', 'name', 'since', 'removal', 'replacement']);

/**
 * Compares two MAJOR.MINOR.PATCH versions.
 * @param {string} a A version.
 * @param {string} b Another version.
 * @returns {number} Negative, zero or positive.
 */
function compare(a, b) {
	const x = SEMVER.exec(a).slice(1).map(Number);
	const y = SEMVER.exec(b).slice(1).map(Number);
	for (const i of x.keys()) if (x[i] !== y[i]) return x[i] - y[i];
	return 0;
}

/**
 * Checks the register.
 * @param {{schema: number, deprecations: object[]}} register The parsed register.
 * @param {{versionOf: (module: string) => string|null,
 *   exportWarns: (module: string, name: string, id: string) => 'warns'|'silent'|'absent',
 *   scriptWarns: (name: string, id: string) => 'warns'|'silent'|'absent'}} tree The tree accessors.
 * @returns {string[]} The problems.
 */
function check(register, tree) {
	if (register.schema !== 1 || !Array.isArray(register.deprecations))
		return ['schema 1 with a deprecations list expected'];
	const problems = [];
	const ids = new Set();
	for (const entry of register.deprecations) {
		const where = `deprecation « ${entry.id} »`;
		const missing = FIELDS.filter(
			(field) => typeof entry[field] !== 'string' || entry[field] === ''
		);
		const unknown = Object.keys(entry).filter((field) => !FIELDS.includes(field));
		if (missing.length || unknown.length) {
			problems.push(
				`${where}: fields ${FIELDS.join(', ')} are required, and only they (missing ${missing.join(', ') || 'none'}, unknown ${unknown.join(', ') || 'none'})`
			);
			continue;
		}
		if (!/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(entry.id) || ids.has(entry.id))
			problems.push(`${where}: the id is kebab-case and unique`);
		ids.add(entry.id);
		if (!KINDS.includes(entry.kind)) problems.push(`${where}: kind is one of ${KINDS.join(', ')}`);
		if (!SEMVER.test(entry.since) || !SEMVER.test(entry.removal)) {
			problems.push(`${where}: since and removal are MAJOR.MINOR.PATCH`);
			continue;
		}
		const [major, minor, patch] = SEMVER.exec(entry.removal).slice(1).map(Number);
		if (minor !== 0 || patch !== 0 || major <= Number(SEMVER.exec(entry.since)[1]))
			problems.push(
				`${where}: removal must be a later major version (X.0.0) than since ${entry.since}, so it warns for a whole major`
			);
		const version = tree.versionOf(entry.module);
		if (version === null || !SEMVER.test(version)) {
			problems.push(`${where}: module « ${entry.module} » has no MAJOR.MINOR.PATCH version`);
			continue;
		}
		if (compare(entry.since, version) > 0)
			problems.push(`${where}: since ${entry.since} is ahead of ${entry.module} ${version}`);
		const state =
			entry.kind === 'export'
				? tree.exportWarns(entry.module, entry.name, entry.id)
				: tree.scriptWarns(entry.name, entry.id);
		const due = compare(version, entry.removal) >= 0;
		if (!due && state === 'absent')
			problems.push(
				`${where}: ${entry.name} was removed before ${entry.removal}; restore it until ${entry.module} reaches that version`
			);
		if (!due && state === 'silent')
			problems.push(
				`${where}: ${entry.name} must warn until its removal (${entry.kind === 'export' ? `a JSDoc @deprecated naming ${entry.id}` : `${SCRIPT_WARNING} ${entry.id} first`})`
			);
		if (due && state !== 'absent')
			problems.push(
				`${where}: ${entry.module} ${version} has reached removal ${entry.removal}; remove ${entry.name} and its entry, or move the removal`
			);
	}
	return problems;
}

module.exports = Object.freeze({ KINDS, SCRIPT_WARNING, check, compare });
