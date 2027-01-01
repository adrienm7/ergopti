// tools/build/hotstring-generators.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Engine Generator Entries
 * DESCRIPTION:
 * The part of the generator registry that projects the hotstring catalogue's JSON
 * files into native tables: the engines read them on a keystroke or before the
 * files are at hand; then the learning core of the dictionary, which they read at
 * the same moment. generators.cjs splices this list into the registry at the
 * place its order asks for; every consumer reads the registry, never this file.
 * ==============================================================================
 */

'use strict';

/**
 * The entries, in the order they run; their shape is the registry's.
 * @type {{script: string, outputs: string[]}[]}
 */
const HOTSTRING_GENERATORS = [
	{
		script: 'codegen/hotstrings/codegen-personal-file-descriptors.cjs',
		outputs: [
			'{hotstrings}/_generated/engine/catalogue/personal_files.lua',
			'{ergoptia.windows}/_generated/personal_file_descriptors.ahk'
		]
	},
	{
		script: 'codegen/hotstrings/codegen-personal-info-defaults.cjs',
		outputs: [
			'{hotstrings}/_generated/engine/personal_info/defaults.lua',
			'{ergoptia.windows}/_generated/personal_info_defaults.ahk'
		]
	},
	{
		script: 'codegen/hotstrings/codegen-insertion-policy.cjs',
		outputs: [
			'{hotstrings}/_generated/engine/matcher/insertion_policy_data.lua',
			'{ergoptia.windows}/_generated/insertion_policy_data.ahk'
		]
	},
	{
		script: 'codegen/hotstrings/codegen-function-words.cjs',
		outputs: [
			'{hotstrings}/_generated/engine/matcher/function_words_data.lua',
			'{ergoptia.windows}/_generated/function_words_data.ahk'
		]
	},
	// Sums drawn from a fixed seed with an exact calculator's results, which every port replays.
	{
		script: 'codegen/hotstrings/codegen-typed-sums.cjs',
		outputs: ['{hotstrings}/tests/common/unit/_generated/typed_sum_random.cases.json']
	},
	// Questions about units drawn the same way, each in every order of its parts.
	{
		script: 'codegen/hotstrings/codegen-quick-answers.cjs',
		outputs: ['{hotstrings}/tests/common/unit/_generated/quick_answers_random.cases.json']
	},
	// The hours of one city asked in another, in every order too.
	{
		script: 'codegen/hotstrings/codegen-quick-times.cjs',
		outputs: ['{hotstrings}/tests/common/unit/_generated/quick_times_random.cases.json']
	},
	{
		script: 'codegen/hotstrings/codegen-quick-date-cases.cjs',
		outputs: ['{hotstrings}/tests/common/unit/_generated/quick_dates_random.cases.json']
	},
	{
		script: 'codegen/hotstrings/codegen-quick-number-cases.cjs',
		outputs: ['{hotstrings}/tests/common/unit/_generated/quick_numbers_random.cases.json']
	},
	// The words the user types, learned by the engine of the dictionary package.
	{
		script: 'codegen/dictionary/codegen-learned.cjs',
		outputs: [
			'{dictionary.package}/_generated/windows/engine/learned.ahk',
			'{dictionary.package}/_generated/windows/engine/learned_addresses.ahk',
			'{dictionary.package}/_generated/windows/engine/system_languages.ahk',
			'{dictionary.package}/_generated/windows/engine/learned_share.ahk',
			'{dictionary.package}/_generated/windows/engine/written.ahk',
			'{dictionary.package}/_generated/android/engine/LearnedAddresses.java',
			'{dictionary.package}/_generated/android/engine/LearnedCore.java',
			'{dictionary.package}/_generated/android/engine/LearnedShare.java'
		]
	},
	// The Unicode classes the word engine of the computers reads a text by.
	{
		script: 'codegen/dictionary/codegen-word-unicode.cjs',
		outputs: ['{dictionary.package}/_generated/common/engine/words/data/unicode_classes.lua']
	},
	// The size and SHA-256 of the word files every release publishes, which the computers download.
	{
		script: 'codegen/dictionary/codegen-word-downloads.cjs',
		outputs: ['{dictionary.package}/_generated/common/data/word_downloads.json']
	},
	// Where each letter of a computer layout sits, for the corrections a key beside explains.
	{
		script: 'codegen/dictionary/codegen-word-keyboards.cjs',
		outputs: ['{dictionary.package}/_generated/common/data/word_keyboards.json']
	},
	// The words that nothing writes when the user hides the coarse ones, by language.
	{
		script: 'codegen/dictionary/codegen-coarse-words.cjs',
		outputs: ['{dictionary.package}/_generated/common/data/coarse_words.json']
	}
];

module.exports = { HOTSTRING_GENERATORS };
