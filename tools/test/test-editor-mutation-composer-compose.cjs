// tools/test/test-editor-mutation-composer-compose.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Layer Composition Tests
 * DESCRIPTION:
 * Holds composer_model.js to {editor}/docs/layout-composer.md: the composition
 * of layers, shortcuts, the Caps level and the dead keys.
 *
 * FEATURES & RATIONALE:
 * 1. Small hand-written sources and key tables, so an expected layout can be
 *    checked against the documented rules by eye.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	Composer,
	text,
	dead,
	source,
	cellsOf,
	tableOf,
	declare,
	out
} = require('./lib/editor-mutation-composer-build.cjs');

// ==================================
// ======= 1/ Layers composed =======
// ==================================

{
	const sources = {
		one: source({
			KeyA: cellsOf(text('a'), text('A'), text('æ'), text('Æ'), text('q')),
			KeyB: cellsOf(text('b'), text('B'), null, null, text('w'))
		}),
		two: source({ KeyA: cellsOf(text('α'), text('Α'), text('1'), text('2'), text('3')) })
	};
	const table = tableOf(['KeyA', 'KeyB', 'KeyC']);
	const layout = Composer.compose(
		declare({
			layers: {
				base: { source: 'one' },
				shift: { source: 'two' },
				altgr: { source: 'two', layer: 'shift_altgr' }
			},
			shortcuts: {
				default: { source: 'one', layer: 'command' },
				ctrl: { source: 'two' }
			}
		}),
		sources,
		table
	);
	const nothingAt = {
		base: null,
		shift: null,
		caps: null,
		altgr: null,
		shift_altgr: null,
		meta: null,
		ctrl: null,
		alt: null
	};
	// The number-row state has its own section.
	delete layout.rows;
	assert.deepEqual(layout, {
		name: 'Test',
		convention: 'iso',
		keys: {
			KeyA: {
				base: out('a'),
				shift: out('Α'),
				caps: out('Α'),
				altgr: out('2'),
				shift_altgr: null,
				meta: out('q'),
				ctrl: out('α'),
				alt: out('q')
			},
			// The second source has no KeyB: Caps keeps the base letter.
			KeyB: { ...nothingAt, base: out('b'), caps: out('b'), meta: out('w'), alt: out('w') },
			KeyC: nothingAt
		},
		actions: {},
		terminators: {},
		problems: []
	});
	// Without shortcuts every chord follows the composed base layer.
	const plain = Composer.compose(
		declare({ overrides: { base: { KeyA: 'x' }, meta: { KeyB: null } } }),
		sources,
		table
	);
	assert.deepEqual(plain.keys.KeyA, {
		...nothingAt,
		base: out('x'),
		caps: out('x'),
		meta: out('x'),
		ctrl: out('x'),
		alt: out('x')
	});
	assert.equal(plain.keys.KeyB.meta, null);
	assert.deepEqual(plain.keys.KeyB.ctrl, out('b'));
}

// ---- The derived Caps level ----
{
	const sources = {
		one: source(
			{
				KeyA: cellsOf(text('é'), text('2')),
				KeyB: cellsOf(text(';'), text(':')),
				KeyC: cellsOf(text('c'), dead('d')),
				KeyD: cellsOf(dead('d'), text('D')),
				KeyE: cellsOf(null, text('E'))
			},
			{ actions: { d: { none: { output: '', next: 'x' } } } }
		)
	};
	const layout = Composer.compose(
		declare({
			layers: { base: { source: 'one' }, shift: { source: 'one' } },
			overrides: { caps: { KeyE: 'É' } }
		}),
		sources,
		tableOf(['KeyA', 'KeyB', 'KeyC', 'KeyD', 'KeyE'])
	);
	assert.deepEqual(
		Object.values(layout.keys).map((cells) => cells.caps),
		[out('2'), out(';'), out('c'), { action: 'one__d' }, out('É')]
	);
}

// =====================================
// ======= 2/ Dead keys composed =======
// =====================================

{
	const accents = source(
		{
			KeyA: cellsOf(dead('acute'), dead('acute')),
			KeyB: cellsOf(dead('lonely'), null)
		},
		{
			actions: {
				acute: {
					none: { output: '', next: 'acute' },
					grave: { output: '`', next: '' },
					acute: { output: '´', next: 'double' }
				},
				lonely: { none: { output: '', next: 'lonely' } },
				unused: { none: { output: '', next: 'unused' } }
			},
			terminators: { acute: '´', lonely: '?', unused: '!', '': 'nothing' },
			compositions: {
				acute: {
					e: { output: 'é', next: '' },
					b: { output: '', next: 'loop' },
					z: { output: 'ź', next: '' },
					w: { output: 'ẃ', next: '' },
					fi: { output: 'ﬁ', next: '' }
				},
				double: { e: { output: 'ő', next: '' } },
				// A state that leads back to itself ends all the same.
				loop: { b: { output: 'β', next: 'loop' } },
				grave: { e: { output: 'è', next: '' } },
				'': { e: { output: 'no', next: '' } }
			}
		}
	);
	const letters = source({
		KeyC: cellsOf(text('fi'), text('e')),
		KeyD: cellsOf(text('b'), text('n'))
	});
	const table = tableOf(['KeyA', 'KeyB', 'KeyC', 'KeyD']);
	const declaration = declare({
		layers: { base: { source: 'letters' }, shift: { source: 'letters' } },
		overrides: {
			base: {
				KeyA: { copy: { source: 'accents', key: 'KeyA', layer: 'base' } },
				KeyB: { copy: { source: 'accents', key: 'KeyB', layer: 'base' } }
			},
			// A character only Caps types composes; one only a chord types does not.
			caps: { KeyD: 'w' },
			ctrl: {
				KeyC: 'z',
				KeyD: 'e',
				KeyB: { copy: { source: 'accents', key: 'KeyA', layer: 'base' } }
			}
		}
	});
	const layout = Composer.compose(declaration, { letters, accents }, table);
	assert.deepEqual(layout.problems, []);
	assert.deepEqual(layout.actions, {
		accents__acute: {
			none: { output: '', next: 'accents__acute' },
			accents__grave: { output: '`', next: '' },
			accents__acute: { output: '´', next: 'accents__double' }
		},
		accents__lonely: { none: { output: '', next: 'accents__lonely' } },
		c_0062: {
			none: { output: 'b', next: '' },
			accents__acute: { output: '', next: 'accents__loop' },
			accents__loop: { output: 'β', next: 'accents__loop' }
		},
		c_0065: {
			none: { output: 'e', next: '' },
			accents__acute: { output: 'é', next: '' },
			accents__double: { output: 'ő', next: '' }
		},
		c_0066_0069: {
			none: { output: 'fi', next: '' },
			accents__acute: { output: 'ﬁ', next: '' }
		},
		c_0077: { none: { output: 'w', next: '' }, accents__acute: { output: 'ẃ', next: '' } }
	});
	// The character actions come in character order, whatever key types them.
	assert.deepEqual(Object.keys(layout.actions).slice(2), [
		'c_0062',
		'c_0065',
		'c_0066_0069',
		'c_0077'
	]);
	assert.deepEqual(layout.terminators, { accents__acute: '´', accents__lonely: '?' });
	assert.deepEqual(layout.keys, {
		KeyA: {
			base: { action: 'accents__acute' },
			shift: null,
			caps: { action: 'accents__acute' },
			altgr: null,
			shift_altgr: null,
			// A dead key in a chord types nothing.
			meta: null,
			ctrl: null,
			alt: null
		},
		KeyB: {
			base: { action: 'accents__lonely' },
			shift: null,
			caps: { action: 'accents__lonely' },
			altgr: null,
			shift_altgr: null,
			meta: null,
			ctrl: null,
			alt: null
		},
		KeyC: {
			base: { action: 'c_0066_0069' },
			shift: { action: 'c_0065' },
			caps: { action: 'c_0065' },
			altgr: null,
			shift_altgr: null,
			meta: out('fi'),
			ctrl: out('z'),
			alt: out('fi')
		},
		KeyD: {
			base: { action: 'c_0062' },
			shift: out('n'),
			caps: { action: 'c_0077' },
			altgr: null,
			shift_altgr: null,
			meta: out('b'),
			ctrl: out('e'),
			alt: out('b')
		}
	});
}

// ---- A text spelled like a script word is only a text ----
{
	const machinery = {
		actions: { d: { none: { output: '', next: 'd' } } },
		compositions: { d: { undefined: { output: 'U', next: '' } } }
	};
	const build = (cells) =>
		Composer.compose(declare(), { one: source(cells, machinery) }, tableOf(Object.keys(cells)));
	assert.deepEqual(build({ KeyA: cellsOf(dead('d')) }).actions, {
		one__d: { none: { output: '', next: 'one__d' } }
	});
	const layout = build({ KeyA: cellsOf(dead('d')), KeyB: cellsOf(text('undefined')) });
	assert.deepEqual(layout.keys.KeyA.base, { action: 'one__d' });
	assert.equal(layout.actions[layout.keys.KeyB.base.action].one__d.output, 'U');
}

// ---- Two sources whose ids and states join to the same text ----
{
	const deadSource = (state, made) =>
		source(
			{ KeyA: cellsOf(dead('d')), KeyB: cellsOf(dead('d')) },
			{
				actions: { d: { none: { output: '', next: state } } },
				terminators: { [state]: made },
				compositions: { [state]: { e: { output: made, next: '' } } }
			}
		);
	const layout = Composer.compose(
		declare({
			layers: { base: { source: 'a' }, shift: { source: 'ab', layer: 'base' } },
			overrides: { base: { KeyB: 'e' } }
		}),
		{ a: deadSource('bc', '1'), ab: deadSource('c', '2') },
		tableOf(['KeyA', 'KeyB'])
	);
	assert.deepEqual(layout.terminators, { a__bc: '1', ab__c: '2' });
	assert.deepEqual(layout.actions.c_0065, {
		none: { output: 'e', next: '' },
		a__bc: { output: '1', next: '' },
		ab__c: { output: '2', next: '' }
	});
}

// ---- A later source does not change the dead key an earlier one placed ----
{
	const deadSource = (action, state, terminator) =>
		source(
			{ KeyA: cellsOf(dead(action)) },
			{
				actions: { [action]: { none: { output: '', next: state } } },
				terminators: { [state]: terminator }
			}
		);
	const layout = Composer.compose(
		declare({
			layers: { base: { source: 'a' }, shift: { source: 'a__b', layer: 'base' } },
			overrides: { caps: { KeyA: null } }
		}),
		{ a: deadSource('b__c', 'first', '1'), a__b: deadSource('c', 'second', '2') },
		tableOf(['KeyA'])
	);
	const entered = layout.actions[layout.keys.KeyA.base.action].none.next;
	assert.equal(layout.terminators[entered], '1');
}

console.log('test-editor-mutation-composer-compose: OK');
