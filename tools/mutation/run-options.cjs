// tools/mutation/run-options.cjs

/**
 * ==============================================================================
 * MODULE: Options Of A Mutation Run
 * DESCRIPTION:
 * Reads the command line of run.cjs, whose header says what each option does. One
 * that is unknown, incomplete or no whole number above zero stops the run: a
 * silent mistake would cost hours of measure.
 * ==============================================================================
 */

'use strict';

const os = require('node:os');

const FLAGS = [
	'--list',
	'--quick',
	'--check-equivalents',
	'--rejudge-unnamed',
	'--rejudge-survivors',
	'--prove-kept'
];

/** Parses the command line. */
function parseArguments(argv) {
	const options = { workers: os.availableParallelism(), config: null };
	for (const argument of argv) {
		const [name, value] = argument.split(/=(.*)/s);
		if (!argument.startsWith('--') && !options.config) options.config = argument;
		else if (['--file', '--report', '--rejudge-doubtful'].includes(name) && value)
			options[name.slice(2)] = value;
		else if (
			['--sample', '--workers', '--budget', '--mutant-budget', '--check-ceiling'].includes(name) &&
			/^[1-9]\d*$/.test(value)
		)
			options[name.slice(2)] = Number(value);
		else if (name === '--shard' && /^[1-9]\d*\/[1-9]\d*$/.test(value))
			options.shard = value.split('/').map(Number);
		else if (FLAGS.includes(argument)) options[argument.slice(2)] = true;
		else throw new Error(`unknown or incomplete option ${argument}`);
	}
	if (!options.config) throw new Error('name a <name>.mutation.json file');
	return options;
}

module.exports = { parseArguments };
