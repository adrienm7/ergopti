// tools/test/lib/editor-mutation-compiler-keylayout.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Compiler Keylayout Fixtures
 * DESCRIPTION:
 * Writes small .keylayout files from their parts and imports them.
 *
 * FEATURES & RATIONALE:
 * 1. Fixtures written here, one per rule: a registry file would exercise the
 *    refusals and the name collisions too rarely.
 * ==============================================================================
 */

'use strict';

const { Compiler, TABLES } = require('./editor-mutation-compiler.cjs');

// ===========================
// ======= 1/ Fixtures =======
// ===========================

const ONE_LAYOUT = '<layout first="0" last="0" mapSet="ISO" modifiers="m"/>';
const key = (code, output) => `<key code="${code}" output="${output}"/>`;
const act = (code, action) => `<key code="${code}" action="${action}"/>`;
const action = (id, ...whens) =>
	`<action id="${id}">${whens.map((when) => `<when ${when}/>`).join('')}</action>`;
const map = (index, keys, attributes = '') =>
	`<keyMap index="${index}"${attributes}>${keys.join('')}</keyMap>`;
const selected = (index, ...keys) =>
	`<keyMapSelect mapIndex="${index}">${keys.map((k) => `<modifier keys="${k}"/>`).join('')}</keyMapSelect>`;

/** One .keylayout from its parts; every part has the smallest valid default. */
const keylayout = ({
	attributes = 'name="kb"',
	layouts = ONE_LAYOUT,
	defaultIndex = 0,
	selects = [selected(0, '')],
	maps = [map(0, [key(0, 'a')])],
	ansi = [],
	actions = [],
	terminators = {}
}) =>
	`<keyboard ${attributes}><layouts>${layouts}</layouts>` +
	`<modifierMap id="m" defaultIndex="${defaultIndex}">${selects.join('')}</modifierMap>` +
	`<keyMapSet id="ISO">${maps.join('')}</keyMapSet>` +
	(ansi.length ? `<keyMapSet id="ANSI">${ansi.join('')}</keyMapSet>` : '') +
	`<actions>${actions.join('')}</actions><terminators>` +
	Object.entries(terminators)
		.map(([state, output]) => `<when state="${state}" output="${output}"/>`)
		.join('') +
	'</terminators></keyboard>';
const read = (parts, convention = 'iso') =>
	Compiler.importStructured(keylayout(parts), 'kb', convention, TABLES);

module.exports = { key, act, action, map, selected, keylayout, read };
