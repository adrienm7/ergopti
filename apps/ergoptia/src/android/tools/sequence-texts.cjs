// apps/ergoptia/src/android/tools/sequence-texts.cjs

/**
 * ==============================================================================
 * MODULE: Android Shortcut Sequence Texts
 * DESCRIPTION:
 * What the settings and the bar of the Android keyboard say of the shortcuts
 * struck several times or in a row, for the class Shared of make-data.cjs.
 *
 * FEATURES & RATIONALE:
 * 1. Every word is the one the window of the computers shows, read from the French
 *    locale: the keyboard still speaks French only, and no text is typed twice.
 * 2. The keys and the modifiers are those of Linux, whose shortcuts are Android's.
 *    The system key is not offered: Android keeps its shortcuts before a keyboard
 *    hears of them.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { parse: parseToml } = require('smol-toml');
const repoPaths = require('#paths');

const PLATFORM = 'linux';
const SYSTEM_ROLE = 'meta';
/** What joins the keys struck together, in a name. */
const PLUS = ' + ';

const read = (id, ...parts) => fs.readFileSync(repoPaths.abs(id, ...parts), 'utf8');
const readJson = (...file) => JSON.parse(read(...file));

/** @returns {object} The texts, the names of the keys, and the wait before the possible next keys are shown. */
function sequences() {
	const french = readJson('i18n.package', 'locales', 'fr.json');
	const text = (key) => {
		if (!french[key]) throw new Error(`shortcut sequences: no French text ${key}`);
		return french[key];
	};
	const names = readJson('ergoptia.shared', 'layouts/data/keycodes/key_names.json').keys;
	const named = (id) => text(names[id].platforms?.[PLATFORM] ?? names[id].i18n);
	const grammar = readJson('shortcuts', 'catalog', 'common', 'shortcut_sequences.json');
	const { keys } = readJson('actions', 'catalog', 'common', 'modifier_chords.json');
	const slots = readJson('actions', 'catalog', 'common', 'slot_roles.json');
	const role = (id) => named(slots.roles[id][PLATFORM]);
	const { shortcut_sequences: timings } = parseToml(
		read('ergoptia.shared', 'core/timing/data/constants.toml')
	);
	const editor = (key) => text(`shortcut_sequences.editor.${key}`);
	return {
		hintMs: timings.hint_delay_ms,
		waiting: text('shortcut_sequences.waiting'),
		hint: text('shortcut_sequences.hint_line'),
		more: text('shortcut_sequences.group_unnamed'),
		empty: editor('list_empty'),
		times: editor('times'),
		together: editor('released'),
		add: editor('add_title'),
		kindTaps: editor('kind.taps'),
		kindSequence: editor('kind.sequence'),
		kindRelease: editor('kind.release'),
		step: editor('step'),
		claimed: editor('claimed_all'),
		duplicate: editor('problem.duplicate'),
		overlap: editor('problem.overlap'),
		taken: editor('problem.slot_taken'),
		// A modifier struck alone, then what a key is struck under.
		alone: slots.modifier_order
			.filter((id) => id !== SYSTEM_ROLE && slots.roles[id][PLATFORM])
			.map((id) => ({ id, name: role(id) })),
		under: slots.families[PLATFORM].filter((roles) => !roles.includes(SYSTEM_ROLE)).map(
			(roles) => ({
				id: roles.join('_'),
				name: roles.map(role).join(PLUS)
			})
		),
		keys: keys.map(({ id, key_name: name, label }) => ({
			id,
			name: name ? named(name) : (grammar.key_signs[id] ?? label)
		})),
		released: grammar.release_keys.map((id) => ({ id, name: named(id) }))
	};
}

module.exports = Object.freeze({ sequences });
