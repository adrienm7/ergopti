// tools/build/site/gen-keyboard-web-layers.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Web Navigation Layer Generator
 * DESCRIPTION:
 * Writes @ergopti/keyboard-web _generated/web/nav_layers.js: Ergopti's
 * recommended layer file (layers.recommended.toml) resolved for each OS by the
 * JavaScript reference loader ({tools.lib}/layouts/keymap-layers.cjs), with each
 * resolution's canonical text form and the editor group and label key of the
 * vocabulary action it comes from (layer_actions.toml).
 *
 * FEATURES & RATIONALE:
 * 1. No second loader: the resolutions are exactly what keymap-layers.cjs
 *    returns, the loader the shared keymap_layers corpus holds to the Lua and
 *    AutoHotkey ones. The browser reads this projection, never the TOML.
 * 2. Labels are locale keys, by the layer editor's rule
 *    (codegen-layer-editor-data-js.cjs): a catalogue action reads its
 *    sg_actions.<id> label, any other layer_actions.<id>.
 * 3. Fail fast: a recommended file that does not load cleanly on one OS, or an
 *    action without a declared group, stops the build.
 *
 * USAGE:
 *     node {tools.build}/site/gen-keyboard-web-layers.cjs
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const repoPaths = require('../../lib/repo-paths.cjs');
const Layers = require('../../lib/layouts/keymap-layers.cjs');

// ============================
// ======= 1/ Constants =======
// ============================

const OUT = repoPaths.abs(
	'packages',
	'features',
	'keyboard-web',
	'_generated',
	'web',
	'nav_layers.js'
);
/** This generator, as the header of its output names it. */
const SCRIPT = repoPaths.rel('tools.build', 'site', path.basename(__filename));
/** The reference loader that resolves the layers. */
const LOADER = repoPaths.rel('tools.lib', 'layouts/keymap-layers.cjs');

// ============================
// ======= 2/ Projection ======
// ============================

/** Repository-relative POSIX path of an absolute one, for the header. */
function rel(file) {
	return path.relative(repoPaths.REPO_ROOT, file).split(path.sep).join('/');
}

/**
 * The vocabulary actions with their editor group and label key.
 * @param {object} vocabulary Parsed layer_actions.toml.
 * @returns {Record<string, {group: string, label_key: string, repeatable: boolean}>}
 */
function projectActions(vocabulary) {
	const groups = vocabulary.editor.groups;
	const out = {};
	for (const [id, action] of Object.entries(vocabulary.actions)) {
		if (!groups.includes(action.group))
			throw new Error(`[actions.${id}].group ${JSON.stringify(action.group)} is not declared`);
		out[id] = {
			group: action.group,
			label_key: action.catalogue === true ? `sg_actions.${id}` : `layer_actions.${id}`,
			repeatable: action.repeatable === true
		};
	}
	return out;
}

/**
 * The recommended layers resolved for each OS, each resolution as the loader
 * returns it plus its canonical text form.
 * @returns {object} The projection.
 */
function project() {
	const ctx = Layers.loadContext();
	const text = fs.readFileSync(Layers.RECOMMENDED_PATH, 'utf8');
	const byOs = {};
	for (const os of ctx.platforms) {
		const result = Layers.loadLayers(text, os, ctx);
		if (!result.ok)
			throw new Error(
				`layers.recommended.toml does not load on ${os}: ${result.errors.map(Layers.errorSignature).join(', ')}`
			);
		byOs[os] = {};
		for (const [layerId, bindings] of Object.entries(result.layers)) {
			byOs[os][layerId] = {};
			for (const [code, resolution] of Object.entries(bindings))
				byOs[os][layerId][code] = {
					canonical: Layers.formatResolution(resolution),
					...resolution
				};
		}
	}
	return {
		platforms: ctx.platforms,
		groups: ctx.vocabulary.editor.groups,
		actions: projectActions(ctx.vocabulary),
		layers: byOs
	};
}

/**
 * Renders the projection with one binding per line, so a diff names the key.
 * @param {object} projection From project().
 * @returns {string} A JavaScript object literal.
 */
function render(projection) {
	const { layers, ...rest } = projection;
	const head = JSON.stringify(rest, null, '\t').replace(/\n}$/, ',');
	const oses = Object.entries(layers).map(([os, byLayer]) => {
		const inner = Object.entries(byLayer).map(([layerId, bindings]) => {
			const lines = Object.entries(bindings).map(
				([code, r]) => `\t\t\t\t${JSON.stringify(code)}: ${JSON.stringify(r)}`
			);
			return `\t\t\t${JSON.stringify(layerId)}: {\n${lines.join(',\n')}\n\t\t\t}`;
		});
		return `\t\t${JSON.stringify(os)}: {\n${inner.join(',\n')}\n\t\t}`;
	});
	return `${head}\n\t"layers": {\n${oses.join(',\n')}\n\t}\n}`;
}

/**
 * Builds the output in memory.
 * @returns {Record<string, string>} Absolute output path -> file text.
 */
function build() {
	const text =
		`// ${rel(OUT)}\n\n` +
		'// ==========================================\n' +
		'// AUTO-GENERATED — do not edit manually\n' +
		`// Source: ${rel(Layers.RECOMMENDED_PATH)}\n` +
		`// Source: ${rel(Layers.VOCABULARY_PATH)}\n` +
		`// Source: ${rel(Layers.REGISTRY_PATH)}\n` +
		`// Run: node ${SCRIPT}\n` +
		'// ==========================================\n\n' +
		`// The recommended layers per OS as ${LOADER} resolves them:\n` +
		'// layers.<os>.<layer>.<KeyboardEvent.code> = { canonical, kind, ... }.\n' +
		`export const NAV_LAYERS = ${render(project())};\n`;
	return { [OUT]: text };
}

module.exports = { build, project, OUT };

if (require.main === module) {
	for (const [out, text] of Object.entries(build())) {
		fs.mkdirSync(path.dirname(out), { recursive: true });
		fs.writeFileSync(out, text, 'utf8');
		console.log(`[gen] ${rel(out)}`);
	}
}
