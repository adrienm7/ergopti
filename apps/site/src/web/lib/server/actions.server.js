// apps/site/src/web/lib/server/actions.server.js

/**
 * ==============================================================================
 * MODULE: Action List
 * DESCRIPTION:
 * Every action a key, a shortcut or a gesture can run, read at build time from the
 * catalogue the app's own pickers are generated from (actions.toml), in their order.
 *
 * FEATURES & RATIONALE:
 * 1. A name loses the picture the pickers put before it: a screen reader spells it.
 * 2. Two systems may name two actions alike because each runs its own: a reader sees
 *    one line, with both systems.
 * 3. The sticky modifiers are one line: the catalogue holds one action per combination.
 * ==============================================================================
 */

import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { parse } from 'smol-toml';
import { translator } from '../i18n/index.js';
import { DEFAULT_LANGUAGE } from '../i18n/languages.js';
import { readLocale, repoPaths } from './driver-files.server.js';

const FILE = resolve(repoPaths.abs('ergoptia.shared'), 'shortcuts/data/actions/actions.toml');
const BYTE_ORDER_MARKS = /^\uFEFF+/;
/** The systems, by the key the catalogue gives their driver. */
const SYSTEMS = { ahk: 'windows', hs: 'macos', linux: 'linux' };
const EVERYWHERE = 'all';
/** The group of the app's own windows and files, whose parts need its name to be understood. */
const OWN_GROUP = 'grp_app';
/** A name to fill with modifiers: one per combination. */
const COMBINATION = '{1}';
/** The end of a name whose action asks for a value: an address, a text, a key. */
const TO_SET = /\s*\[[^\]]+\]$/;
/** « AA », « Aa » and « aa » draw a change of capitals: they are no word. */
const DRAWN_CASE = /^[Aa]{2}$/;

const catalogue = parse(readFileSync(FILE, 'utf8').replace(BYTE_ORDER_MARKS, ''));

/**
 * A name without the signs and pictures before its first word.
 * @param {string} label The name as the app's menus write it.
 * @returns {string} Its words.
 * @throws {Error} When it holds none.
 */
export function plainName(label) {
	const words = label.replace(TO_SET, '').split(/\s+/);
	const first = words.findIndex(
		(word) => (word.match(/\p{L}/gu) ?? []).length > 1 && !DRAWN_CASE.test(word)
	);
	if (first === -1) throw new Error(`actions: no word in « ${label} »`);
	return words.slice(first).join(' ').replaceAll("'", '’');
}

/** The systems an action runs on. */
function systemsOf(platform = EVERYWHERE) {
	const keys = platform === EVERYWHERE ? Object.keys(SYSTEMS) : platform.split(',');
	return keys.map((key) => {
		const system = SYSTEMS[key.trim()];
		if (!system) throw new Error(`actions: unknown driver « ${key} »`);
		return system;
	});
}

/** The parts of the pickers, each with the ids of its actions. */
function parts() {
	const found = [];
	let group;
	for (const item of catalogue.sg_order.items) {
		if (item.startsWith('##')) found.push({ group, id: item.slice(2), actions: [] });
		else if (item.startsWith('#')) group = item.slice(1);
		else if (catalogue.sg_actions[item] && !catalogue.sg_actions[item].is_header && found.length)
			found.at(-1).actions.push(item);
	}
	return found;
}

/**
 * Every action, part by part.
 * @param {string|undefined} lang The language of the page's address, none for the default one.
 * @returns {{count: number, parts: {id: string, name: string, actions: {name: string,
 *   toSet: boolean, systems: string[]}[]}[]}} The parts and how many lines they hold.
 * @throws {Error} When an action has no name, or runs on a system nobody knows.
 */
export function actionList(lang) {
	const words = readLocale(lang ?? DEFAULT_LANGUAGE);
	const { t } = translator(lang);
	const order = Object.values(SYSTEMS);
	const heading = (id) => words[`sg_actions.sg_order.header.${id}`].replace(/^#+/, '');
	const nameOf = (key) => {
		const label = words[key];
		if (!label) throw new Error(`actions: no name for ${key}`);
		return label.includes(COMBINATION) ? t('actions.sticky') : plainName(label);
	};
	const lines = (actions) => {
		const byName = new Map();
		for (const { key, platform, parameter } of actions) {
			const name = nameOf(key);
			const line = byName.get(name) ?? { name, toSet: Boolean(parameter), systems: [] };
			line.systems = order.filter(
				(system) => line.systems.includes(system) || systemsOf(platform).includes(system)
			);
			byName.set(name, line);
		}
		return [...byName.values()];
	};
	const list = parts().map(({ group, id, actions }) => ({
		id: id.replaceAll('_', '-'),
		name:
			group === OWN_GROUP
				? t('actions.own_part', { part: heading(id).replaceAll("'", '’') })
				: heading(id).replaceAll("'", '’'),
		actions: lines(
			actions.map((action) => ({ key: `sg_actions.${action}`, ...catalogue.sg_actions[action] }))
		)
	}));
	const sliding = Object.entries(catalogue.ax_actions).map(([action, definition]) => ({
		key: `ax_actions.${action}`,
		...definition
	}));
	const all = [...list, { id: 'sliding', name: t('actions.sliding'), actions: lines(sliding) }];
	return { count: all.reduce((sum, { actions }) => sum + actions.length, 0), parts: all };
}
