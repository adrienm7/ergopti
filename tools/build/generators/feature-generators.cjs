// tools/build/generators/feature-generators.cjs

/**
 * ==============================================================================
 * MODULE: Feature Generators
 * DESCRIPTION:
 * The generators that say what the app does: the content of the site, then the
 * features each module describes, in the order gen-all.cjs runs them.
 * generators.cjs lists them among the others and describes the format.
 * ==============================================================================
 */

'use strict';

const { outputPaths } = require('../../lib/features/user-feature-outputs.cjs');

/** @type {{script: string, outputs: string[], precommitInputs?: string[]}[]} */
const FEATURE_GENERATORS = [
	{
		// What the phone keyboards are tuned by and the texts they show, as constants of Swift.
		script: 'codegen/touch-keyboard/codegen-phone-constants-swift.cjs',
		outputs: [
			'{ergoptia.ios}/src/core/_generated/Texts.swift',
			'{ergoptia.ios}/src/core/_generated/Tuning.swift',
			'{dictionary.package}/_generated/android/engine/Limits.java',
			'{dictionary.package}/src/ios/engine/_generated/Limits.swift'
		]
	},
	{
		// Reads the action inventory above, the hotstring catalogue and the
		// analyzer library, so it runs after their generators.
		script: 'codegen/site/codegen-site-content.cjs',
		outputs: ['{site}/content/data/_generated/site_content.json']
	},
	{
		// Reads the settings, the actions, the hotstring families and the phones' settings, so
		// it runs after their generators: a new one without its feature stops the commit here.
		script: 'codegen/site/codegen-user-features.cjs',
		precommitInputs: [
			'manifest/',
			'{packages}/',
			'{ergoptia.shared}/',
			'{ergoptia}/user-features.json',
			'{lab}/user-features.json',
			'{ergotype}/user-features.json',
			'{ergoptia.android}/data/release.json',
			'{ergoptia.ios}/data/settings.toml',
			'{site_img}/phone/',
			'{tools.lib}/features/',
			'{tools}/codegen/site/codegen-user-features.cjs'
		],
		outputs: outputPaths()
	},
	{
		// The table of features between two marks of these pages, whose links follow the
		// documentation written above.
		script: 'codegen/site/codegen-user-feature-lists.cjs',
		outputs: ['{ergoptia}/README.md', '{docs}/gallery.md']
	},
	{
		script: 'codegen/backup/codegen-backup-file.cjs',
		outputs: [
			'{backup.package}/_generated/backup_data.lua',
			'{ergoptia.windows}/_generated/backup_file.ahk'
		]
	}
];

module.exports = { FEATURE_GENERATORS };
