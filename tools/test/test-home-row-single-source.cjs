// tools/test/test-home-row-single-source.cjs

/**
 * ==============================================================================
 * MODULE: One Board For The Home Row Modifiers
 * DESCRIPTION:
 * The home row keys, the hands, the ready-made orders and the bounds of the
 * times are declared once, in home_row.toml. The JSON Schema of tap_hold.toml is
 * written by hand and repeats them, so an editor can refuse a value before the
 * driver does; a new order or bound that missed it would mark a good file wrong.
 *
 * WHAT IS CHECKED:
 * 1. The schema accepts exactly the board's fields, bounds, orders and keys.
 * 2. The board stands on its own: each default is within its bounds, a key has
 *    one hand, a finger's key is under its hand, an order has one modifier per
 *    finger and each system starts with an order that exists.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { parse } = require('smol-toml');
const { shared } = require('../lib/paths.cjs');

const board = parse(fs.readFileSync(shared('tap_hold/data/home_row.toml'), 'utf8'));
const document = JSON.parse(
	fs.readFileSync(shared('settings/data/config_schema/tap_hold.schema.json'), 'utf8')
);
const schema = document.properties.home_row.properties;

const errors = [];
const sorted = (list) => [...list].sort();
const same = (what, got, wanted) => {
	if (JSON.stringify(got) !== JSON.stringify(wanted)) {
		errors.push(`${what}: ${JSON.stringify(got)}, not ${JSON.stringify(wanted)}`);
	}
};

const fingers = [...board.fingers.left, ...board.fingers.right];
same(
	'schema fields',
	sorted(Object.keys(schema)),
	sorted([...Object.keys(board.defaults), 'preset', 'keys', 'hands'])
);
same('schema orders', sorted(schema.preset.enum), sorted(Object.keys(board.presets)));
same('schema keys', sorted(Object.keys(schema.keys.properties)), sorted(fingers));
same('schema modifiers', sorted(document.$defs.home_row_modifier.enum), [
	'',
	...sorted(board.modifiers.order)
]);
for (const [name, [low, high]] of Object.entries(board.bounds)) {
	same(`schema bounds of ${name}`, [schema[name].minimum, schema[name].maximum], [low, high]);
	if (!(board.defaults[name] >= low && board.defaults[name] <= high)) {
		errors.push(`the default of ${name} is out of its bounds`);
	}
}

const typed = [...board.hands.left, ...board.hands.right];
if (new Set(typed).size !== typed.length) errors.push('a key is under both hands');
for (const hand of ['left', 'right']) {
	for (const key of board.fingers[hand]) {
		if (!board.hands[hand].includes(key)) errors.push(`${key} is not under the ${hand} hand`);
	}
}
for (const [name, order] of Object.entries(board.presets)) {
	same(`the modifiers of ${name}`, sorted(order), sorted(board.modifiers.order));
}
for (const [system, name] of Object.entries(board.default_preset)) {
	if (!board.presets[name]) errors.push(`${system} starts with ${name}, which is no order`);
}

if (errors.length > 0) {
	console.error('[home-row] home_row.toml and what repeats it disagree:');
	for (const error of errors) console.error(`  - ${error}`);
	process.exit(1);
}
console.log(`[home-row] OK: ${fingers.length} keys, ${Object.keys(board.presets).length} orders.`);
