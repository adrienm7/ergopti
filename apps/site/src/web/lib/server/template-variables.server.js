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
import { readJson, readLocale, repoPaths } from './driver-files.server.js';

const LANGUAGE = 'en';
const SYSTEMS = ['windows', 'macos', 'linux'];
/** The system whose results the examples show. */
const SAMPLE_SYSTEM = 'windows';
/** Ready-made templates: the variables page builds its own from the list. */
const EXAMPLES = 'examples';
const FILTERS = 'filters';
const REFUSAL_KEY = /^hotstring_template\.(?:refusal\.|did_you_mean$)/;

/** The previews of the app's editor, whose engine and picker are classic scripts. */
function previews(registry) {
	const sandbox = { registry, TextEncoder, TextDecoder };
	const files = ['hotstring_template.js', 'hotstring_template_picker.js'];
	const source = files
		.map((file) => readFileSync(repoPaths.abs('lab.ui', file), 'utf8'))
		.join('\n');
	return vm.runInNewContext(
		`${source}\nHOTSTRING_TEMPLATE_PICKER.create(registry, HOTSTRING_TEMPLATE.create(registry));`,
		sandbox
	);
}

let built;

/**
 * Every variable and filter, by family.
 * @returns {{count: number, families: {id: string, name: string, entries: {syntax: string,
 *   text: string, example: string, result: string|null,
 *   systems: {id: string, support: string}[]}[]}[], refusals: Record<string, string>}}
 */
export function templateList() {
	if (built) return built;
	const registry = readJson(
		repoPaths.abs('ergoptia.shared', 'hotstrings/data/template_variables.json')
	);
	const words = readLocale(LANGUAGE);
	const { previewOf } = previews(registry);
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
	built = { count, families, refusals };
	return built;
}
