// tools/build/dictionary-generators.cjs

/**
 * ==============================================================================
 * MODULE: Dictionary Generators
 * DESCRIPTION:
 * The generators that project the shared sources of the dictionary package to
 * the drivers, in the order gen-all.cjs runs them. generators.cjs lists them
 * among the others and describes the format.
 * ==============================================================================
 */

'use strict';

/** @type {{script: string, outputs: string[]}[]} */
const DICTIONARY_GENERATORS = [
	{
		script: 'codegen/dictionary/codegen-learned.cjs',
		outputs: [
			'{dictionary.package}/_generated/windows/engine/learned.ahk',
			'{dictionary.package}/_generated/windows/engine/learned_addresses.ahk',
			'{dictionary.package}/_generated/android/engine/LearnedAddresses.java',
			'{dictionary.package}/_generated/android/engine/LearnedCore.java'
		]
	}
];

module.exports = { DICTIONARY_GENERATORS };
