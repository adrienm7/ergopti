// tools/lib/features/onboarding-practice.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Practice Exercise
 * DESCRIPTION:
 * Resolves [onboarding.practice] of the features manifest into the hotstring the
 * first-run wizard has the user type (_shared/ui/onboarding/practice_step.js).
 *
 * FEATURES & RATIONALE:
 * 1. The output is read from the hotstring file the checklist item names, so
 *    the wizard never shows an expansion the application does not make.
 * 2. A trigger that left its file, or an item that left the checklist, stops
 *    the generation instead of shipping an exercise that teaches nothing.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const TOML = require('smol-toml');
const { shared } = require('../paths.cjs');

const CATALOGUE_DIR = shared('hotstrings', 'data', 'catalogue');

/**
 * The hotstring the closing step has the user type: [onboarding.practice] names
 * a checklist item and one trigger of its file section, which holds the output.
 * @param {object} practice The declaration.
 * @param {string} platform Manifest platform token.
 * @param {Array<object>} pages The platform's built pages.
 * @returns {{page: string, path: string, trigger: string, marker: string, output: string}}
 */
function practiceFor(practice, platform, pages) {
	const where = '[onboarding.practice]';
	if (!practice || typeof practice.path !== 'object') {
		throw new Error(`${where} needs a path per platform and a trigger`);
	}
	const itemPath = practice.path[platform];
	let found = null;
	for (const page of pages) {
		(function walk(groups) {
			for (const group of groups) {
				for (const item of group.items || []) if (item.path === itemPath) found = { page, item };
				walk(group.groups || []);
			}
		})(page.groups);
	}
	if (!found) throw new Error(`${where} ${itemPath} names no checklist item on ${platform}`);
	if (!found.page.magic_key) throw new Error(`${where} needs the page that chooses the magic key`);
	const [file, section] = String(found.item.label[0].text_ref).split('#');
	const rows = TOML.parse(
		fs.readFileSync(path.join(CATALOGUE_DIR, path.relative('hotstrings', file)), 'utf8')
	)[section];
	const row = Object.assign({}, ...[rows].flat())[practice.trigger];
	const marker = found.page.magic_key.default;
	if (!row || typeof row.output !== 'string' || row.output === '') {
		throw new Error(`${where} ${practice.trigger} is no hotstring of ${file}#${section}`);
	}
	if (!practice.trigger.endsWith(marker) || practice.trigger === marker) {
		throw new Error(`${where} ${practice.trigger} must end with the magic key ${marker}`);
	}
	return {
		page: found.page.id,
		path: itemPath,
		trigger: practice.trigger,
		marker,
		output: row.output
	};
}

/**
 * Gives every platform its exercise.
 * @param {Object<string, {manifest_platform: string, pages: Array<object>}>} platforms
 * @param {object} practice The declaration.
 */
function attachPractice(platforms, practice) {
	for (const data of Object.values(platforms)) {
		data.practice = practiceFor(practice, data.manifest_platform, data.pages);
	}
}

module.exports = { attachPractice };
