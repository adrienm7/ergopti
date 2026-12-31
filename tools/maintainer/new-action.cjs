// tools/maintainer/new-action.cjs

/**
 * ==============================================================================
 * MODULE: Keystroke Action Scaffold
 * DESCRIPTION:
 * `npm run new:action -- <id> --group <heading> --en "<label>" --fr "<label>"
 * [--ahk <mods+key>] [--hs <mods+key>] [--linux <combo>]
 * [--reason-ahk|--reason-hs|--reason-linux <platform_reason key>]` adds a
 * bindable action that sends a keystroke: its [sg_actions.<id>] row in the
 * action catalogue, with one emit row per OS that has it, its place in the
 * picker under an existing heading, and its label key sg_actions.<id> in
 * every locale (new:locale-key's rules).
 *
 * FEATURES & RATIONALE:
 * 1. A keystroke action needs no driver code: each driver sends its emit row
 *    (13 of the 24 shared keystrokes differ between the OSes, so the keys are
 *    given per OS). An action that runs code is written in each driver by
 *    hand; the scaffold does not invent a handler that would do nothing.
 * 2. platform is derived from the OSes given, and an OS left out needs its
 *    reason key, as the catalogue generator demands; the plan is validated by
 *    that generator itself, so a scaffold the generator would refuse is
 *    refused before any file is written.
 * 3. Then `npm run gen` writes the three drivers' catalogues.
 * 4. An action macOS has also gets its row in the frozen projection of the
 *    catalogue its menu test replays, or that test refuses the new action.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const catalogue = require('../codegen/actions/codegen-action-catalogue.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const lib = require('./scaffold-lib.cjs');

const CATALOGUE_REL = path
	.relative(repoPaths.REPO_ROOT, catalogue.CATALOGUE)
	.split(path.sep)
	.join('/');
const PROJECTION_REL = repoPaths.rel(
	'ergoptia.shared',
	'tests/corpus/menus/script_action_original_catalogue_projection.json'
);
const DRIVERS = Object.freeze(['ahk', 'hs', 'linux']);
const BEFORE = '[sg_actions._modifier_chords_placeholder]';

/**
 * Splits `mods+key` into its modifiers and key.
 * @param {string} combo Such as ctrl+shift+k.
 * @returns {{key: string, mods: string[]}} The key and its modifiers.
 */
function splitCombo(combo) {
	const parts = String(combo).split('+');
	if (parts.some((p) => p === ''))
		throw new Error(`keystroke « ${combo} »: write mods+key, such as ctrl+shift+k`);
	return { key: parts[parts.length - 1], mods: parts.slice(0, -1) };
}

/**
 * Adds an action to the projection of the macOS catalogue, after the action it follows.
 * @param {string} text The projection's text.
 * @param {string} id The action.
 * @param {string[]} before The actions of its group that precede it, in catalogue order.
 * @param {(code: string) => string} labelOf Its label in a language.
 * @returns {string} The new text.
 * @throws {Error} When macOS has no earlier action of the group to place it after.
 */
function withProjectedAction(text, id, before, labelOf) {
	const projection = JSON.parse(text);
	for (const [code, { rows }] of Object.entries(projection.locales)) {
		const known = new Set(rows.map(([name]) => name));
		const previous = before.findLast((name) => known.has(name));
		if (!previous)
			throw new Error(
				`${PROJECTION_REL}: macOS has no action before ${id} in its group; add it by hand`
			);
		rows.splice(rows.findIndex(([name]) => name === previous) + 1, 0, [
			id,
			labelOf(code),
			'action'
		]);
	}
	projection.entries_per_locale += 1;
	return `${JSON.stringify(projection, null, '\t')}\n`;
}

/**
 * Plans the action.
 * @param {Record<string, string>} texts The texts of inputs().
 * @param {object} request The id, group, labels, keystrokes and reasons.
 * @returns {Record<string, string>} The changed files.
 */
function plan(texts, request) {
	const { id, group } = request;
	if (!/^[a-z][a-z0-9_]*$/.test(String(id)))
		throw new Error(`id « ${id} »: write lowercase snake_case`);
	const source = texts[CATALOGUE_REL];
	if (source.includes(`[sg_actions.${id}]`) || source.includes(`[ax_actions.${id}]`))
		throw new Error(`action ${id} already exists`);
	const english = JSON.parse(texts[`${lib.LOCALES_REL}/en.json`]);
	const claimed = DRIVERS.filter((driver) => typeof request[driver] === 'string');
	if (claimed.length === 0)
		throw new Error('give the keystroke of at least one OS (--ahk, --hs or --linux)');
	const rows = [
		`[sg_actions.${id}]`,
		`platform = "${claimed.length === DRIVERS.length ? 'all' : claimed.join(',')}"`
	];
	for (const driver of DRIVERS) {
		if (claimed.includes(driver)) continue;
		const reason = request[`reason-${driver}`];
		if (
			typeof reason !== 'string' ||
			!Object.hasOwn(english, reason) ||
			!reason.startsWith('platform_reason.')
		)
			throw new Error(
				`--reason-${driver}: name the platform_reason.* key that says why ${driver} has no ${id}`
			);
		rows.push(`reason_${driver} = "${reason}"`);
	}
	for (const driver of ['ahk', 'hs']) {
		if (!claimed.includes(driver)) continue;
		const { key, mods } = splitCombo(request[driver]);
		rows.push(
			`emit_${driver}_key = ${JSON.stringify(key)}`,
			`emit_${driver}_mods = ${JSON.stringify(mods)}`
		);
	}
	if (claimed.includes('linux')) {
		splitCombo(request.linux);
		rows.push(`emit_linux = ${JSON.stringify(request.linux)}`);
	}
	if (!source.includes(BEFORE)) throw new Error(`${CATALOGUE_REL}: ${BEFORE} was not found`);
	let next = source.replace(BEFORE, `${rows.join('\n')}\n\n${BEFORE}`);

	const orderStart = next.indexOf('\n[sg_order]\n');
	const itemsStart = next.indexOf('items = [', orderStart);
	const itemsEnd = next.indexOf('\n]', itemsStart);
	const items = next.slice(itemsStart, itemsEnd).split('\n');
	const heading = items.findIndex(
		(line) => /^\s*"#{1,2}([a-z0-9_]+)",$/.test(line) && line.includes(`#${group}"`)
	);
	if (heading === -1) throw new Error(`--group « ${group} »: not a heading of [sg_order]`);
	const following = items.findIndex((line, index) => index > heading && /^\s*"(?:#|--)/.test(line));
	const at = following === -1 ? items.length : following;
	const before = items.slice(heading + 1, at).map((line) => line.replace(/[\s",]/g, ''));
	items.splice(at, 0, `    "${id}",`);
	next = next.slice(0, itemsStart) + items.join('\n') + next.slice(itemsEnd);
	// The generator is the judge: what it refuses, the scaffold refuses.
	catalogue.generate(next);

	const key = `sg_actions.${id}`;
	const files = {
		[CATALOGUE_REL]: next,
		...lib.planLocaleKeys(texts, [{ key, en: request.en, fr: request.fr }])
	};
	if (claimed.includes('hs'))
		files[PROJECTION_REL] = withProjectedAction(
			texts[PROJECTION_REL],
			id,
			before,
			(code) => JSON.parse(files[`${lib.LOCALES_REL}/${code}.json`])[key]
		);
	return files;
}

/**
 * Lists the paths a plan reads.
 * @param {string} root The repository root.
 * @returns {string[]} The catalogue, the macOS projection and the locales.
 */
function inputs(root) {
	return [CATALOGUE_REL, PROJECTION_REL, ...lib.localeInputs(root)];
}

async function main() {
	const { options, words } = lib.parseArgs(process.argv.slice(2));
	if (words.length !== 1 || typeof options.group !== 'string')
		throw new Error(
			'usage: npm run new:action -- <id> --group <heading> --en "<label>" --fr "<label>" [--ahk mods+key] [--hs mods+key] [--linux combo]'
		);
	const root = repoPaths.REPO_ROOT;
	const files = plan(lib.readTexts(root, inputs(root)), {
		...options,
		id: words[0]
	});
	await lib.writeFiles(root, files);
	console.log(
		`added action ${words[0]} (${Object.keys(files).length} files); run npm run gen to write the driver catalogues.`
	);
}

if (require.main === module) lib.run('new:action', main);

module.exports = { plan, inputs, splitCombo, CATALOGUE_REL, PROJECTION_REL };
