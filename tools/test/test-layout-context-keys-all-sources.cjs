// tools/test/test-layout-context-keys-all-sources.cjs

/**
 * ==============================================================================
 * MODULE: Repeat And Magic Keys Of Every Shipped Source
 * DESCRIPTION:
 * Loops over every layout source of the repository (the shipped ones in
 * each registry layout's sources/ folder and the corpus ones the drivers' tests replay) and,
 * for each that has a repeat, skip-repeat or magic key, proves on the three
 * platforms' emulation tables that the key types what the shared definition
 * (LAYOUT_ANALYSIS.contextOutput) says after the text before it: the repeat
 * key the last character, the skip-repeat key the one before it, every magic
 * rule its text after its context (the longest context winning) and the
 * fallback elsewhere; and that the analysis reads the same source, counts the
 * key as used on a text built from its rules, and refuses nothing.
 * A source without such a key is listed (the shipped ones have none today: the
 * ★ of Ergopti+ is a hotstring trigger, not a layout key), and the loop must
 * find at least the fixture that has them, so an empty loop cannot pass.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('#paths');
const { shared } = require('../lib/paths.cjs');
const { loadLayoutSource } = require('../lib/layouts/layout-source.cjs');

const ROOT = path.resolve(__dirname, '../..');
const SOURCE_DIRS = [
	...fs
		.readdirSync(repoPaths.abs('layouts.registry'), { withFileTypes: true })
		.filter((entry) => entry.isDirectory())
		.map((entry) => repoPaths.abs('layouts.registry', entry.name, 'sources'))
		.filter((dir) => fs.existsSync(dir)),
	shared('tests', 'corpus', 'layouts', 'source')
];
const PLATFORMS = ['macos', 'linux', 'windows'];
// The fixture every run must find.
const REQUIRED = 'context_source.toml';
// A text no rule's context ends.
const NEUTRAL = 'Ω';

const Source = loadLayoutSource();
const Engine = Source.emulation;
const sandbox = {};
vm.createContext(sandbox);
for (const file of [
	shared('ui', '_generated', 'key_legend.js'),
	shared('ui', 'layout_analysis', '_generated', 'analysis_data.js'),
	shared('ui', 'layout_analysis', 'analysis_engine.js'),
	shared('ui', 'layout_analysis', 'layout_formats.js')
])
	vm.runInContext(fs.readFileSync(file, 'utf8'), sandbox, { filename: file });
const E = vm.runInContext('LAYOUT_ANALYSIS', sandbox);
const F = vm.runInContext('LAYOUT_FORMATS', sandbox);
const copy = (value) => JSON.parse(JSON.stringify(value));

/** The sources of the repository, with their path. */
function sources() {
	const found = [];
	for (const dir of SOURCE_DIRS)
		for (const name of fs.readdirSync(dir).sort()) {
			if (!name.endsWith('.toml')) continue;
			const text = fs.readFileSync(path.join(dir, name), 'utf8');
			if (!/^format\s*=\s*"ergopti-layout"/m.test(text)) continue;
			found.push({ name, file: path.join(dir, name), text });
		}
	return found;
}

/** The repeat and magic mappings of a source's layers: [{layer, code, action}]. */
function contextKeys(doc) {
	const out = [];
	for (const layer of doc.layers || [])
		for (const [code, mapping] of Object.entries(layer.keys || {})) {
			if (typeof mapping.repeat === 'number')
				out.push({
					layer,
					code,
					// A repeat key may type a text of its own where there is nothing to repeat.
					action:
						typeof mapping.text === 'string'
							? { repeat: mapping.repeat, text: mapping.text }
							: { repeat: mapping.repeat }
				});
			if (typeof mapping.magic === 'string')
				out.push({
					layer,
					code,
					// A magic key may type a text of its own where no rule applies (the ★ key).
					action:
						typeof mapping.text === 'string'
							? { magic: mapping.magic, text: mapping.text }
							: { magic: mapping.magic }
				});
		}
	return out;
}

/** The magic tables of a source in the analysis's shape. */
function tablesOf(doc) {
	const out = {};
	for (const table of doc.magic || [])
		out[table.id] = {
			rules: table.rules,
			fallback: typeof table.fallback === 'string' ? table.fallback : ''
		};
	return out;
}

/** The text a press types, from the engine's actions ('' when it types nothing). */
function pressed(table, code, held, before) {
	const session = Engine.newSession(Engine.compile(table));
	const result = Engine.press(session, code, held, 0, before);
	assert.equal(result.consumed, true, `${code} is taken by the emulation`);
	return result.actions
		.map((action) => {
			assert.equal(action.type, 'text', `${code} types text`);
			return action.text;
		})
		.join('');
}

const listed = [];
let proven = 0;
let required = false;
for (const entry of sources()) {
	const doc = Source.read(entry.text);
	const keys = contextKeys(doc);
	if (keys.length === 0) {
		listed.push(entry.name);
		continue;
	}
	if (entry.name === REQUIRED) required = true;
	const tables = tablesOf(doc);
	const where = (extra) => `${entry.name}: ${extra}`;

	// The three platforms' tables hold every key, and the engines type what the
	// shared definition says after each context.
	for (const platform of PLATFORMS) {
		const table = JSON.parse(JSON.stringify(Source.compileEmulation(doc, { platform })));
		assert.deepEqual(
			table.not_emulated,
			[],
			where(`${platform}: every repeat and magic key is emulated`)
		);
		for (const { layer, code, action } of keys) {
			const held = layer.required.slice();
			const check = (before, expected) => {
				assert.equal(
					E.contextOutput(action, tables, before),
					expected,
					where(`the shared definition after ${JSON.stringify(before)}`)
				);
				assert.equal(
					pressed(table, code, held, before),
					expected,
					where(`${platform}: ${code} (${JSON.stringify(action)}) after ${JSON.stringify(before)}`)
				);
				proven++;
			};
			if (action.repeat !== undefined) {
				// The last character, the one before it, nothing before any text;
				// a character outside the basic plane whole.
				const nothing = action.text !== undefined ? action.text : '';
				check('', nothing);
				check('xy', action.repeat === 1 ? 'y' : 'x');
				check('a😀', action.repeat === 1 ? '😀' : 'a');
				if (action.repeat === 2) check('a', nothing);
				continue;
			}
			const rules = tables[action.magic].rules;
			const longest = (before) =>
				rules
					.filter((rule) => before.endsWith(rule.after))
					.sort((a, b) => b.after.length - a.after.length)[0];
			for (const rule of rules) {
				const before = 'zz' + rule.after;
				// The rule that wins is the longest context the text ends with.
				const winner = longest(before);
				check(before, winner.types);
				if (winner === rule) assert.equal(winner.types, rule.types, where('a rule types its text'));
			}
			assert.equal(
				rules.some((rule) => NEUTRAL.endsWith(rule.after)),
				false,
				where(`a rule follows ${NEUTRAL}, the neutral context`)
			);
			const elsewhere = action.text !== undefined ? action.text : tables[action.magic].fallback;
			check('', elsewhere);
			check(NEUTRAL, elsewhere);
		}
	}

	// The analysis reads the same source: a layout of QWERTY's letters with the
	// keys in place, a text built from the rules, and the keys counted as used.
	const qwerty = E.libraryLayouts().find((layout) => layout.id === 'qwerty');
	const layout = copy(qwerty);
	layout.id = `${entry.name}_context`;
	const context = F.contextFromSource(doc, layout);
	assert.notEqual(context, null, where('the analysis reads its repeat and magic keys'));
	for (const code of Object.keys(context.context)) layout.rows[code] = [null, null, null, null];
	Object.assign(layout, context);
	let text = '';
	for (const { action } of keys) {
		if (action.repeat !== undefined) text += 'aa bb cc dd ee '.repeat(8);
		else
			for (const rule of tables[action.magic].rules)
				text += `${('x' + rule.after + rule.types + ' ').repeat(6)}`;
	}
	const measured = E.measure(layout, E.ngramsFromText(text), { keyboard: 'iso' });
	assert.ok(
		measured.metrics.context_key_usage > 0,
		where(`the analysis counts the keys as used (${measured.metrics.context_key_usage})`)
	);
	proven++;
}

assert.ok(required, `the loop found no ${REQUIRED}: it would prove nothing`);
assert.ok(proven >= 50, `only ${proven} proofs`);
console.log(
	`test-layout-context-keys-all-sources: OK (${proven} proofs; sources without such keys: ${listed.length})`
);
