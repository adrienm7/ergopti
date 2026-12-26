// tools/test/test-mutation-import-plan-advice.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Advice Check
 * DESCRIPTION:
 * What the dialog advises before an import: texts typed by several triggers,
 * triggers that would fire at the wrong time, and triggers another entry
 * already has, each only for the hotstrings that will be on.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Import, plain, same, page, item, planOf } = require('./support/mutation-import-plan.cjs');

const { RESOLUTION, ADVICE } = Import;

/** A model of one section holding the entries. */
const model = (...entries) => ({ sections: [{ name: 's', description: 'S', entries }] });
const entry = (trigger, output, extra = {}) => ({ trigger, output, is_word: true, ...extra });

/** The advice of one code, after the resolutions the user chose. */
function advice(code, data, items, resolutions = {}) {
	const planned = planOf(data, ...items);
	for (const [index, resolution] of Object.entries(resolutions))
		planned.groups[0].rows[index].resolution = resolution;
	return plain(Import.advise(planned, data).filter((found) => found.code === code));
}

// ====================================
// ======= 1/ Texts ===================
// ====================================

{
	// Case, spacing and final punctuation make near duplicates; the first text
	// met is the one shown.
	const data = model(entry('zz1', 'Kind  regards!'));
	same(advice(ADVICE.NEAR_DUPLICATE, data, [item('zz2', 'kind regards')]), [
		{ code: 'near_duplicate', triggers: ['zz1', 'zz2'], output: 'Kind  regards!' }
	]);
	same(advice(ADVICE.NEAR_DUPLICATE, data, [item('zz2', 'kindregards')]), []);
}
{
	// A row the user leaves out, or one already there, raises nothing, even when
	// the user's own entries share a text.
	const data = model(entry('zz1', 'same text'), entry('zz2', 'same text'));
	same(advice(ADVICE.SAME_TEXT, data, [item('zz1', 'same text')]), []);
	same(advice(ADVICE.SAME_TEXT, data, [item('zz3', 'same text')], { 0: RESOLUTION.LEAVE }), []);
	same(advice(ADVICE.SAME_TEXT, data, [item('zz3', 'same text')]), [
		{ code: 'same_text', triggers: ['zz1', 'zz2', 'zz3'], output: 'same text' }
	]);
	// An entry with several results types no single text.
	same(advice(ADVICE.SAME_TEXT, data, [item('zz3', 'same text', { alternatives: ['b'] })]), []);
}

// ====================================
// ======= 2/ Wrong-time triggers =====
// ====================================

{
	// The first word a prefix starts is the one named; a whole word is named as
	// a common word, a letter trigger below the minimum is no prefix.
	const fresh = page();
	const parts = fresh.run('HOTSTRING_IMPORT_PARTS');
	const settings = { prefix_min_letters: 2, short_instant_trigger_letters: 3, magic_key: '★' };
	const words = new Set(['zorglub', 'zorgonde']);
	const risk = (trigger, auto = true) =>
		plain(
			parts.adviseTriggers(
				planOf({}, item(trigger, 'x', { flags: { auto_expand: auto } })),
				words,
				settings
			)
		);
	same(risk('Zor'), [
		{ code: 'prefix_of_word', word: 'zorglub', triggers: ['Zor'], suggestion: 'Zor★' }
	]);
	same(risk('zor', false), [], 'a trigger waiting for its end character does not fire inside');
	same(risk('zorglub', false)[0].code, 'common_word');
	same(risk('q1'), [{ code: 'short_instant', triggers: ['q1'], suggestion: 'q1★' }]);
	same(risk('q12'), [], 'three characters are long enough');
	same(risk('q1', false), []);
}
{
	// A row left out or turned off fires nowhere.
	for (const resolution of [RESOLUTION.LEAVE, RESOLUTION.OFF])
		same(
			advice(ADVICE.SHORT_INSTANT, {}, [item('q1', 'x', { flags: { auto_expand: true } })], {
				0: resolution
			}),
			[]
		);
}

// ====================================
// ======= 3/ Lost triggers ===========
// ====================================

const lost = (data, items, resolutions) => advice(ADVICE.SAME_TRIGGER, data, items, resolutions);
const off = (trigger) => [{ code: 'same_trigger', triggers: [trigger, 'ADR'], off: trigger }];

{
	// The imported one of two triggers that differ by case is the one to turn off.
	const data = model(entry('ADR', 'address'));
	same(lost(data, [item('adr', 'other')]), off('adr'));
	// Left out, off, or off in its source: nothing to lose.
	same(lost(data, [item('adr', 'other')], { 0: RESOLUTION.LEAVE }), []);
	same(lost(data, [item('adr', 'other')], { 0: RESOLUTION.OFF }), []);
}
{
	// A user entry turned off takes no trigger.
	same(lost(model(entry('ADR', 'a', { enabled: false })), [item('adr', 'b')]), []);
	same(lost(model(entry('ADR', 'a', { enabled: true })), [item('adr', 'b')]), off('adr'));
}
{
	// A replacement takes the place of its own trigger, and can still be lost to
	// another one; kept or replaced by an entry that was off, it takes nothing.
	const data = model(entry('adr', 'old'));
	const replace = { 0: RESOLUTION.REPLACE };
	same(lost(data, [item('adr', 'new')], replace), []);
	const both = model(entry('ADR', 'address'), entry('adr', 'old'));
	same(lost(both, [item('adr', 'new')], replace), off('adr'));
	same(lost(both, [item('adr', 'new', { enabled: false })], replace), []);
}
{
	// Two user entries that hide each other are not the import's business.
	same(lost(model(entry('ADR', 'a'), entry('adr', 'b')), [item('qqq9', 'x')]), []);
	same(lost({}, [item('qqq9', 'x')]), []);
}

console.log('hotstring import advice: OK');
