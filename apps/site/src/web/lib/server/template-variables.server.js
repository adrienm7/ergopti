// apps/site/src/web/lib/server/template-variables.server.js

/**
 * ==============================================================================
 * MODULE: Template Variables
 * DESCRIPTION:
 * The variables and filters an abbreviation can hold, from the registry the
 * drivers read: what each one is called in the app's own words, what the app's
 * template engine makes of its example with the registry's sample values, and
 * the systems that have it.
 * ==============================================================================
 */

import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { DEFAULT_LANGUAGE } from '#lib/i18n/languages.js';
import { readJson, readLocale, repoPaths } from './driver-files.server.js';

const SYSTEMS = ['windows', 'macos', 'linux'];
/** The system whose results the examples show. */
const SAMPLE_SYSTEM = 'windows';
/** Ready-made templates: the variables page builds its own from the list. */
const EXAMPLES = 'examples';
const FILTERS = 'filters';
const MONTHS = 12;
const WEEKDAYS = 7;
/** The year whose first Sunday the names of the days are read from. */
const A_YEAR = 2023;
const A_SUNDAY = 1;
const REFUSAL_KEY = /^hotstring_template\.(?:refusal\.|did_you_mean$)/;

/** The page of the app's editor: its script elements list the engine's files, in order. */
const EDITOR_PAGE = 'hotstring_editor/index.html';
const SCRIPT = /<script src="\.\.\/((?:_generated\/)?hotstring_template(?:_\w+)?\.js)">/g;
/** The registry's own script, which the build reads as data instead. */
const REGISTRY_SCRIPT = '_generated/hotstring_template_registry.js';
const PICKER_SCRIPT = 'hotstring_template_picker.js';

/**
 * The classic scripts of the app's template previews: the registry, the engine and its parts, the picker.
 * @returns {string[]} Their paths in the shared interface folder, in the order they run.
 */
function previewScripts() {
	const page = readFileSync(repoPaths.abs('lab.ui', EDITOR_PAGE), 'utf8');
	const files = Array.from(page.matchAll(SCRIPT), ([, file]) => file);
	const last = files.indexOf(PICKER_SCRIPT);
	if (files[0] !== REGISTRY_SCRIPT || last < 0)
		throw new Error(`${EDITOR_PAGE} no longer loads the template registry first and its picker`);
	return files.slice(0, last + 1);
}

/** The previews of the app's editor, whose engine and picker are classic scripts. */
function previews(registry) {
	const sandbox = { registry, TextEncoder, TextDecoder, atob, btoa };
	const source = previewScripts()
		.filter((file) => file !== REGISTRY_SCRIPT)
		.map((file) => readFileSync(repoPaths.abs('lab.ui', file), 'utf8'))
		.join('\n');
	return vm.runInNewContext(
		`${source}\nHOTSTRING_TEMPLATE_PICKER.create(registry, HOTSTRING_TEMPLATE.create(registry));`,
		sandbox
	);
}

/**
 * The days and the months in a language, in the shape of the registry's English ones.
 * @param {string} language The language.
 * @returns {{months: string[], weekdays: string[]}} January first, Sunday first.
 */
function dateNames(language) {
	const names = (field, days) => {
		const format = new Intl.DateTimeFormat(language, { [field]: 'long', timeZone: 'UTC' });
		return days.map((day) => format.format(day));
	};
	return {
		months: names(
			'month',
			Array.from({ length: MONTHS }, (_, month) => Date.UTC(A_YEAR, month))
		),
		weekdays: names(
			'weekday',
			Array.from({ length: WEEKDAYS }, (_, day) => Date.UTC(A_YEAR, 0, A_SUNDAY + day))
		)
	};
}

/** The list of each language, once worked out. */
const built = new Map();

/**
 * Every variable and filter, by family.
 * @param {string} [language] The language of their descriptions.
 * @returns {{count: number, families: {id: string, name: string, entries: {syntax: string,
 *   text: string, example: string, result: string|null,
 *   systems: {id: string, support: string}[]}[]}[], refusals: Record<string, string>,
 *   names: ReturnType<typeof dateNames>, scripts: string[]}}
 */
export function templateList(language = DEFAULT_LANGUAGE) {
	if (built.has(language)) return built.get(language);
	const registry = readJson(
		repoPaths.abs('ergoptia.shared', 'hotstrings/data/template_variables.json')
	);
	const words = readLocale(language);
	const names = dateNames(language);
	const { previewOf } = previews({ ...registry, english_names: names });
	const describe = (kind, { id, syntax, example, os }) => {
		const shown = previewOf(example, SAMPLE_SYSTEM);
		return {
			syntax,
			text: words[`hotstring_template.${kind}.${id}`],
			example,
			result: shown.ok ? shown.text : null,
			systems: SYSTEMS.map((system) => ({ id: system, support: os?.[system] ?? 'yes' }))
		};
	};
	const families = registry.families
		.filter((family) => family !== EXAMPLES)
		.map((family) => ({
			id: family,
			name: words[`hotstring_template.family.${family}`],
			entries:
				family === FILTERS
					? registry.filters.map((filter) => describe('filter', filter))
					: registry.variables
							.filter((variable) => variable.family === family)
							.map((variable) => describe('var', variable))
		}));
	const count = families.reduce((sum, { entries }) => sum + entries.length, 0);
	// What the engine says of a template it refuses, for the live field.
	const refusals = Object.fromEntries(
		Object.entries(words).filter(([key]) => REFUSAL_KEY.test(key))
	);
	built.set(language, { count, families, refusals, names, scripts: previewScripts() });
	return built.get(language);
}
