// tools/dev/lib/ahk-used-config.cjs

/**
 * ==============================================================================
 * MODULE: Configuration Of A Used Windows Driver
 * DESCRIPTION:
 * What the benchmarks boot the driver on: the shipped configuration with every
 * hotstring family, the French packs and the metrics on, and three personal
 * hotstring files. The shipped one alone leaves almost everything off, so it
 * measures an idle driver.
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
/** The language whose packs a used driver has on: with them, most of its hotstrings. */
const LANGUAGE = 'french';
const PACK_SECTION = new RegExp(`^\\[hotstrings\\.(${LANGUAGE}_\\w+)\\.`, 'gm');

/**
 * The gates of the language's packs. The template names each pack by its sections
 * but leaves its gate out, which means off.
 * @param {string} template The text of the template.
 * @returns {string[]} One line per pack.
 */
function packGates(template) {
	const packs = new Set([...template.matchAll(PACK_SECTION)].map(([, pack]) => pack));
	return [...packs].map((pack) => `${pack} = true`);
}

/**
 * The shipped configuration with every switch a keystroke crosses turned on.
 * @param {string} template The text of _generated/config_template.toml.
 * @returns {string}
 */
function usedConfiguration(template) {
	let section = '';
	const gates = packGates(template);
	return template
		.replace(/^\uFEFF/, '')
		.split('\n')
		.flatMap((line) => {
			const header = /^\[([^\]]+)\]/.exec(line);
			if (header) section = header[1];
			if (header && section === CATEGORIES) return [line, ...gates];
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
