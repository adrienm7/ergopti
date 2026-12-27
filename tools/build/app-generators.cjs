// tools/build/app-generators.cjs

/**
 * ==============================================================================
 * MODULE: Early Application Data Generators
 * DESCRIPTION:
 * The generators that project shared data the application needs where no file can
 * be read, or where a failed read must not change what it does, in the order
 * gen-all.cjs runs them. generators.cjs lists them among the others and describes
 * the format.
 * ==============================================================================
 */

'use strict';

/** @type {{script: string, outputs: string[]}[]} */
const APP_GENERATORS = [
	{
		script: 'codegen/app/codegen-sent-secret-limits.cjs',
		outputs: [
			'{ergoptia.shared}/diagnostics/engine/reports/sent_secret_limits.lua',
			'{ergoptia.windows}/_generated/sent_secret_limits.ahk'
		]
	},
	{
		script: 'codegen/app/codegen-second-launch.cjs',
		outputs: ['{ergoptia.windows}/_generated/second_launch.ahk']
	}
];

module.exports = { APP_GENERATORS };
