// tools/lib/features/onboarding-page-options.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Page Options
 * DESCRIPTION:
 * The optional parts of a first-run wizard page that ask one question of a
 * scope: naming that scope, and two parts of its control that the onboarding
 * catalogue codegen declares from the manifest: offering every interface
 * language, and showing what each choice makes of a typed text. The page draws
 * both (common/ui/onboarding/control_example.js).
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { shared } = require('../paths.cjs');

/** Decodes a JSON file of the shared tree. */
const readShared = (file) => JSON.parse(fs.readFileSync(shared(...file.split('/')), 'utf8'));

/**
 * The choices of a language setting that follows the wizard's language: each
 * interface language under its own name, in the order of the menus, each
 * followed by its variants (French of Canada).
 * @param {object} feature The manifest feature.
 * @param {string} where Error context.
 * @returns {object[]} Choices with the paths they write.
 */
function languageChoices(feature, where) {
	const { locales, variants } = readShared('core/i18n/data/locale_names.json');
	const { order } = readShared('core/i18n/data/locale_order.json');
	const offered = order.flatMap((code) => [
		code,
		...Object.keys(variants).filter((variant) => variants[variant].of === code)
	]);
	if (JSON.stringify(feature.enum_values) !== JSON.stringify(offered))
		throw new Error(
			`${where} must offer every interface language and its variants, in the order of the menus`
		);
	return offered.map((value) => ({
		value,
		name: { ...locales, ...variants }[value].name,
		writes: { [feature.path]: value }
	}));
}

/**
 * Gives each choice the example its data file holds for that value: a text as
 * typed, and what the feature makes of it. The feature's own tests type it.
 * @param {object} control Control descriptor.
 * @param {object} declared Its declaration.
 * @param {object} labels Label helpers.
 * @param {string} where Error context.
 */
function addExamples(control, declared, labels, where) {
	if (declared.examples === undefined) return;
	const { data, typed_key, shown_key } = declared.examples;
	control.example_labels = {
		typed_key: labels.requireKey(typed_key, where),
		shown_key: labels.requireKey(shown_key, where)
	};
	const { languages } = readShared(data);
	for (const choice of control.choices) {
		const example = languages[choice.value] && languages[choice.value].example;
		if (!example || typeof example.typed !== 'string' || typeof example.shown !== 'string')
			throw new Error(`${where}: ${data} has no example for ${choice.value}`);
		choice.example = { typed: example.typed, shown: example.shown };
	}
}

/**
 * The configuration scope a page writes: its own, or the one it names when it
 * asks a single question of a scope that has its page already.
 * @param {string} id Page id.
 * @param {object} page Declaration.
 * @returns {string} Scope id.
 */
function scopeOfPage(id, page) {
	return page.scope === undefined ? id : page.scope;
}

module.exports = { addExamples, languageChoices, scopeOfPage };
