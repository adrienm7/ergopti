#!/usr/bin/env node
// src/cli.cjs

/**
 * ==============================================================================
 * MODULE: Commands
 * DESCRIPTION:
 * What a person, a hook or a CI job types.
 *
 * FEATURES & RATIONALE:
 * 1. Three endings: 0 nothing is wrong, 1 a check this change made red, 2 the tool
 *    cannot answer (a wrong configuration, an unknown word, a check with no valid
 *    record). A caller never takes a question for an answer.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { runChange } = require('./change_run.cjs');
const { ConfigurationError } = require('./config.cjs');
const { NAME } = require('./identity.cjs');
const { durationsIn, durationsText, lotsOf } = require('./durations.cjs');
const { recordChecks } = require('./recorder.cjs');
const { openSession } = require('./session.cjs');

const GREEN = 0;
const RED = 1;
const WRONG = 2;
const USAGE = [
	`Usage: ${NAME} <command>`,
	'  plan   [--base=<branch>] [--all]            say which checks the change needs, and why',
	'  run    [--base=<branch>] [--all] [--fresh]  run them, but for what already passed',
	'         [--lot=<n>/<count>] [--journals=<folder>]',
	'  lots   --count=<count> [--base=<branch>] [--all]',
	'                                              share them between machines, as JSON',
	'  record [--all] [<check> ...]                observe the checks whose record is old',
	'  durations <folder> ...                      keep how long the checks of these journals took'
].join('\n');
const OPTIONS = {
	plan: ['base', 'all'],
	run: ['base', 'all', 'fresh', 'lot', 'journals'],
	lots: ['base', 'all', 'count'],
	record: ['all'],
	durations: []
};
const VALUED = ['base', 'lot', 'journals', 'count'];
// The commands that take names after their options.
const NAMING = ['record', 'durations'];
const MOST_LOTS = 256;

/** Reads the words of a command. */
function readWords([command, ...words]) {
	if (!Object.hasOwn(OPTIONS, command)) throw new ConfigurationError(USAGE);
	const options = {};
	const ids = [];
	for (const word of words) {
		const [, name, value] = /^--(\w+)(?:=(.+))?$/.exec(word) ?? [];
		if (name === undefined && NAMING.includes(command) && !word.startsWith('-')) ids.push(word);
		else if (OPTIONS[command].includes(name) && VALUED.includes(name) === (value !== undefined))
			options[name] = value ?? true;
		else throw new ConfigurationError(`${command} does not take "${word}".\n${USAGE}`);
	}
	return { command, options, ids };
}

/** The checks of a change, all of them with `all`; one nobody can judge stops here. */
function planned(session, { all = false }) {
	const change = session.change();
	const { selected, unjudged } = session.planner.plan(change.files);
	if (all)
		return {
			change,
			selected: new Map(session.configuration.checks.map(({ id }) => [id, 'all were asked for']))
		};
	if (unjudged.length > 0)
		throw new ConfigurationError(
			`No valid record says what these checks read: ${unjudged.join(', ')}. Run: ${NAME} record`
		);
	return { change, selected };
}

/** A number between one and a limit. */
function countOf(text, name, limit) {
	const count = Number(text);
	if (!/^\d+$/.test(text) || count < 1 || count > limit)
		throw new ConfigurationError(`--${name} must be between 1 and ${limit}.`);
	return count;
}

/** The checks of one lot, all of them without one. */
function ofLot(session, selected, lot) {
	const ids = new Set(selected.keys());
	if (lot === undefined) return ids;
	const [number, count, more] = lot.split('/');
	if (more !== undefined || count === undefined)
		throw new ConfigurationError('--lot must be a number and a count, such as 1/4.');
	const lots = lotsOf(chosen(session, selected), countOf(count, 'lot', MOST_LOTS));
	return new Set(lots[countOf(number, 'lot', lots.length) - 1].ids);
}

/** The checks that were selected. */
const chosen = ({ configuration }, selected) =>
	configuration.checks.filter(({ id }) => selected.has(id));

const COMMANDS = {
	plan(session, { options, say }) {
		const { change, selected } = planned(session, options);
		say(`${change.files.length} changed file(s), ${selected.size} check(s) to run.`);
		for (const [id, reason] of selected) say(`  ${id}: ${reason}`);
		return GREEN;
	},
	async run(session, { options, say }) {
		const { change, selected } = planned(session, options);
		const ids = ofLot(session, selected, options.lot);
		const share = options.lot === undefined ? '' : `, ${ids.size} in lot ${options.lot}`;
		say(`${change.files.length} changed file(s), ${selected.size} check(s) needed${share}.`);
		const { fresh: isFresh = false } = options;
		const journals = options.journals && path.resolve(session.root, options.journals);
		return (await runChange(session, change, ids, { isFresh, journals, say })) ? GREEN : RED;
	},
	lots(session, { options, say }) {
		if (options.count === undefined) throw new ConfigurationError(`lots needs --count.\n${USAGE}`);
		const count = countOf(options.count, 'count', MOST_LOTS);
		const { selected } = planned(session, options);
		// A machine with nothing to run is one too many.
		const lots = lotsOf(chosen(session, selected), count).filter(({ ids }) => ids.length > 0);
		say(JSON.stringify(lots.map((lot, at) => ({ lot: `${at + 1}/${count}`, ...lot }))));
		return GREEN;
	},
	durations({ root, configuration, durations }, { ids: folders, say }) {
		const known = new Set(configuration.checks.map(({ id }) => id));
		if (configuration.durations === null)
			throw new ConfigurationError('The configuration names no file of "durations".');
		if (folders.length === 0) throw new ConfigurationError(`durations needs a folder.\n${USAGE}`);
		const lost = folders.filter((folder) => !fs.existsSync(path.resolve(root, folder)));
		if (lost.length > 0) throw new ConfigurationError(`No folder ${lost.join(', ')}.`);
		const found = durationsIn(folders.map((folder) => path.resolve(root, folder)));
		const all = Object.entries({ ...durations, ...found }).filter(([id]) => known.has(id));
		const file = path.join(root, configuration.durations);
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, durationsText(Object.fromEntries(all)));
		say(
			`${Object.keys(found).length} check(s) timed, ${all.length} kept in ${configuration.durations}.`
		);
		return GREEN;
	},
	async record(session, { options, ids, say }) {
		const known = session.configuration.checks.map(({ id }) => id);
		const strange = ids.filter((id) => !known.includes(id));
		if (strange.length > 0)
			throw new ConfigurationError(`No check is named ${strange.join(', ')}.`);
		const red = await recordChecks(session, { ids, all: options.all, say });
		if (red.length === 0) return GREEN;
		say(`These did not pass, and nothing is kept for them: ${red.join(', ')}.`);
		return RED;
	}
};

/**
 * Runs one command.
 * @param {string[]} words What was typed after the name of the tool.
 * @param {{root?: string, say?: (line: string) => void, warn?: (line: string) => void}} [seams]
 * @returns {Promise<number>} The code to end with.
 */
async function main(words, { root = process.cwd(), say = console.log, warn = console.error } = {}) {
	try {
		const { command, options, ids } = readWords(words);
		return await COMMANDS[command](openSession(root, options.base), { options, ids, say });
	} catch (error) {
		warn(error instanceof ConfigurationError ? error.message : error.stack);
		return WRONG;
	}
}

if (require.main === module)
	main(process.argv.slice(2)).then((code) => {
		process.exitCode = code;
	});

module.exports = { main };
