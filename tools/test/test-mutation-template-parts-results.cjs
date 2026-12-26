// tools/test/test-mutation-template-parts-results.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Template Results And Transformations Behavior
 * DESCRIPTION:
 * Entries with several results (hotstring_template_results.js): admission,
 * refusals, draw and one-line preview. The « Transform text » functions
 * (hotstring_template_transform.js): the variable at the caret, what a function
 * adds to it and what it would give on sample values.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const { loadScript } = require('./lib/mutation-template-parts-load.cjs');
const { loadTemplatePage } = require('./lib/hotstring-template-scripts.cjs');

const RESULTS = loadScript('hotstring_template_results.js', 'HOTSTRING_TEMPLATE_RESULTS');
const TRANSFORM = loadScript('hotstring_template_transform.js', 'HOTSTRING_TEMPLATE_TRANSFORM');
const PICKER = loadScript('hotstring_template_picker.js', 'HOTSTRING_TEMPLATE_PICKER');
const page = loadTemplatePage();
const plain = (value) => JSON.parse(JSON.stringify(value));
const registry = plain(page.registry);
const engine = page.Template.create(page.registry);
const model = PICKER.create(registry, engine);
assert.ok(Object.isFrozen(RESULTS) && Object.isFrozen(TRANSFORM));

const compile = (entry, options) => plain(RESULTS.compile(engine, entry, options));
const entry = (output, alternatives, more = {}) => ({
	template: true,
	output,
	alternatives,
	...more
});

/** Which entries are admitted. */
function admission() {
	const two = compile(entry('a', ['b']));
	assert.deepStrictEqual(
		[two.ok, two.pick, two.secret, two.results.length],
		[true, 'choose', false, 2]
	);
	assert.strictEqual(compile(entry('a', ['b'], { pick: 'random' })).pick, 'random');
	assert.strictEqual(compile(entry('a', ['{password:8}'])).secret, true);
	assert.strictEqual(compile(entry('{password:8}', ['b'])).secret, true);
	const max = engine.limits.results_max;
	const many = (count) => Array.from({ length: count }, (_, index) => `x${index}`);
	assert.strictEqual(compile(entry('a', many(max - 1))).results.length, max);

	const refused = (value, reason) =>
		assert.deepStrictEqual(compile(value), { ok: false, reason }, JSON.stringify(value));
	refused({ output: 'a', alternatives: ['b'] }, 'alternatives_without_template');
	refused({ template: 'true', output: 'a', alternatives: ['b'] }, 'alternatives_without_template');
	for (const alternatives of [undefined, 'b', [], [''], [1], ['a'], ['b', 'b'], many(max)])
		refused(entry('a', alternatives), 'bad_alternatives');
	refused(entry('', ['b']), 'bad_alternatives');
	refused(entry(undefined, ['b']), 'bad_alternatives');
	refused(entry('a', ['b'], { pick: 'first' }), 'bad_pick');
}

/** A bad result is named by its place; options reach the engine. */
function refusedResults() {
	assert.deepStrictEqual(compile(entry('a', ['ok', '{nope}'])), {
		ok: false,
		reason: 'unknown_variable',
		pos: 1,
		name: 'nope',
		result: 3
	});
	assert.strictEqual(compile(entry('{nope}', ['b'])).result, 1);
	assert.deepStrictEqual(compile(entry('a', ['{palette:#magickey}'])), {
		ok: false,
		reason: 'not_whole_output',
		pos: 1,
		name: 'palette',
		result: 2
	});
	assert.strictEqual(compile(entry('a', ['{click}']), { os: 'linux' }).ok, false);
	assert.strictEqual(compile(entry('a', ['{click}'])).ok, true);
}

/** The draw never repeats the last result when there is another. */
function draw() {
	const calls = [];
	const pick = (value) => (low, high) => {
		calls.push([low, high]);
		return value;
	};
	assert.strictEqual(RESULTS.draw(1, 1, pick(1)), 1);
	assert.strictEqual(RESULTS.draw(4, undefined, pick(4)), 4);
	assert.strictEqual(RESULTS.draw(4, 5, pick(3)), 3);
	assert.deepStrictEqual(calls.splice(0), [
		[1, 1],
		[1, 4],
		[1, 4]
	]);
	assert.strictEqual(RESULTS.draw(4, 4, pick(3)), 3);
	assert.strictEqual(RESULTS.draw(4, 2, pick(1)), 1);
	assert.strictEqual(RESULTS.draw(4, 2, pick(2)), 3);
	assert.strictEqual(RESULTS.draw(4, 2, pick(3)), 4);
	assert.strictEqual(RESULTS.draw(2, 1, pick(1)), 2);
	assert.deepStrictEqual(calls, [
		[1, 3],
		[1, 3],
		[1, 3],
		[1, 3],
		[1, 1]
	]);
}

/** One line for an operation list. */
function describe() {
	const cases = [
		[[], ''],
		[[{ text: 'a' }, { text: 'b' }], 'ab'],
		[[{ text: 'a\nb\r\nc\td\te' }], 'a↵b↵c⇥d⇥e'],
		[[{ key: 'enter' }, { key: 'tab' }, { key: 'ctrl+v' }], '↵⇥[ctrl+v]'],
		[[{ open: 'https://x.test' }], '[https://x.test]'],
		[[{ workflow: 'w' }], '[w]'],
		[[{ paste: 'p\nq' }], 'p↵q'],
		[[{ wait: 5 }, { beep: true }, { cursor: true }], '']
	];
	for (const [ops, expected] of cases) assert.strictEqual(RESULTS.describe(ops), expected);
}

/** The tag a caret is in or right after. */
function caret() {
	const at = (text, offset) => TRANSFORM.tagAt(text, offset);
	const tag = { from: 3, to: 14, text: '{clipboard}' };
	assert.strictEqual(at('ab {clipboard} cd', 3), null);
	assert.deepStrictEqual(at('ab {clipboard} cd', 4), tag);
	assert.deepStrictEqual(at('ab {clipboard} cd', 14), tag);
	assert.strictEqual(at('ab {clipboard} cd', 15), null);
	assert.strictEqual(at('', 3), null);
	assert.strictEqual(at('ab', 2), null);
	assert.strictEqual(at('{abc', 1), null);
	assert.strictEqual(at('{abc', 3), null);
	assert.strictEqual(at('{{clipboard}}', 5), null);
	assert.strictEqual(at('a{{b', 4), null);
	assert.deepStrictEqual(at('}}{os}', 3), { from: 2, to: 6, text: '{os}' });
	assert.deepStrictEqual(at('a}{os}', 3), { from: 2, to: 6, text: '{os}' });
	assert.deepStrictEqual(at('aa{os}', 4), { from: 2, to: 6, text: '{os}' });
	assert.deepStrictEqual(at('{os}{user}', 6), { from: 4, to: 10, text: '{user}' });
	assert.deepStrictEqual(at('{type:a\\}b}x', 3), { from: 0, to: 11, text: '{type:a\\}b}' });
	assert.deepStrictEqual(at('{type:\\{}', 2), { from: 0, to: 9, text: '{type:\\{}' });
	assert.deepStrictEqual(at('{type:{os}}', 2), { from: 0, to: 11, text: '{type:{os}}' });
}

/** A function added to the variable at the caret, and its sample. */
function transform() {
	const tools = TRANSFORM.create(engine, model);
	assert.ok(Object.isFrozen(tools));
	const filter = (id) => registry.filters.find((item) => item.id === id);
	const text = 'x {clipboard} y';
	assert.deepStrictEqual(tools.add(text, 5, filter('upper'), 'linux'), {
		from: 2,
		to: 13,
		text: '{clipboard|upper}',
		select: [17, 17]
	});
	const truncated = tools.add(text, 5, filter('truncate'), 'linux');
	assert.strictEqual(truncated.text, '{clipboard|truncate:10}');
	assert.strictEqual(truncated.text.slice(...truncated.select), '10');
	assert.deepStrictEqual(truncated.select, [20, 22]);
	// A placeholder that opens the inserted text is still selected.
	const whole = { insert: '|upper', select: '|upper' };
	assert.deepStrictEqual(tools.add(text, 5, whole, 'linux').select, [10, 16]);
	assert.strictEqual(tools.add(text, 1, filter('upper'), 'linux'), null);
	assert.strictEqual(tools.add('{enter}', 3, filter('upper'), 'linux'), null);
	assert.strictEqual(tools.add('{click}', 3, filter('upper'), 'linux'), null);

	assert.deepStrictEqual(tools.sample('{selection}', 3, filter('upper'), 'linux'), {
		before: 'Selected text',
		after: 'SELECTED TEXT'
	});
	assert.strictEqual(tools.sample('plain', 3, filter('upper'), 'linux'), null);
	const missing = '{file:other.txt}';
	assert.strictEqual(tools.sample(missing, 3, filter('upper'), 'linux'), null);
	// The variable alone fails while the changed one would not, and the reverse.
	assert.strictEqual(
		tools.sample(missing, 3, { insert: '|default:z', select: null }, 'linux'),
		null
	);
	assert.strictEqual(tools.sample('{selection}', 3, filter('number'), 'linux'), null);
}

admission();
refusedResults();
draw();
describe();
caret();
transform();
console.log('template results and transformations: admission, draw, preview and caret hold');
