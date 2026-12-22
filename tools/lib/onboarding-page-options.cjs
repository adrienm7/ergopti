// tools/lib/onboarding-page-options.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Page Options
 * DESCRIPTION:
 * The optional parts of a first-run wizard page that ask one question of a
 * scope: naming that scope, and two parts of its control that the onboarding
 * catalogue codegen declares from the manifest: starting from the wizard's
 * language, and showing what each choice makes of a typed text. The page draws
 * both (_shared/ui/onboarding/control_example.js).
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { shared } = require('./paths.cjs');

/**
 * Lets a control start from the wizard's language: from the choice of that
 * language, or from the declared fallback when the language has none.
 * @param {object} control Control descriptor.
 * @param {object} declared Its declaration.
 * @param {string} where Error context.
 */
function addLocaleStart(control, declared, where) {
	if (declared.locale_fallback === undefined) return;
	if (!control.choices.some((choice) => choice.value === declared.locale_fallback))
		throw new Error(`${where} locale_fallback is none of its choices`);
	control.locale_fallback = declared.locale_fallback;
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
	const { languages } = JSON.parse(fs.readFileSync(shared(...data.split('/')), 'utf8'));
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

module.exports = { addExamples, addLocaleStart, scopeOfPage };
