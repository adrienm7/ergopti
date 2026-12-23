// tools/test/support/theme-tokens.cjs

/**
 * ==============================================================================
 * MODULE: Theme Tokens Test Support
 * DESCRIPTION:
 * Gives a vm context what _shared/ui/theme_tokens.js reads in a page: a document
 * element whose computed style answers the custom properties of theme.css, as the
 * browser does for the light appearance. Tests that run a page script which draws
 * colours call installThemeTokens(context) before loading that script.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const UI = path.resolve(__dirname, '../../../apps/ergoptia/src/_shared/ui');

/** Reads the light custom properties of theme.css and of the generated scale its looks read. */
function themeProperties() {
	const css = ['theme.css', path.join('_generated', 'theme_scale.css')]
		.map((sheet) => fs.readFileSync(path.join(UI, sheet), 'utf8'))
		.join('\n')
		.replace(/\/\*[\s\S]*?\*\//g, '');
	const properties = new Map();
	for (const block of css.matchAll(/:root\s*\{([^}]*)\}/g)) {
		for (const match of block[1].matchAll(/(--(?:theme|scale)-[\w-]+)\s*:\s*([^;]+);/g)) {
			if (!properties.has(match[1])) properties.set(match[1], match[2].trim());
		}
	}
	return properties;
}

/**
 * A custom property as a computed style answers it: its var() references replaced.
 * @param {Map<string, string>} properties Each property name and its declared value.
 * @param {string} name
 * @returns {string} The value, or '' for a property nobody declares.
 */
function computedProperty(properties, name) {
	const value = properties.get(name) ?? '';
	return value.replace(/var\((--[\w-]+)\)/g, (_, reference) => {
		if (!properties.has(reference)) throw new Error(`${name} reads ${reference}, declared nowhere`);
		return computedProperty(properties, reference);
	});
}

/**
 * Installs getComputedStyle, document.documentElement and ThemeTokens in a context.
 * @param {object} context A vm context (already created with vm.createContext).
 * @returns {object} The context.
 */
function installThemeTokens(context) {
	const properties = themeProperties();
	context.document = context.document || {};
	context.document.documentElement = context.document.documentElement || {};
	context.getComputedStyle = () => ({
		getPropertyValue: (name) =>
			properties.has(name) ? ` ${computedProperty(properties, name)} ` : ''
	});
	vm.runInContext(fs.readFileSync(path.join(UI, 'theme_tokens.js'), 'utf8'), context, {
		filename: 'theme_tokens.js'
	});
	return context;
}

module.exports = { computedProperty, installThemeTokens, themeProperties };
