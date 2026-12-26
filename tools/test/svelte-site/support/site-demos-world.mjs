// tools/test/svelte-site/support/site-demos-world.mjs

/**
 * ==============================================================================
 * MODULE: Learn Demo World
 * DESCRIPTION:
 * A table of drawings, measures and layouts written here, and
 * lib/server/learn-demos.server.js loaded over them.
 * ==============================================================================
 */

import { keyboards } from './site-figures-world.mjs';
import { loadServerModule } from './mutation-site-server-loader.mjs';
import { up } from './site-specifiers.mjs';

export const CODES = [
	'KeyA',
	'KeyS',
	'KeyD',
	'KeyF',
	'KeyJ',
	'KeyK',
	'KeyL',
	'Semicolon',
	'KeyQ',
	'Space'
];

/**
 * lib/server/learn-demos.server.js over a world.
 * @param {object} given
 * @param {object} given.drawings demo-drawings.json.
 * @param {Record<string, Record<string, string>>} [given.caps] What each key prints, by layout.
 * @param {object} [given.layouts] The library's layouts, by id.
 * @param {object} [given.engine] The analyzer's engine.
 * @param {object} [given.metrics] layout_metrics.json.
 * @param {object} [given.tables] The n-gram tables, by corpus.
 * @param {Record<string, Record<string, string>>} [given.app] The app's words, by language.
 * @returns {Promise<object>} The world and `demo(name, slug, language)`.
 */
export async function loadDemos({
	drawings,
	caps = {},
	layouts = {},
	engine = {},
	metrics = {},
	tables = {},
	app = {}
}) {
	const world = keyboards({ caps, engine, layouts });
	const json = `${up(2)}content`;
	const figured = [];
	const module = await loadServerModule('learn-demos.server.js', {
		'@ergopti/keyviz': { LAYOUT_CODES: CODES },
		[`${json}/learn/demo-drawings.json`]: { default: drawings },
		[`${json}/data/_generated/layout_metrics.json`]: { default: metrics },
		'../i18n/core.js': { withFrenchSpaces: (text) => text.replaceAll(' ', '_') },
		'./analyzer.server.js': { analyzer: { tables } },
		'./driver-files.server.js': {
			appText: (name, language) => `${language} ${name}`,
			readLocale: (language) => app[language]
		},
		'./learn-figures.server.js': {
			learnFigure: (...args) => (figured.push(args), 'heat')
		},
		'./learn-keyboards.server.js': world.module,
		'./learn-sequences.server.js': {
			SEQUENCES: { steps: (options, page) => ({ options, page }) }
		}
	});
	const page = (language = 'en') => ({
		id: 'd',
		language,
		t: (key, vars) => (vars ? `${key}${JSON.stringify(vars)}` : key),
		number: (value, options) => `${value}${options ? JSON.stringify(options) : ''}`
	});
	return {
		...world,
		figured,
		page,
		demo: (name, slug = 'slug', language = 'en') => module.learnDemo(name, slug, page(language))
	};
}
