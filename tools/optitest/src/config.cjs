// src/config.cjs

/**
 * ==============================================================================
 * MODULE: Configuration Of A Repository
 * DESCRIPTION:
 * Reads the one file a repository writes to use the tool: its checks, their groups,
 * the rules no record can give, and the place of the record.
 *
 * FEATURES & RATIONALE:
 * 1. A word it does not know is refused: a misspelled "always" would leave a check out
 *    of every run without a word.
 * 2. Every fault is said at once, with the check it is in.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { NAME } = require('./identity.cjs');

const FILE = `${NAME}.config.cjs`;
// What decides which packages and which runtime every check runs with.
const EVERYWHERE = ['package-lock.json', 'pnpm-lock.yaml', 'yarn.lock', '.node-version', '.nvmrc'];

const isText = (value) => typeof value === 'string' && value !== '';
const isFlag = (value) => typeof value === 'boolean';
const isTexts = (value) => Array.isArray(value) && value.length > 0 && value.every(isText);
const isPattern = (value) => value instanceof RegExp && !value.global && !value.sticky;

// What each part may hold: [whether a value is right, what is right, whether it is needed].
const PARTS = {
	configuration: {
		base: [isText, 'a branch of the remote, such as "origin/main"', true],
		record: [isText, 'the path of a JSON file', true],
		checks: [Array.isArray, 'a list', true],
		durations: [isText, 'the path of a JSON file'],
		groups: [(value) => value?.constructor === Object, 'an object'],
		rules: [Array.isArray, 'a list'],
		everything: [isPattern, 'a regular expression without the g and y flags']
	},
	check: {
		id: [
			(value) => isText(value) && /^[\w.-]+$/.test(value),
			'letters, digits, ".", "_", "-"',
			true
		],
		run: [isTexts, 'a list: a program, then its arguments', true],
		name: [isText, 'a text'],
		group: [isText, 'the name of a group'],
		seconds: [(value) => value > 0, 'a number above zero'],
		always: [isFlag, 'true or false'],
		alone: [isFlag, 'true or false']
	},
	group: { first: [isFlag, 'true or false'] },
	rule: {
		files: [isPattern, 'a regular expression without the g and y flags', true],
		run: [isTexts, 'a list of checks or groups', true],
		why: [isText, 'a text', true]
	}
};

/** A configuration nobody can run with: the command ends with the code of a wrong use. */
class ConfigurationError extends Error {}

/** The faults of one part, each with the place it is in. */
function faultsOf(kind, value, place) {
	if (value === null || typeof value !== 'object') return [`${place} must be an object`];
	const known = PARTS[kind];
	const strange = Object.keys(value)
		.filter((name) => !Object.hasOwn(known, name))
		.map(
			(name) => `${place} has an unknown "${name}"; it may hold ${Object.keys(known).join(', ')}`
		);
	const wrong = Object.entries(known)
		.filter(([name, [isRight, , isNeeded]]) =>
			value[name] === undefined ? isNeeded : !isRight(value[name])
		)
		.map(([name, [, right]]) => `${place}: "${name}" must be ${right}`);
	return [...strange, ...wrong];
}

/** The faults of names that lead nowhere, or to two checks. */
function lostNames({ checks, groups, rules }) {
	const ids = checks.map(({ id }) => id);
	const names = new Set([...ids, ...Object.keys(groups)]);
	return [
		...ids.filter((id, at) => ids.indexOf(id) !== at).map((id) => `two checks are named "${id}"`),
		...ids
			.filter((id) => Object.hasOwn(groups, id))
			.map((id) => `"${id}" names a check and a group`),
		...checks
			.filter(({ group }) => group !== undefined && !Object.hasOwn(groups, group))
			.map(({ id, group }) => `check "${id}" is in "${group}", which is no group`),
		...rules.flatMap(({ run }, at) =>
			run
				.filter((name) => !names.has(name))
				.map((name) => `rule ${at + 1} runs "${name}", which is no check and no group`)
		)
	];
}

/** A check as the runner takes it. */
const checkOf = (
	{ id, run, name = id, group = null, seconds = null, always = false, alone = false },
	at
) => ({
	id,
	ordinal: at + 1,
	name,
	group,
	seconds,
	always,
	exclusive: alone,
	cmd: run[0] === 'node' ? '$NODE_EXECUTABLE' : run[0],
	args: run.slice(1),
	repro: run.join(' ')
});

/**
 * Makes a configuration ready to run, or says all that is wrong with it.
 * @param {object} given What the repository wrote.
 * @returns {{base: string, record: string, durations: string|null, checks: object[], groups: object, rules: object[], isEverywhere: (file: string) => boolean}}
 * @throws {ConfigurationError}
 */
function readConfiguration(given) {
	const refuse = (faults) => {
		if (faults.length > 0)
			throw new ConfigurationError(
				`${FILE} is wrong:\n${faults.map((one) => `  - ${one}`).join('\n')}`
			);
	};
	refuse(faultsOf('configuration', given, 'the configuration'));
	const { base, record, durations = null, checks, groups = {}, rules = [], everything } = given;
	refuse([
		...(checks.length === 0 ? ['the configuration has no check'] : []),
		...checks.flatMap((check, at) => faultsOf('check', check, `check ${check?.id ?? at + 1}`)),
		...Object.entries(groups).flatMap(([name, group]) => faultsOf('group', group, `group ${name}`)),
		...rules.flatMap((rule, at) => faultsOf('rule', rule, `rule ${at + 1}`))
	]);
	refuse(lostNames({ checks, groups, rules }));
	return {
		base,
		record,
		durations,
		groups,
		rules,
		checks: checks.map(checkOf),
		isEverywhere: (file) =>
			file === FILE ||
			EVERYWHERE.includes(path.posix.basename(file)) ||
			everything?.test(file) === true
	};
}

/**
 * Loads the configuration at the root of a repository.
 * @param {string} root Checkout.
 * @returns {ReturnType<typeof readConfiguration>}
 * @throws {ConfigurationError}
 */
function loadConfiguration(root) {
	const file = path.join(root, FILE);
	if (!fs.existsSync(file)) throw new ConfigurationError(`No ${FILE} at ${root}.`);
	return readConfiguration(require(file));
}

module.exports = { ConfigurationError, FILE, loadConfiguration, readConfiguration };
