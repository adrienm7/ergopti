// packages/analysis/analyzer/tests/common/unit/compile/context.test.cjs

/**
 * ==============================================================================
 * MODULE: Analysis Compile, Repeat And Magic Keys
 * DESCRIPTION:
 * What compileWays() says of a layout's repeat and magic keys (`context`), on
 * hand-made layouts, and contextTextRules()'s list of the magic rules that
 * type a text of several characters.
 *
 * WHAT IS CHECKED:
 * 1. Keys: each key on each level its board can press, as a way of one key,
 *    never a way of a character.
 * 2. Outputs: the characters the keys can type (any for a repeat key).
 * 3. Texts: the rules that type a text, merged by context and text, with the
 *    keys that type each and the contexts a fallback does not cover.
 * 4. contextTextRules(): the same rules as a flat list by table.
 * 5. Tables: a text a magic key types is one token, as the text typed with it
 *    reads; a repeat key takes the share of each triple it types.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { layoutOf } = require('../lib/analysis_compile_layouts.cjs');

const check = createChecks('compile: context');
const { engine } = loadAnalysis();
const ISO = engine.keyboard('iso');
const index = (code) => ISO.index.get(code);

/**
 * The context part of a compile.
 * @param {object} context - Code → actions by level (the missing ones null).
 * @param {object} [magic] - Table id → {rules, fallback?}.
 * @param {object} [more] - Other fields of the layout (rows, levels…).
 * @param {Set<string>|null} [missing] - Codes absent from the form factor.
 * @returns {object|null}
 */
function contextOf(context, magic, more = {}, missing = null) {
	// The actions are laid out by level as cells are.
	const { rows: full } = layoutOf(context, {}, { levels: more.levels });
	const layout = engine.layoutFromRows({ id: 'test', rows: {}, context: full, magic, ...more });
	return engine.compileWays(layout, ISO, missing).context;
}

const REPEAT = { repeat: 1 };
const REPEAT_2 = { repeat: 2 };

// ========================
// ======= 1/ Keys =======
// ========================

check('each repeat or magic key gives one marked way per level it is on', () => {
	const magic = { star: { rules: [{ after: 'a', types: 'b' }] } };
	const context = contextOf({ KeyS: [REPEAT, null, null, { magic: 'star' }] }, magic);
	assert.deepEqual(context.keys, [
		{
			code: 'KeyS',
			layer: 0,
			action: REPEAT,
			way: {
				keys: [index('KeyS')],
				layers: [0],
				shift: 0,
				altgr: 0,
				held: [],
				dead: false,
				cost: 1,
				level: 'base',
				context: 'repeat'
			}
		},
		{
			code: 'KeyS',
			layer: 3,
			action: { magic: 'star' },
			way: {
				keys: [index('KeyS')],
				layers: [3],
				shift: 1,
				altgr: 1,
				held: [index('AltRight')],
				dead: false,
				// A press, Shift and AltGr.
				cost: 2,
				level: 'shift_altgr',
				context: 'magic'
			}
		}
	]);
	assert.equal(context.magic.star, magic.star);
});

check('the keys are listed by code, without those the board or the form lacks', () => {
	const codes = (context) => context.keys.map((key) => key.code);
	const rows = { KeyS: [REPEAT], KeyA: [REPEAT_2], IntlYen: [REPEAT], KeyD: [null, REPEAT] };
	assert.deepEqual(codes(contextOf(rows)), ['KeyA', 'KeyD', 'KeyS']);
	assert.deepEqual(codes(contextOf(rows, undefined, {}, new Set(['KeyA']))), ['KeyD', 'KeyS']);
	assert.equal(contextOf(rows, undefined, {}, new Set(['KeyA', 'KeyD', 'KeyS'])), null);
	assert.equal(contextOf({ IntlYen: [REPEAT] }), null);
});

check('a repeat or magic key is a way of no character', () => {
	const layout = engine.layoutFromRows({
		id: 'test',
		rows: { KeyA: ['a', null, null, null] },
		context: { KeyS: [{ magic: 'star' }, null, null, null] },
		magic: { star: { rules: [{ after: 'a', types: 'b' }] } }
	});
	const compiled = engine.compileWays(layout, ISO, null);
	assert.deepEqual([...compiled.ways.keys()], ['a']);
	assert.equal(compiled.distinct, 1);
	const plain = engine.layoutFromRows({ id: 'plain', rows: layout.rows });
	assert.equal(engine.compileWays(plain, ISO, null).context, null);
});

check('a level whose modifier the board has no key for holds no such key', () => {
	const more = {
		levels: [
			{ id: 'base' },
			{ id: 'shift', shift: true },
			{ id: 'altgr', hold: ['altgr'] },
			{ id: 'shift_altgr', shift: true, hold: ['altgr'] },
			{ id: 'mod4', hold: ['altgr', 'mod4'] }
		],
		modifiers: {
			altgr: { label: 'AltGr', for_left_hand: ['AltRight'], for_right_hand: ['AltRight'] },
			// ISO has no Yen key.
			mod4: { label: 'Mod 4', for_left_hand: ['IntlYen'], for_right_hand: ['CapsLock'] }
		}
	};
	const on5 = [null, null, null, null, REPEAT];
	const { keys } = contextOf({ KeyA: on5, KeyJ: on5 }, undefined, more);
	assert.equal(keys.length, 1);
	assert.equal(keys[0].code, 'KeyJ');
	assert.deepEqual(keys[0].way.held, [index('AltRight'), index('CapsLock')]);
	assert.equal(keys[0].way.altgr, 2);
	assert.equal(keys[0].way.cost, 2);
	assert.equal(keys[0].way.level, 'mod4');
});

// ===========================
// ======= 2/ Outputs =======
// ===========================

check('magic keys type the characters of their rules and fallbacks, not the texts', () => {
	const magic = {
		star: {
			rules: [
				{ after: 'a', types: 'b' },
				{ after: 'c', types: 'où' },
				{ after: 'd', types: '😀' }
			],
			fallback: 'f'
		},
		text: { rules: [{ after: 'a', types: 'g' }], fallback: 'long' },
		none: { rules: [{ after: 'a', types: 'h' }], fallback: '' },
		unused: { rules: [{ after: 'a', types: 'z' }] }
	};
	const outputs = (...ids) => [
		...contextOf({ KeyA: ids.map((id) => ({ magic: id })) }, magic).outputs
	];
	assert.deepEqual(outputs('star').sort(), ['b', 'f', '😀'].sort());
	assert.deepEqual(outputs('text'), ['g']);
	assert.deepEqual(outputs('none'), ['h']);
	assert.deepEqual(outputs('text', 'none').sort(), ['g', 'h']);
});

check("a magic key's own text stands in for its table's fallback", () => {
	const magic = { star: { rules: [{ after: 'a', types: 'b' }], fallback: 'f' } };
	const outputs = (text) => [...contextOf({ KeyA: [{ magic: 'star', text }] }, magic).outputs];
	assert.deepEqual(outputs('t'), ['b', 't']);
	assert.deepEqual(outputs('two'), ['b']);
});

check('a repeat key can type any character, whatever the other keys type', () => {
	const magic = { star: { rules: [{ after: 'a', types: 'b' }] } };
	assert.equal(contextOf({ KeyA: [{ magic: 'star' }], KeyS: [REPEAT] }, magic).outputs, null);
	assert.equal(contextOf({ KeyA: [REPEAT], KeyS: [{ magic: 'star' }] }, magic).outputs, null);
});

check('the signature tells apart the actions and the tables', () => {
	const magic = (types) => ({ star: { rules: [{ after: 'a', types }] } });
	const signature = (action, types) => contextOf({ KeyA: [action] }, magic(types)).signature;
	assert.equal(signature({ magic: 'star' }, 'b'), signature({ magic: 'star' }, 'b'));
	const all = [
		signature({ magic: 'star' }, 'b'),
		signature({ magic: 'star' }, 'c'),
		signature({ magic: 'star', text: 'd' }, 'b'),
		signature(REPEAT, 'b'),
		signature(REPEAT_2, 'b')
	];
	assert.equal(new Set(all).size, all.length);
});

// =========================
// ======= 3/ Texts =======
// =========================

check('the rules typing a text are merged by context and text over the keys', () => {
	const magic = {
		one: {
			rules: [
				{ after: 'a', types: 'xy' },
				{ after: 'bc', types: 'xy' },
				{ after: 'd', types: 'z' }
			],
			fallback: 'end'
		},
		two: {
			rules: [
				{ after: 'a', types: 'xy' },
				{ after: 'a!', types: 'xyz' }
			],
			fallback: 'n'
		}
	};
	const context = contextOf(
		{
			// Keys 0 and 1, then 2 and 3.
			KeyA: [REPEAT, { magic: 'one' }],
			KeyS: [{ magic: 'two' }, { magic: 'one' }]
		},
		magic
	);
	const one = ['a', 'bc', 'd'];
	assert.deepEqual(context.texts, [
		// Table two has the same rule: key 2 types it as well.
		{ after: 'a', text: 'xy', keys: [1, 2, 3], others: one },
		{ after: 'bc', text: 'xy', keys: [1, 3], others: one },
		{ after: null, text: 'end', keys: [1, 3], others: one },
		{ after: 'a!', text: 'xyz', keys: [2], others: ['a', 'a!'] }
	]);
});

check("a key's own text is its fallback text; one character or none is no text", () => {
	const magic = {
		star: { rules: [{ after: 'a', types: '😀' }], fallback: 'end' },
		none: { rules: [{ after: 'a', types: 'b' }] }
	};
	const context = contextOf(
		{
			KeyA: [{ magic: 'star', text: 'own' }],
			KeyS: [{ magic: 'star', text: 'n' }],
			KeyD: [{ magic: 'star' }],
			KeyF: [{ magic: 'none' }]
		},
		magic
	);
	// The keys are numbered by code: A, D, F, S.
	assert.deepEqual(context.texts, [
		{ after: null, text: 'own', keys: [0], others: ['a'] },
		{ after: null, text: 'end', keys: [1], others: ['a'] }
	]);
});

// ====================================
// ======= 4/ contextTextRules() =======
// ====================================

check('contextTextRules() lists the rules and fallbacks of several characters by table', () => {
	const magic = {
		one: {
			rules: [
				{ after: 'a', types: 'xy' },
				{ after: 'b', types: 'z' },
				{ after: 'c', types: '😀!' }
			],
			fallback: 'end'
		},
		two: { rules: [{ after: 'a', types: '😀' }], fallback: 'n' },
		three: { rules: [{ after: 'q', types: 'qu' }], fallback: '' },
		four: { rules: [], fallback: undefined }
	};
	assert.deepEqual(engine.contextTextRules({ magic }), [
		{ table: 'one', after: 'a', types: 'xy' },
		{ table: 'one', after: 'c', types: '😀!' },
		{ table: 'one', after: '', types: 'end' },
		{ table: 'three', after: 'q', types: 'qu' }
	]);
	assert.deepEqual(engine.contextTextRules({}), []);
});

// ==========================
// ======= 5/ Tables =======
// ==========================

/** A layout whose magic key, on F, has one rule. */
const magicLayout = (after, types) =>
	layoutOf(
		{ KeyA: ['a'] },
		{},
		{
			context: { KeyF: [{ magic: 'star' }, null, null, null] },
			magic: { star: { rules: [{ after, types }] } }
		}
	);

check('a text the magic key types is one token of the table, its characters none', () => {
	const ngrams = engine.ngramsFromText('abcd');
	const sorted = ({ table }) => ({ uni: table.uni.sort(), bi: table.bi.sort(), tri: table.tri });
	// The token's own name: the text, a separator and the rule's index.
	const token = (text) => `${text}\u0002t0`;
	for (let time = 0; time < 2; time++) {
		// a [bc] d.
		const middle = engine.textRuleTable(magicLayout('a', 'bc'), ngrams);
		const bc = token('bc');
		assert.deepEqual(middle.tokens, new Map([[bc, { text: 'bc', keys: [0] }]]));
		assert.deepEqual(sorted(middle), {
			uni: [
				['a', 1],
				[bc, 1],
				['d', 1]
			],
			bi: [
				['a', bc, 1],
				[bc, 'd', 1]
			],
			tri: [['a', bc, 'd', 1]]
		});
		// a b [cd], on the same counts.
		const end = engine.textRuleTable(magicLayout('b', 'cd'), ngrams);
		const cd = token('cd');
		assert.deepEqual(end.tokens, new Map([[cd, { text: 'cd', keys: [0] }]]));
		assert.deepEqual(sorted(end), {
			uni: [
				['a', 1],
				['b', 1],
				[cd, 1]
			],
			bi: [
				['a', 'b', 1],
				['b', cd, 1]
			],
			tri: [['a', 'b', cd, 1]]
		});
	}
	assert.equal(engine.textRuleTable(magicLayout('a', 'c'), ngrams).tokens.size, 0);
});

check('a repeat key takes its share of the triples of the character it repeats', () => {
	const layout = layoutOf(
		{ KeyA: [null, null, 'a'], KeyD: ['c'], KeyF: ['b'], KeyL: ['z'] },
		{},
		{ context: { KeyJ: [REPEAT, null, null, null] } }
	);
	const text = 'aabz\ncabz';
	// Only the second a follows an a: J types it, where AltGr+a costs more.
	const trace = engine.traceText(layout, text);
	assert.deepEqual(
		trace.keys.map((key) => key.code),
		['KeyA', 'KeyJ', 'KeyF', 'KeyL', 'KeyD', 'KeyA', 'KeyF', 'KeyL']
	);
	assert.equal(trace.unsupported, 0);
	// Hands: L R L R, then L L L R. Of the four triples, A J F and J F L
	// alternate, and D A F turns back in the left hand; « abz » is typed once
	// with J and once with A.
	const { metrics } = engine.analyse(layout, engine.ngramsFromText(text), {});
	assert.equal(metrics.alternation, 50);
	assert.equal(metrics.redirect, 25);
	assert.equal(metrics.context_key_usage, 12.5);
});
