// apps/site/src/web/lib/server/recommended.server.js

/**
 * ==============================================================================
 * MODULE: Recommended Settings
 * DESCRIPTION:
 * What the app proposes for the keys around the letters, for the navigation
 * layer and for the trackpad, read at build time from the files its drivers
 * load. The page names each key, action and gesture; a value without a name, or
 * a rule a sentence of the page states and the files no longer hold, stops the build.
 * ==============================================================================
 */

import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { parse } from 'smol-toml';
import { translator } from '../i18n/index.js';
import { DEFAULT_LANGUAGE } from '../i18n/languages.js';
import { plainName } from './actions.server.js';
import { readLocale, repoPaths } from './driver-files.server.js';
import { actionBoard } from './layouts.server.js';

const readToml = (file) => parse(readFileSync(file, 'utf8'));
const read = (file) => readToml(resolve(repoPaths.abs('ergoptia.shared'), file));
const { tap_hold: pc, hs_tap_hold: mac } = read('tap_hold/data/defaults.toml');
const { nav } = read('layouts/data/layers.recommended.toml').layers;
const { actions: LAYER_ACTIONS } = read('layouts/data/layer_actions.toml');
const { gestures } = readToml(repoPaths.abs('ergoptia.catalog', 'settings/manifest.toml')).features;

/** What the files write for a key or a gesture that keeps its own effect. */
const NONE = 'none';
const KEYSTROKE = /^keystroke:(F\d+)$/;
/** What a key that presses another one shows over its name. */
const KEY_SIGN = '⌨';
/** The gestures of the continuous mode, which no recommended setting turns on. */
const CONTINUOUS = /_horiz$/;
const DIGITS = 10;

/** One row of a table of double-role keys; the page has a word for each value. */
function role(key, { tap, twice, hold }) {
	return { key, tap: tap ?? NONE, twice: twice ?? NONE, hold };
}

/**
 * The keys that do one thing when tapped and another when held.
 * @returns {{id: string, rows: {key: string, tap: string, twice: string, hold: string}[]}[]}
 *   Windows and Linux, then the Mac, each in the order of the app's menu.
 */
export function tapHolds() {
	const { catalog, keys } = pc;
	return [
		{
			id: 'pc',
			rows: catalog.keys
				.filter(({ linux }) => keys[linux])
				.map(({ linux }) => {
					const set = keys[linux];
					return role(linux, {
						tap: set.tap_action,
						twice: set.tap_action_2,
						hold: set.hold_layer ?? set.hold_modifier
					});
				})
		},
		{
			id: 'mac',
			rows: catalog.keys
				.filter(({ hs }) => mac[hs] && (mac[hs].tap !== NONE || mac[hs].hold !== NONE))
				.map(({ hs }) =>
					role(hs, { tap: mac[hs].tap, twice: mac[hs].tap_action_2, hold: mac[hs].hold })
				)
		}
	];
}

/** Stops the build when the digits or the wheel no longer do what the page says they do. */
function checkSystemKeys() {
	const digits = (section, value) =>
		Array.from({ length: DIGITS }, (_, i) => i + 1).every(
			(n) => section[`Digit${n % DIGITS}`] === value(n)
		);
	const holds =
		[nav.windows, nav.linux].every((section) => digits(section, (n) => `repeat_count:${n}`)) &&
		digits(nav.macos, (n) => `keystroke:F${n}`) &&
		[nav.windows, nav.linux, nav.macos].every(
			({ WheelUp, WheelDown }) => WheelUp === 'vol_up' && WheelDown === 'vol_down'
		);
	if (!holds) throw new Error('recommended: the digits or the wheel of the layer changed');
}

/**
 * The navigation layer: the keyboard while its key is held.
 * @param {string} [language] The language of the page.
 * @returns {{svg: string, layout: string, rows: {key: string, action: string}[]}} The drawing on
 *   the usual layout of that language, and the same in words.
 */
export function navigationLayer(language = DEFAULT_LANGUAGE) {
	checkSystemKeys();
	const words = readLocale(language);
	const caption = (value) => {
		const keystroke = KEYSTROKE.exec(value);
		if (keystroke) return { sign: KEY_SIGN, words: keystroke[1], name: keystroke[1] };
		const label = words[`sg_actions.${value}`] ?? words[`layer_actions.${value}`];
		const short = words[`layer_short.${value}`];
		if (!label || !short) throw new Error(`recommended: no words for the action ${value}`);
		const name = plainName(label);
		const at = label.replaceAll("'", '’').indexOf(name);
		return {
			sign: LAYER_ACTIONS[value].sign ?? label.slice(0, at).replaceAll(/\s/g, ''),
			words: short,
			name
		};
	};
	const actions = Object.fromEntries(
		Object.entries(nav.all).map(([code, value]) => [code, caption(value)])
	);
	const { svg, layout, letters } = actionBoard(language, 'navigation', actions);
	return {
		svg,
		layout,
		rows: Object.entries(letters).map(([code, letter]) => ({
			key: letter || code,
			action: actions[code].name
		}))
	};
}

/**
 * The gestures the app proposes, with their action on each system.
 * @param {string} [language] The language of the page.
 * @returns {{id: string, windows: string|null, macos: string|null, linux: string|null}[]}
 *   null where the system keeps the gesture.
 */
export function recommendedGestures(language = DEFAULT_LANGUAGE) {
	const words = readLocale(language);
	const { t } = translator(language);
	const nameOf = (action = NONE) => {
		if (action === NONE) return null;
		const label = words[`sg_actions.${action}`];
		if (!label) throw new Error(`recommended: no name for ${action}`);
		return plainName(label);
	};
	return gestures
		.filter(({ id, type }) => type === 'action' && !CONTINUOUS.test(id))
		.map(({ id, recommended_per_platform: { ahk, hs, linux } = {} }) => ({
			id,
			name: t(`keys.gestures.names.${id}`),
			windows: nameOf(ahk),
			macos: nameOf(hs),
			linux: nameOf(linux)
		}))
		.filter(({ windows, macos, linux }) => windows ?? macos ?? linux);
}
