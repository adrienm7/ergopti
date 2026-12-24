// tools/lib/refused-actions.cjs

/**
 * ==============================================================================
 * MODULE: Actions A Lua Driver Cannot Run
 * DESCRIPTION:
 * Writes _shared/shortcuts/engine/actions/refused_actions.lua from the action
 * registry: the actions macOS and Linux each leave to the other systems, with the
 * reason and the place. Apart from the catalogue every start loads, because only a
 * picker that lists every action reads it.
 * ==============================================================================
 */

'use strict';

const repoPaths = require('./repo-paths.cjs');

const OUTPUT = repoPaths.expand('{ergoptia.shared}/shortcuts/engine/actions/refused_actions.lua');
const LUA_PLATFORMS = ['hs', 'linux'];

const luaQ = (text) => JSON.stringify(text);

/**
 * The actions of the picker's order a Lua driver cannot run, each with its reason
 * and its place: the action it follows in the driver's own list, or the one it
 * comes before when it opens its section.
 * @param {object} data The validated action registry.
 * @param {string} platform Driver key.
 * @returns {{id: string, reason: string, after?: string, before?: string}[]}
 */
function refusedActions(data, platform) {
	const offered = (row) => ['all', platform].some((name) => row.platform.split(',').includes(name));
	const refused = [];
	let previous = null;
	let lastOffered = null;
	let opening = [];
	for (const item of data.sg_order.items) {
		const row = data.sg_actions[item];
		if (item === '--' || item === 'none') continue;
		if (item.startsWith('#')) {
			// A section with nothing on offer keeps its rows after the section before.
			for (const entry of opening) entry.after = lastOffered;
			opening = [];
			previous = null;
		} else if (offered(row)) {
			for (const entry of opening) entry.before = item;
			opening = [];
			previous = item;
			lastOffered = item;
		} else {
			const entry = { id: item, reason: row[`reason_${platform}`] };
			if (previous) entry.after = previous;
			else opening.push(entry);
			refused.push(entry);
			if (previous) previous = item;
		}
	}
	for (const entry of opening) entry.after = lastOffered;
	return refused;
}

/**
 * Renders the file.
 * @param {object} data The validated action registry.
 * @returns {{path: string, text: string}}
 */
function renderRefused(data) {
	const out = [
		'--- _shared/shortcuts/engine/actions/refused_actions.lua',
		'--- AUTO-GENERATED from _shared/shortcuts/data/actions/actions.toml.',
		'--- DO NOT EDIT BY HAND — run `npm run codegen:action-catalogue` to refresh.',
		'',
		'--- ==============================================================================',
		'--- DATA: Actions A Lua Driver Cannot Run',
		'--- DESCRIPTION:',
		'--- The shared actions macOS and Linux each leave to the other systems, with the',
		'--- reason and the place among the ones it offers: the action each follows, or the',
		'--- one it comes before when it opens a section. Read by a picker that lists them',
		'--- greyed (actions/every_action.lua), never at start.',
		'--- ==============================================================================',
		'',
		'return {'
	];
	for (const platform of LUA_PLATFORMS) {
		out.push(`\t${platform} = {`);
		for (const { id, reason, after, before } of refusedActions(data, platform)) {
			const place = after ? `after = ${luaQ(after)}` : `before = ${luaQ(before)}`;
			out.push(`\t\t{ id = ${luaQ(id)}, reason_key = ${luaQ(reason)}, ${place} },`);
		}
		out.push('\t},');
	}
	out.push('}', '');
	return { path: OUTPUT, text: out.join('\n') };
}

module.exports = { renderRefused };
