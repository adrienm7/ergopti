// tools/test/tools-codegen/a-g/action-catalogue-validation.test.cjs

/**
 * ==============================================================================
 * MODULE: Action Catalogue Codegen, Registry Validation
 * DESCRIPTION:
 * A declaration the generator does not understand would promise something no
 * driver does, so every refusal of codegen-action-catalogue.cjs is driven here
 * from a small fixture registry: one accepted base, then one broken copy of it
 * per rule.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const toml = require('smol-toml');
const { parseRegistry } = require('../../../codegen/actions/codegen-action-catalogue.cjs');

// ==========================================
// ==========================================
// ======= 1/ Fixture =======================
// ==========================================
// ==========================================

/** A minimal registry that every rule accepts. */
function base() {
	return {
		sg_actions: {
			copy: { platform: 'all' },
			only_hs: {
				platform: 'hs',
				reason_ahk: 'platform_reason.no_1',
				reason_linux: 'platform_reason.no_2'
			}
		},
		ax_actions: { volume: { platform: 'all', scalable: true } },
		sg_order: { items: ['#top', '##sub_1', 'copy', '--', 'only_hs'] },
		ax_order: { items: ['volume'] },
		slots: { single: ['tap'], axis: ['swipe'] }
	};
}

/** Parses the base registry after one edit. */
function parse(edit) {
	const data = base();
	if (edit) edit(data);
	return parseRegistry(toml.stringify(data));
}

/** Asserts that one edit of the base is refused with a message. */
function refuses(edit, pattern) {
	assert.throws(() => parse(edit), pattern);
}

const copy = (fields) => (d) => Object.assign(d.sg_actions.copy, fields);
const onlyHs = (fields) => (d) => Object.assign(d.sg_actions.only_hs, fields);

// ==========================================
// ==========================================
// ======= 2/ Sections, ids, fields =========
// ==========================================
// ==========================================

test('the base registry is accepted and returned decoded', () => {
	const data = parse();
	assert.deepEqual(Object.keys(data.sg_actions), ['copy', 'only_hs']);
	assert.deepEqual(data.ax_order.items, ['volume']);
});

for (const section of ['sg_actions', 'ax_actions', 'sg_order', 'ax_order', 'slots']) {
	test(`a missing [${section}] section is refused`, () => {
		refuses((d) => delete d[section], new RegExp(`no \\[${section}\\] section`));
	});

	test(`a scalar in place of [${section}] is refused`, () => {
		refuses((d) => (d[section] = 'x'), new RegExp(`no \\[${section}\\] section`));
	});
}

for (const id of ['Copy', '1copy', 'co-py', 'copy.x', 'cOpy']) {
	test(`the action id "${id}" is refused`, () => {
		refuses((d) => (d.sg_actions[id] = { platform: 'all' }), /invalid action id/);
	});
}

test('an id may start with an underscore and hold digits', () => {
	const data = parse((d) => {
		d.sg_actions._a1 = { platform: 'all' };
		d.sg_order.items.push('_a1');
	});
	assert.ok(data.sg_actions._a1);
});

test('a row that is not a table is refused', () => {
	refuses((d) => (d.sg_actions.copy = 'all'), /sg_actions\.copy: not a table/);
});

test('an unknown field is refused and named', () => {
	refuses(copy({ colour: 'red' }), /sg_actions\.copy: unknown field "colour"/);
	refuses((d) => (d.ax_actions.volume.emit_ahk = 'x'), /ax_actions\.volume: unknown field/);
	refuses(copy({ scalable: true }), /unknown field "scalable"/);
});

test('every dispatch field is accepted on an sg row', () => {
	const fields = {
		emit_ahk_key: 'c',
		emit_ahk_mods: 'ctrl',
		emit_ahk: 'x',
		emit_hs_key: 'c',
		emit_hs_mods: 'cmd',
		emit_linux: 'x'
	};
	assert.equal(parse(copy(fields)).sg_actions.copy.emit_linux, 'x');
});

// ==========================================
// ==========================================
// ======= 3/ Platform and row values =======
// ==========================================
// ==========================================

for (const platform of [undefined, 5, '', '   ']) {
	test(`platform ${JSON.stringify(platform)} is refused`, () => {
		refuses(
			(d) => (d.sg_actions.copy = platform === undefined ? {} : { platform }),
			/platform must be a non-empty string/
		);
	});
}

test('an unknown platform is refused with the accepted ones', () => {
	refuses(copy({ platform: 'hs,win' }), /unknown platform "win" \(expected all, ahk, hs, linux\)/);
});

test('a comma list with spaces claims each listed driver', () => {
	assert.doesNotThrow(() => parse(copy({ platform: ' ahk , hs , linux ' })));
	// Proof the spaces were trimmed and all three claimed: a reason is now refused.
	refuses(copy({ platform: 'ahk , hs , linux', reason_hs: 'platform_reason.x' }), /claims hs/);
});

const KINDS = [
	'url',
	'search_url',
	'wrap_pair',
	'text',
	'key',
	'shortcut',
	'llm_prompt',
	'llm_vision',
	'llm_language',
	'app',
	'program',
	'command',
	'path',
	'apple_shortcut',
	'workflow',
	'menu_item',
	'emulated_layout'
];

test('every supported parameter kind is accepted', () => {
	for (const parameter of KINDS)
		assert.equal(parse(copy({ parameter })).sg_actions.copy.parameter, parameter);
});

test('an unknown parameter kind is refused', () => {
	refuses(copy({ parameter: 'colour' }), /unknown parameter kind "colour"/);
});

test('confirm is a boolean', () => {
	refuses(copy({ confirm: 'yes' }), /confirm must be a boolean/);
	assert.doesNotThrow(() => parse(copy({ confirm: false })));
});

test('is_header may only be true', () => {
	refuses(copy({ is_header: false }), /is_header may only be true/);
});

// ==========================================
// ==========================================
// ======= 4/ Requirements ==================
// ==========================================
// ==========================================

const GOOD_TOKENS = {
	ahk: ['ai:on'],
	hs: ['ai:on'],
	linux: ['tool:xdg-open_1.2+', 'session:x11', 'session:workspaces', 'file_manager:folder', 'ai:on']
};

for (const [driver, tokens] of Object.entries(GOOD_TOKENS)) {
	test(`every ${driver} requirement with a probe is accepted`, () => {
		const data = parse(copy({ [`requires_${driver}`]: tokens }));
		assert.deepEqual(data.sg_actions.copy[`requires_${driver}`], tokens);
	});
}

const BAD_TOKENS = [
	['ahk', 'session:x11'],
	['hs', 'tool:curl'],
	['ahk', 'xai:on'],
	['hs', 'ai:onx'],
	['hs', 'xai:on'],
	['ahk', 'ai:onx'],
	['linux', 'xtool:a'],
	['linux', 'tool:'],
	['linux', 'tool:a b'],
	['linux', 'session:x11x'],
	['linux', 'xsession:x11'],
	['linux', 'session:workspacesx'],
	['linux', 'xsession:workspaces'],
	['linux', 'file_manager:folders'],
	['linux', 'xfile_manager:folder'],
	['linux', 'ai:onx'],
	['linux', 'xai:on'],
	['linux', 7],
	// A nested list would read as its text to a pattern alone.
	['linux', ['ai:on']]
];

for (const [driver, token] of BAD_TOKENS) {
	test(`${driver} cannot require ${JSON.stringify(token)}: nothing probes it`, () => {
		refuses(copy({ [`requires_${driver}`]: [token] }), /has no \w+ probe/);
	});
}

test('one bad token among good ones is still refused', () => {
	refuses(copy({ requires_linux: ['ai:on', 'magic'] }), /token "magic" has no linux probe/);
});

test('requirements must be a non-empty array', () => {
	refuses(copy({ requires_hs: [] }), /requires_hs must be a non-empty array/);
	refuses(copy({ requires_hs: 'ai:on' }), /requires_hs must be a non-empty array/);
});

test('requirements for a driver the row does not claim are refused', () => {
	refuses(onlyHs({ requires_ahk: ['ai:on'] }), /requires_ahk on an action that does not claim ahk/);
});

// ==========================================
// ==========================================
// ======= 5/ Absence reasons ===============
// ==========================================
// ==========================================

test('a driver left out without a reason is refused by its display name', () => {
	refuses((d) => delete d.sg_actions.only_hs.reason_ahk, /not on Windows, so reason_ahk/);
	refuses((d) => delete d.sg_actions.only_hs.reason_linux, /not on Linux, so reason_linux/);
	refuses(copy({ platform: 'ahk,linux' }), /not on macOS, so reason_hs/);
});

test('a reason must be a platform_reason locale key', () => {
	for (const reason of [
		'no',
		'other.no',
		'platform_reason.',
		'platform_reason.No',
		'xplatform_reason.a',
		'platform_reason.a b',
		['platform_reason.a']
	])
		refuses(onlyHs({ reason_ahk: reason }), /so reason_ahk must name/);
});

test('a reason or an equivalent on a claimed driver is refused', () => {
	refuses(copy({ reason_hs: 'platform_reason.a' }), /reason_hs or equivalent_hs .* claims hs/);
	refuses(copy({ equivalent_ahk: ['copy'] }), /reason_ahk or equivalent_ahk .* claims ahk/);
});

test('a heading row needs no reason', () => {
	assert.doesNotThrow(() =>
		parse((d) => {
			d.sg_actions.title = { platform: 'hs', is_header: true };
			d.sg_order.items.push('title');
		})
	);
});

test('equivalents must be a non-empty list of distinct ids', () => {
	refuses(onlyHs({ equivalent_ahk: [] }), /equivalent_ahk must be a non-empty array/);
	refuses(onlyHs({ equivalent_ahk: 'copy' }), /equivalent_ahk must be a non-empty array/);
	refuses(onlyHs({ equivalent_ahk: ['copy', 'copy'] }), /must list distinct action ids/);
	refuses(onlyHs({ equivalent_ahk: [3] }), /must list distinct action ids/);
	refuses(onlyHs({ equivalent_ahk: ['copy', 3] }), /must list distinct action ids/);
});

test('an equivalent may be an action of either family offered on that driver', () => {
	assert.doesNotThrow(() => parse(onlyHs({ equivalent_ahk: ['copy', 'volume'] })));
});

test('an axis row accepts an equivalent on each driver it leaves out', () => {
	for (const [driver, claimed] of [
		['ahk', 'hs,linux'],
		['hs', 'ahk,linux'],
		['linux', 'ahk,hs']
	])
		assert.doesNotThrow(() =>
			parse((d) => {
				d.ax_actions.volume = {
					platform: claimed,
					[`reason_${driver}`]: 'platform_reason.a',
					[`equivalent_${driver}`]: ['copy']
				};
			})
		);
});

test('the refusals say what to do', () => {
	assert.throws(() => parse(copy({ requires_hs: ['magic'] })), {
		message:
			'sg_actions.copy: requires_hs token "magic" has no hs probe — ' +
			'add the probe to the driver before declaring the requirement'
	});
	assert.throws(() => parse((d) => delete d.sg_actions.only_hs.reason_ahk), {
		message:
			'sg_actions.only_hs: not on Windows, so reason_ahk must name the platform_reason.* ' +
			'locale key that says why (AGENTS.md: every feature covers the three OS)'
	});
});

test('an equivalent that is no action is refused', () => {
	refuses(
		onlyHs({ equivalent_ahk: ['nothing'] }),
		/sg_actions\.only_hs: equivalent_ahk "nothing" is not an action/
	);
});

test('an equivalent the driver does not offer is refused', () => {
	refuses((d) => {
		d.ax_actions.volume = {
			platform: 'all',
			scalable: true
		};
		d.sg_actions.copy = {
			platform: 'hs',
			reason_ahk: 'platform_reason.a',
			reason_linux: 'platform_reason.a'
		};
		d.sg_actions.only_hs.equivalent_linux = ['copy'];
	}, /equivalent_linux "copy" is not offered on Linux/);
});

test('the equivalents of an axis are checked too', () => {
	refuses((d) => {
		d.ax_actions.volume = {
			platform: 'hs',
			reason_ahk: 'platform_reason.a',
			reason_linux: 'platform_reason.a',
			equivalent_ahk: ['nothing']
		};
	}, /ax_actions\.volume: equivalent_ahk "nothing"/);
});

// ==========================================
// ==========================================
// ======= 6/ Order lists and aliases =======
// ==========================================
// ==========================================

const order = (items) => (d) => (d.sg_order.items = items);

test('an order list must be a non-empty array of strings', () => {
	refuses(order([]), /\[sg_order\]\.items must be a non-empty array/);
	refuses(order('copy'), /\[sg_order\]\.items must be a non-empty array/);
	refuses(order(['copy', 3, 'only_hs']), /non-string entry/);
});

for (const heading of ['#Top', '#', '###deep', '#a b', '#1a']) {
	test(`the heading "${heading}" is malformed`, () => {
		refuses(order([heading, 'copy', 'only_hs']), /malformed heading/);
	});
}

test('a heading only counts when the whole entry is one', () => {
	refuses(order(['copy', 'only_hs', 'x#top']), /"x#top" has no table/);
	refuses(order(['copy', 'only_hs', '---']), /"---" has no table/);
});

test('an ordered id without a table is refused', () => {
	refuses(order(['copy', 'only_hs', 'ghost']), /\[sg_order\]\.items: "ghost" has no table/);
});

test('an id listed twice is refused', () => {
	refuses(order(['copy', 'only_hs', 'copy']), /"copy" is listed twice/);
});

test('a declared id missing from the order is refused', () => {
	refuses(order(['copy']), /sg_order: "only_hs" is declared but never ordered/);
});

test('the axis order allows no heading or separator', () => {
	refuses((d) => d.ax_order.items.unshift('--'), /\[ax_order\]\.items: "--" has no table/);
	refuses((d) => d.ax_order.items.unshift('#top'), /\[ax_order\]\.items: "#top" has no table/);
});

test('a Karabiner alias must target an sg action', () => {
	refuses(
		(d) => (d.karabiner_aliases = { old_copy: 'volume' }),
		/karabiner_aliases\.old_copy targets "volume", which is not an sg_actions row/
	);
});

test('a Karabiner alias cannot reuse an action name', () => {
	refuses(
		(d) => (d.karabiner_aliases = { only_hs: 'copy' }),
		/karabiner_aliases\.only_hs is also an sg_actions row/
	);
});
