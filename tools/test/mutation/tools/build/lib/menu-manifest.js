// tools/test/mutation/tools/build/lib/menu-manifest.js

/**
 * ==============================================================================
 * MODULE: Menu Manifest Builder Harness
 * DESCRIPTION:
 * Loads build-menu-manifest.js, which builds as soon as it loads,
 * over sources given as text, fakes of the validators it calls and an fs that
 * keeps the writes.
 * ==============================================================================
 */

import path from 'node:path';
import url from 'node:url';
import vm from 'node:vm';
import * as toml from 'smol-toml';

import { FAKE_BUILD, fakeConsole, fakeTextFs, loadScript } from './load-script.js';

/** The feature paths the registries belong to. */
export const KEY = {
	SHORTCUTS_CAPS_WORD_IDLE_TIMEOUT_SECONDS: 'shortcuts.caps_word.idle_timeout_seconds',
	HOTSTRINGS_CASCADE_MAX_ARROWS: 'hotstrings.cascade_max_arrows',
	HOTSTRINGS_IDLE_RESET_SECONDS: 'hotstrings.idle_reset_seconds',
	HOTSTRINGS_BACKSPACE_RESTORE_WINDOW_MS: 'hotstrings.backspace_restore_window_ms',
	LLM_DISPLAY_PRED_INDENT: 'llm.display.pred_indent',
	UPDATER_CHANNEL: 'updater.channel',
	UPDATER_CHECK_INTERVAL_SECONDS: 'updater.check_interval_seconds'
};

/** What the updater's own files say. */
export const TIMING = {
	default_check_interval_sec: 77,
	check_interval_presets: [
		{ code: '5m', seconds: 300 },
		{ code: 'never', seconds: 0 }
	]
};

/** The limits of the clipboard history, as clipboard.json tells them. */
const counts = (...values) => values.map((count) => ({ count }));
export const CLIPBOARD = {
	days: counts(-1, 1, 0),
	usualDays: 1,
	counts: counts(200, 0),
	most: 200,
	lengths: counts(100000, 500000),
	longest: 100000,
	weights: counts(1000000, 4000000),
	heaviest: 1000000,
	codeMinutes: counts(1, -1),
	codeMs: 60000,
	sensitiveMinutes: counts(0, 1, -1),
	sensitiveMs: 60000,
	pictureCounts: counts(10, 0),
	pictureDays: counts(7, 0),
	pictureSizes: counts(4, 0),
	pictureTotals: counts(64, 0),
	pictures: { usualCount: 10, usualDays: 7, heaviest: 4194304, heaviestTogether: 67108864 }
};

/** Every source of a build that has nothing to refuse, by path. */
export const SOURCES = {
	'/shared/features.toml': '',
	'/shared/menu.toml': '[menu]\n[[menu.main]]\ntype = "label"\ni18n = "a"\n',
	'/shared/menu/data/startup_tray.toml': 'policy = 1',
	'/shared/core/i18n/data/locale_order.json': '{"order":["fr","en"]}',
	'/shared/core/i18n/data/locales/en.json': '{"hello":"Hello {product}"}',
	'/shared/core/i18n/data/locales/fr.json': '{"hello":"Bonjour"}',
	'/shared/updater/data/defaults.json': JSON.stringify({ timing: TIMING }),
	'/shared/clipboard/clipboard.json': JSON.stringify(CLIPBOARD),
	'/shared/updater/data/channels.json': '{"ids":["stable","dev"]}',
	'/shared/ui/update_channels.js': `window.createUpdateChannels = ({ ids }) => ({
		ids,
		channel: (id) => ({ menuLabelKey: 'menu.' + id, labelKey: 'full.' + id })
	});`
};

/**
 * Loads the builder, which builds.
 * @param {object} [options]
 * @param {Record<string, string>} [options.sources] Sources replacing the default ones.
 * @param {object} [options.availability] Functions replacing the availability rules.
 * @param {Function} [options.render] The startup tray projection.
 * @param {Function} [options.fillCatalogue] The product name filler.
 * @param {(timing: object) => void} [options.validateTiming] The updater's timing rule.
 * @param {unknown[][]} [options.events] Where to list the files written.
 * @returns {object} The private functions, with `events` (files written), `lines`
 *   (console), `reads`, and `calls`: what reached each fake, in order.
 */
export function loadMenuBuilder({
	sources = {},
	availability = {},
	render = () => 'AHK',
	fillCatalogue = (catalogue) => catalogue,
	validateTiming = () => {},
	events = []
} = {}) {
	const fs = fakeTextFs({ ...SOURCES, ...sources }, events);
	const console = fakeConsole();
	const calls = [];
	const recorded =
		(name, run = () => undefined) =>
		(...args) => {
			calls.push([name, ...args]);
			return run(...args);
		};
	const schedule = '/updater/data/schedule.js';
	const { names } = loadScript('generators/build-menu-manifest.js', {
		names: ['validateProviderStatus', 'projectChoices'],
		modules: {
			'smol-toml': toml,
			fs,
			path: path.posix,
			url,
			vm,
			'../../lib/paths.cjs': {
				shared: (...parts) => ['/shared', ...parts].join('/'),
				MENU_SOURCE_REL: 'menu.toml',
				FEATURES_MANIFEST_REL: 'features.toml'
			},
			'../../lib/product/products.cjs': { fillCatalogue: recorded('fillCatalogue', fillCatalogue) },
			'../../lib/menu/menu-row-availability.cjs': {
				validateMenuAvailability: recorded('availability', availability.validateMenuAvailability),
				validateChildTemplates: recorded('templates', availability.validateChildTemplates)
			},
			'../../lib/menu/codegen-startup-tray.cjs': { render: recorded('render', render) },
			'../../lib/_generated/config_keys.cjs': { KEY },
			'../../lib/repo-paths.cjs': { abs: (id, rel) => `/${id}/${rel}` },
			'./clipboard-menu-choices.cjs': loadScript('generators/clipboard-menu-choices.cjs', {
				modules: {}
			}).module.exports,
			[url.pathToFileURL(schedule).href]: { validateTiming: recorded('timing', validateTiming) }
		},
		globals: { console, process: { argv: ['node', `${FAKE_BUILD}/build-menu-manifest.js`] } }
	});
	return { ...names, calls, events, reads: fs.reads, lines: console.lines };
}
