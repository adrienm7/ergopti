// tools/codegen/actions/codegen-tap-dance-schema.cjs

/**
 * ==============================================================================
 * MODULE: Tap-Dance Schema Codegen
 * DESCRIPTION:
 * Regenerates the tap-dance properties of `tap_hold.schema.json` from
 * [tap_dance] of the shared file spec, so the JSON Schema accepts exactly the
 * counts the drivers accept and holds no maximum of its own.
 *
 * FEATURES & RATIONALE:
 * 1. One source: the names and their number come from {tools.lib}/features/tap-dance-fields.cjs.
 * 2. Text splice: the generated properties are the run of lines between
 *    `hold_layer` and `hold_modifier`; the rest of the file stays hand-written.
 * 3. Check mode: the single-source gate compares generate() with the file.
 *
 * USAGE:  node {tools.codegen}/actions/codegen-tap-dance-schema.cjs
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { shared } = require('../../lib/paths.cjs');
const { load } = require('../../lib/features/tap-dance-fields.cjs');

const SCHEMA = shared('settings/data/config_schema/tap_hold.schema.json');

const INDENT = '\t\t\t\t';
const BEFORE = `${INDENT}"hold_layer": {`;
const AFTER = `${INDENT}"hold_modifier": {`;
const CLOSE = `\n${INDENT}},\n`;

/**
 * One generated string property.
 * @param {string} field Field name.
 * @param {string} description Its description.
 * @returns {string}
 */
function property(field, description) {
	return (
		`${INDENT}"${field}": {\n${INDENT}\t"type": "string",\n` +
		`${INDENT}\t"description": ${JSON.stringify(description)}${CLOSE}`
	);
}

/**
 * The generated properties, in the order the menu draws them.
 * @param {ReturnType<typeof load>} fields
 * @returns {string}
 */
function buildBlock(fields) {
	const tap = [...fields.taps].map(([taps, field]) =>
		property(
			field,
			`Tap dance: the action of ${taps} quick taps, what tap_action takes. Absent or empty: that count types the single tap that many times. A key with no tap-dance field never waits for a second tap.`
		)
	);
	const hold = [...fields.holds].map(([taps, field]) =>
		property(
			field,
			`Tap dance: the hold after ${taps} quick tap(s), a hold-picker id (a modifier combination such as ctrl+shift, or a layer such as nav) or a tap action run once when the hold starts.`
		)
	);
	return [...tap, ...hold].join('');
}

/**
 * The schema text the shared constant implies.
 * @returns {{current: string, next: string}}
 */
function generate() {
	const current = fs.readFileSync(SCHEMA, 'utf8');
	const layer = current.indexOf(BEFORE);
	const start = current.indexOf(CLOSE, layer) + CLOSE.length;
	const end = current.indexOf(AFTER, start);
	if (layer < 0 || end < 0)
		throw new Error('tap_hold.schema.json: hold_layer and hold_modifier bound the tap-dance block');
	const next = current.slice(0, start) + buildBlock(load()) + current.slice(end);
	JSON.parse(next);
	return { current, next };
}

if (require.main === module) {
	const { current, next } = generate();
	if (current !== next) fs.writeFileSync(SCHEMA, next);
	console.log(current === next ? 'tap_hold.schema.json is current.' : 'wrote tap_hold.schema.json');
}

module.exports = { generate };
