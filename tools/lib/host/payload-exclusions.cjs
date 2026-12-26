// tools/lib/host/payload-exclusions.cjs

/**
 * ==============================================================================
 * MODULE: Payload Exclusion Groups
 * DESCRIPTION:
 * Validates and applies the named exclusion groups of a package manifest: the
 * files a package leaves out, each group with the reason no runtime path reads
 * it. Shared by the macOS payload (macos-bundle-payload.cjs) and the Linux tree
 * copier (copy-tracked-tree.cjs).
 *
 * FEATURES & RATIONALE:
 * 1. Same glob rules everywhere, those of the literal ratchet: `**` spans
 *    directories, `*` and `?` stay inside one path segment.
 * 2. A stale rule fails: a pattern matching no tracked file, or an exception
 *    keeping none, stops the build. The Linux builder excluded a root folder
 *    `corpus` that had moved below `tests/`, so every Linux package shipped the
 *    test corpora and nothing said so.
 * ==============================================================================
 */

'use strict';

const { globToRegExp } = require('../quality/literal-ratchet.cjs');

// Keys one exclusion group may carry; anything else is a typo that would be ignored
const EXCLUDE_KEYS = new Set(['group', 'reason', 'patterns', 'except']);

/**
 * Whether a value is an array with something in it.
 * @param {unknown} value Parsed JSON.
 * @return {boolean}
 */
function filled(value) {
	return Array.isArray(value) && value.length > 0;
}

/**
 * Compiles one pattern of a group.
 * @param {string} pattern Glob relative to the payload root.
 * @param {string} label Location used in the error message.
 * @return {{pattern: string, regex: RegExp}}
 */
function compilePattern(pattern, label) {
	if (typeof pattern !== 'string' || pattern === '' || pattern.startsWith('/')) {
		throw new Error(`${label} has an invalid pattern: ${JSON.stringify(pattern)}`);
	}
	return { pattern, regex: globToRegExp(pattern) };
}

/**
 * Validates one exclusion group.
 * @param {object} group Parsed group.
 * @param {string} label Location used in the error message.
 */
function requireGroup(group, label) {
	if (!group || typeof group !== 'object' || Array.isArray(group)) {
		throw new Error(`${label} must be an object`);
	}
	const unknown = Object.keys(group).find((key) => !EXCLUDE_KEYS.has(key));
	if (unknown !== undefined) throw new Error(`${label} has an unknown key: ${unknown}`);
	if (typeof group.group !== 'string' || !/^[a-z][a-z-]*$/.test(group.group)) {
		throw new Error(`${label}.group must be a lowercase kebab-case name`);
	}
	if (typeof group.reason !== 'string' || group.reason === '') {
		throw new Error(`${label}.reason must say why the runtime never reads the group`);
	}
	if (!filled(group.patterns)) throw new Error(`${label}.patterns must be a non-empty array`);
	if (group.except !== undefined && !filled(group.except)) {
		throw new Error(`${label}.except must be a non-empty array when present`);
	}
}

/**
 * Validates exclusion groups in place and compiles their patterns.
 * @param {object[]} groups Parsed groups of a manifest.
 * @return {object[]} The same groups, each with `matchers` and `exceptMatchers`.
 */
function compileExclusionGroups(groups) {
	if (!filled(groups)) throw new Error('manifest.exclude must be a non-empty array');
	const names = new Set();
	groups.forEach((group, index) => {
		const label = `manifest.exclude[${index}]`;
		requireGroup(group, label);
		if (names.has(group.group)) throw new Error(`${label}.group is duplicated: ${group.group}`);
		names.add(group.group);
		group.matchers = group.patterns.map((pattern) => compilePattern(pattern, label));
		group.exceptMatchers = (group.except || []).map((pattern) => compilePattern(pattern, label));
	});
	return groups;
}

/**
 * Returns the exclusion group a staged target falls into, if any. A group's
 * `except` patterns keep a file that group would drop (a license notice among
 * the documentation), never one another group drops.
 * @param {object[]} groups Compiled groups.
 * @param {string} target Path relative to the payload root.
 * @return {{group: string, pattern: string}|null}
 */
function exclusionFor(groups, target) {
	for (const group of groups) {
		const matcher = group.matchers.find((candidate) => candidate.regex.test(target));
		if (!matcher) continue;
		if (group.exceptMatchers.some((candidate) => candidate.regex.test(target))) continue;
		return { group: group.group, pattern: matcher.pattern };
	}
	return null;
}

/**
 * Refuses a rule that no longer describes the tree it was written for.
 * @param {object[]} groups Compiled groups.
 * @param {Set<string>} patternHits Patterns that left out at least one file.
 * @param {string[]} staged Targets the payload keeps.
 */
function requireLiveExclusions(groups, patternHits, staged) {
	for (const group of groups) {
		for (const matcher of group.matchers) {
			if (!patternHits.has(matcher.pattern)) {
				throw new Error(
					`exclusion ${group.group}: pattern ${matcher.pattern} matches no tracked file`
				);
			}
		}
		for (const exception of group.exceptMatchers) {
			const kept = staged.some(
				(target) =>
					exception.regex.test(target) &&
					group.matchers.some((matcher) => matcher.regex.test(target))
			);
			if (!kept) {
				throw new Error(
					`exclusion ${group.group}: exception ${exception.pattern} keeps no staged file`
				);
			}
		}
	}
}

module.exports = {
	globToRegExp,
	compileExclusionGroups,
	exclusionFor,
	requireLiveExclusions
};
