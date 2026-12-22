// tools/lib/hotstring-web-replay.cjs

/**
 * ==============================================================================
 * MODULE: Shipped Catalogue Replay
 * DESCRIPTION:
 * Loads sections of the SHIPPED hotstring catalogue into the dependency-free
 * engine of packages/features/hotstrings-web and types text through it, for the
 * gates that pin what a typed text becomes.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const { parse } = require('smol-toml');
const repoPaths = require('./repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const CATALOGUE = path.join(ROOT, 'apps', 'ergoptia', '_shared', 'hotstrings', 'data', 'catalogue');
const MATCHER = repoPaths.abs('hotstrings_web', 'src', 'web', 'matcher.ts');

/**
 * The catalogue files and the feature group each one's rows live under.
 * @returns {{group: string, file: string}[]} One record per catalogue file.
 */
function catalogueFiles() {
	const index = parse(fs.readFileSync(path.join(CATALOGUE, '_index.toml'), 'utf8'));
	const files = index.menu.categories_order.map((stem) => ({
		group: stem === 'magickey' ? 'magic_key' : stem,
		file: path.join(CATALOGUE, `${stem}.toml`)
	}));
	for (const language of index.languages.order)
		for (const stem of index.languages[language].categories_order)
			files.push({
				group: `${language}_${stem}`,
				file: path.join(CATALOGUE, language, `${stem}.toml`)
			});
	return files;
}

/**
 * Maps one shipped rule to the engine's hotstring, as the engine's own corpus
 * replay maps a vectors.json mapping.
 * @param {string} trigger The rule's trigger.
 * @param {object} rule The rule's fields.
 * @returns {object} The hotstring.
 */
function hotstringOf(trigger, rule) {
	const hotstring = {
		trigger,
		output: rule.output,
		expand: rule.auto_expand ? 'immediate' : 'terminator',
		terminator: 'echo',
		caseSensitive: rule.is_case_sensitive_strict === true,
		wordStart: rule.is_word === true
	};
	if (rule.is_case_sensitive && !rule.is_case_sensitive_strict) hotstring.conformCase = false;
	return hotstring;
}

/**
 * Loads the rules of the selected sections, in file and section order.
 * @param {(identity: string) => boolean} selected Whether a section loads.
 * @returns {object[]} Hotstrings.
 */
function load(selected) {
	const list = [];
	for (const { group, file } of catalogueFiles()) {
		const document = parse(fs.readFileSync(file, 'utf8'));
		for (const section of document._meta.sections_order ?? []) {
			if (section === '-' || !selected(`${group}.${section}`)) continue;
			for (const block of document[section] ?? [])
				for (const [trigger, rule] of Object.entries(block)) list.push(hotstringOf(trigger, rule));
		}
	}
	return list;
}

/**
 * Types a text key by key, applying every expansion as an editor would.
 * @param {object} matcher The engine.
 * @param {string} text The keys.
 * @returns {string} The resulting line.
 */
function type(matcher, text) {
	let line = '';
	for (const key of Array.from(text)) {
		const expansion = matcher.match(line, key);
		if (expansion) {
			line = line.slice(0, line.length - expansion.deleteCount) + expansion.insert;
			if (!expansion.consumedKey) line += key;
		} else line += key;
	}
	return line;
}

/**
 * Imports the engine.
 * @returns {Promise<Function>} The matcher class.
 */
async function matcherClass() {
	const { HotstringMatcher } = await import(pathToFileURL(MATCHER).href);
	return HotstringMatcher;
}

module.exports = { CATALOGUE, catalogueFiles, hotstringOf, load, type, matcherClass };
