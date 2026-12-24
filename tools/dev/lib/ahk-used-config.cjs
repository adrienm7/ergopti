// tools/dev/lib/ahk-used-config.cjs

/**
 * ==============================================================================
 * MODULE: Configuration Of A Used Windows Driver
 * DESCRIPTION:
 * What the benchmarks boot the driver on: the shipped configuration with every
 * hotstring family and the metrics on, and three personal hotstring files. The
 * shipped one alone leaves almost everything off, so it measures an idle driver.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const ConfigKeys = require('../../lib/_generated/config_keys.cjs');
const { realisticPersonalHotstrings } = require('../../test/lib/ahk-startup-fixture.cjs');

const CATEGORIES = ConfigKeys.KEY.CATEGORY_ENABLED;
const USED_SECTIONS = new RegExp(`^(${CATEGORIES}|hotstrings|metrics)(\\.|$)`);
const PERSONAL_FILES = 3;

/**
 * The shipped configuration with every switch a keystroke crosses turned on.
 * @param {string} template The text of _generated/config_template.toml.
 * @returns {string}
 */
function usedConfiguration(template) {
	let section = '';
	return template
		.replace(/^\uFEFF/, '')
		.split('\n')
		.map((line) => {
			const header = /^\[([^\]]+)\]/.exec(line);
			if (header) section = header[1];
			const isSwitch = section === CATEGORIES ? /^\w+ = false/ : /^(enabled|\w+_enabled) = false/;
			return USED_SECTIONS.test(section) && isSwitch.test(line)
				? line.replace('= false', '= true')
				: line;
		})
		.join('\n');
}

/**
 * Writes the whole configuration folder of a used driver.
 * @param {string} folder The folder to create.
 * @param {string} windows The driver whose template it starts from.
 */
function writeUsedConfiguration(folder, windows) {
	const template = path.join(windows, '_generated', 'config_template.toml');
	fs.mkdirSync(path.join(folder, 'autohotkey'), { recursive: true });
	fs.writeFileSync(
		path.join(folder, 'autohotkey', 'config.toml'),
		usedConfiguration(fs.readFileSync(template, 'utf8'))
	);
	fs.mkdirSync(path.join(folder, 'hotstrings'));
	for (let file = 1; file <= PERSONAL_FILES; file++)
		fs.writeFileSync(
			path.join(folder, 'hotstrings', `personal_${file}.toml`),
			realisticPersonalHotstrings(file)
		);
}

module.exports = { usedConfiguration, writeUsedConfiguration };
