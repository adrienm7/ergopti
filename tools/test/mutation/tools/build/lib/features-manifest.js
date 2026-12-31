// tools/test/mutation/tools/build/lib/features-manifest.js

/**
 * ==============================================================================
 * MODULE: Features Manifest Builder Harness
 * DESCRIPTION:
 * Loads build-features-manifest.js over a manifest given as text and
 * an fs that keeps the writes, so a test reads what the build would write.
 * ==============================================================================
 */

import path from 'node:path';
import url from 'node:url';
import * as toml from 'smol-toml';

import ConfigTemplate from '../../../../../lib/features/config-template-projection.cjs';
import luaText from '../../../../../lib/lua-literal.cjs';
import familyRule from '../../../../../lib/features/feature-family-rule.cjs';
import { FAKE_BUILD, fakeConsole, fakeTextFs, loadScript } from './load-script.js';

const NAME = 'generators/build-features-manifest.js';

/** Where the build reads the manifest, in the fake catalog. */
const MANIFEST = '/catalog/settings/manifest.toml';

/** Every private function the suites call. */
const NAMES = [
	'preprocessManifestSource',
	'loadManifest',
	'flattenFeatures',
	'flattenSections',
	'resolvePlatforms',
	'resolveDefault',
	'resolveRecommended',
	'validate',
	'unavailableFor',
	'ahkLiteral',
	'renderAhkManifest',
	'luaManifestModel',
	'renderLuaManifest',
	'sharedLuaRow',
	'renderSharedLuaData',
	'renderLuaDriverManifest',
	'tomlValueLiteral',
	'driverTemplateSections',
	'renderDriverConfigTemplate',
	'configTemplates',
	'writeOutput',
	'loadFeatureModel',
	'luaDriverManifest',
	'directDriverConfigTemplates'
];

/**
 * Loads the builder.
 * @param {object} [options]
 * @param {string} [options.manifest] The manifest's text.
 * @param {string[]} [options.argv] The process arguments; the default imports the script.
 * @param {object} [options.template] Functions replacing those of the template module.
 * @param {(rows: object[]) => string[]} [options.violations] The family rule.
 * @returns {object} The private functions, with `events` (folders and files) and `lines` (console).
 */
export function loadBuilder({
	manifest = '',
	argv = ['node', '/repo/other.js'],
	template = {},
	violations = familyRule.familyRuleViolations
} = {}) {
	const fs = fakeTextFs({ [MANIFEST]: manifest });
	const console = fakeConsole();
	const { names } = loadScript(NAME, {
		names: NAMES,
		modules: {
			'smol-toml': toml,
			fs,
			path: path.posix,
			url,
			'../../lib/paths.cjs': {
				shared: (...parts) => ['/shared', ...parts].join('/'),
				catalog: (...parts) => ['/catalog', ...parts].join('/'),
				FEATURES_MANIFEST_REL: 'settings/manifest.toml'
			},
			'../../lib/features/configuration-scopes.cjs': {
				normalizeScopes: (scopes) => ({ normalized: scopes })
			},
			'../../lib/_generated/config_keys.cjs': {
				KEY: {
					LAYOUT_ERGOPTI_VARIANT: 'layout.ergopti_variant',
					SHORTCUTS_KEYBOARD: 'shortcuts.keyboard'
				}
			},
			'../../lib/lua-literal.cjs': luaText,
			'../../lib/features/config-template-projection.cjs': { ...ConfigTemplate, ...template },
			'../../lib/features/feature-family-rule.cjs': {
				...familyRule,
				familyRuleViolations: violations
			}
		},
		globals: { console, process: { argv } }
	});
	return { ...names, events: fs.events, lines: console.lines };
}

/** The arguments of a direct run of the builder. */
export const DIRECT_RUN = ['node', `${FAKE_BUILD}/../build/${NAME}`];
