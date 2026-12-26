// tools/test/test-mutation-import-plan-output.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Output Check
 * DESCRIPTION:
 * What a reader hands the import: the output built from text, variables and
 * keys, the items, skips and warnings it collects, and the placeholders it
 * translates.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Import, plain, same, page } = require('./support/mutation-import-plan.cjs');

const fresh = page();
const parts = fresh.run('HOTSTRING_IMPORT_PARTS');
const context = parts.context();

// ====================================
// ======= 1/ Keys and text ===========
// ====================================

{
	// Each key has one spelling in a plain output and another in a template.
	const names = {
		enter: 'Enter',
		tab: 'Tab',
		escape: 'Escape',
		backspace: 'Backspace',
		delete: 'Delete',
		space: 'Space',
		up: 'Up',
		down: 'Down',
		left: 'Left',
		right: 'Right',
		home: 'Home',
		end: 'End',
		page_up: 'Page_Up',
		page_down: 'Page_Down',
		insert: 'Insert'
	};
	for (const [key, spelled] of Object.entries(names)) {
		assert.equal(Import.output().key(key).build().output, `{${spelled}}`, key);
		assert.equal(Import.output().key(key, 3).build().output, `{${spelled} 3}`, key);
		assert.equal(Import.output().key(key, 2).build().output, `{${spelled} 2}`, key);
	}
	const template = Import.output().cursor().key('enter').key('up', 2).build();
	assert.equal(template.output, '{cursor}{key:enter}{key:up*2}');
	assert.equal(template.template, true);
	assert.throws(() => Import.output().key('hyper'), /unknown key hyper/);
}
{
	// Braces are written literally in either form; nothing appended is empty.
	assert.equal(Import.output().text('a{b}').build().output, 'a{{}b{}}');
	assert.equal(Import.output().text('a{b}').cursor().build().output, 'a{{b}}{cursor}');
	const builder = Import.output().text('').text(null);
	assert.equal(builder.empty, true);
	same(builder.build(), { output: '', template: false, refusal: null, lookalikes: [] });
	assert.equal(Import.output().chord('ctrl+a').empty, false);
}
{
	// A variable argument protects the tag characters unless it is raw.
	const argument = 'a\\b{c}d|e,f:g=h~i';
	const escaped = 'a\\\\b\\{c\\}d\\|e\\,f\\:g\\=h\\~i';
	assert.equal(parts.escapeArgument(argument), escaped);
	const built = (args) =>
		Import.output()
			.variable(...args)
			.build().output;
	assert.equal(built(['upper', argument]), `{upper:${escaped}}`);
	assert.equal(built(['upper', 'a,b', true]), '{upper:a,b}');
	assert.equal(built(['upper', null]), '{upper}');
	assert.equal(built(['upper']), '{upper}');
	// The pattern of a date keeps its colon, protects the rest.
	const date = Import.output().date('date', 'HH:mm [{|}]', 'moment', '+1d').build().output;
	assert.ok(date.startsWith('{date:+1d,'), date);
	assert.ok(date.includes('HH:mm') && date.includes('\\{\\|\\}'), date);
}
{
	// A template the engine refuses says why; the engine is made once.
	const refused = Import.output().variable('nosuchthing').build();
	assert.equal(refused.template, true);
	assert.ok(refused.refusal.reason);
	assert.equal(refused.refusal.name, 'nosuchthing');
	assert.equal(Import.output().variable('nosuchthing').build().refusal.name, 'nosuchthing');
}

// ====================================
// ======= 2/ Entries compared ========
// ====================================

{
	const a = { output: 'x', template: false };
	const compare = parts.sameResults;
	assert.equal(compare(a, { output: 'x' }), true);
	assert.equal(compare(a, { output: 'y' }), false);
	assert.equal(compare(a, { output: 'x', template: true }), false);
	const several = { output: 'x', alternatives: ['y'] };
	assert.equal(compare(several, { ...several, pick: 'choose' }), true);
	assert.equal(compare(several, { ...several, pick: 'random' }), false);
	assert.equal(compare(several, { output: 'x' }), false);
	assert.equal(compare(several, { ...several, alternatives: ['z'] }), false);
	// A pick without other results means nothing.
	assert.equal(compare(a, { output: 'x', pick: 'random' }), true);
}
{
	// An entry already in the application spelling is checked again.
	const built = (entry) => plain(parts.written(entry).build());
	assert.equal(parts.written({ output: '' }).empty, true);
	assert.equal(parts.written({ output: 'a' }).empty, false);
	same(built({ output: 'a' }), { output: 'a', template: false, refusal: null, lookalikes: [] });
	assert.equal(built({ output: '{nosuch}', template: true }).refusal.name, 'nosuch');
	assert.equal(built({ output: '{nosuch}', template: 'yes' }).refusal, null);
	const several = built({ output: 'a', template: true, alternatives: ['b'] });
	same([several.alternatives, several.pick], [['b'], 'choose']);
	assert.ok(built({ output: 'a', template: true, pick: 'random' }).refusal, 'a pick needs results');
	assert.equal(
		built({ output: 'a', alternatives: ['b'] }).refusal.reason,
		'alternatives_without_template'
	);
	assert.ok(built({ output: 'a', template: true, alternatives: ['{nosuch}'] }).refusal.reason);
}

// ====================================
// ======= 3/ Collecting ==============
// ====================================

{
	const collect = parts.collector({ name: 'f.txt' }, 'csv');
	const text = (value) => Import.output().text(value);
	collect.item({ builder: text('x'), label: 'no trigger', where: 'w1' });
	collect.item({ trigger: '  ', builder: text('x') });
	collect.item({ trigger: 12, builder: text('x') });
	collect.item({
		trigger: 's',
		builder: text('x'),
		skip: { code: 'script', detail: 'd' },
		where: 'w2'
	});
	collect.item({ trigger: 'e', builder: Import.output(), where: 'w3' });
	collect.item({ trigger: 'r', builder: Import.output().variable('nosuch'), where: 'w4' });
	collect.item({ trigger: 'ok', builder: text('y') });
	const { result } = collect;
	same(
		result.skipped.map((skipped) => [skipped.code, skipped.label, skipped.where]),
		[
			['no_trigger', 'no trigger', 'w1'],
			['no_trigger', '', ''],
			['no_trigger', '', ''],
			['script', 's', 'w2'],
			['empty_output', 'e', 'w3'],
			['template_refused', 'r', 'w4']
		]
	);
	assert.equal(result.skipped[0].detail, null);
	assert.equal(result.skipped[3].detail, 'd');
	assert.ok(result.skipped[5].detail);
	// The item of a bare entry: defaults, nothing it does not have.
	same(result.items, [
		{
			trigger: 'ok',
			output: 'y',
			template: false,
			flags: { is_word: true, auto_expand: false, is_case_sensitive: false, final_result: false },
			category: [],
			label: '',
			where: '',
			lookalikes: []
		}
	]);
}
{
	// What an entry does carry ends on its item.
	const collect = parts.collector({ name: 'f.txt' }, 'csv');
	collect.item({
		trigger: 't',
		builder: parts.written({ output: 'a', template: true, alternatives: ['b'], pick: 'random' }),
		flags: { is_word: false },
		category: ['A', '', 'B'],
		label: 'L',
		where: 'W',
		enabled: false,
		priority: 0
	});
	collect.item({ trigger: 'u', builder: Import.output().text('a'), priority: 1.5, enabled: true });
	const [full, bare] = plain(collect.result.items);
	assert.equal(full.flags.is_word, false);
	same([full.category, full.label, full.where], [['A', 'B'], 'L', 'W']);
	same([full.enabled, full.priority, full.alternatives, full.pick], [false, 0, ['b'], 'random']);
	for (const key of ['enabled', 'priority', 'alternatives', 'pick']) assert.ok(!(key in bare), key);
}
{
	const collect = parts.collector({ name: 'f.txt' }, 'csv');
	collect.warn('unreadable_line', 'w', 'd');
	collect.warn('stray_apostrophe');
	same(collect.result.warnings, [
		{ code: 'unreadable_line', where: 'w', detail: 'd' },
		{ code: 'stray_apostrophe', where: '', detail: null }
	]);
	assert.throws(() => collect.warn('nothing'), /unknown warning nothing/);
	assert.throws(() => collect.skip('nothing', 'l'), /unknown skip nothing/);
}

// ====================================
// ======= 4/ Placeholders ============
// ====================================

{
	const handler = (match, builder) => {
		if (match[1] === 'ok') builder.text('!');
		return match[1] === 'ok' ? true : match[1] === 'form' ? 'form' : false;
	};
	const translate = (body) => context.translate(body, /<(\w+)>/g, handler);
	const good = translate('a<ok>b<ok>c');
	assert.equal(good.builder.build().output, 'a!b!c');
	assert.equal(good.skip, null);
	same(translate('<form> <other>').skip, { code: 'form', detail: '<form>' });
	same(translate('x<other>').skip, { code: 'unsupported_variable', detail: '<other>' });
	assert.throws(() => context.translate('a', /a/, handler), /global pattern/);
}
{
	// Arguments split at each separator no backslash precedes.
	same(context.splitArguments('a|b\\|c|d', '|'), ['a', 'b\\|c', 'd']);
	same(context.splitArguments('', '|'), ['']);
	same(context.splitArguments('a\\|b\\|c', '|'), ['a\\|b\\|c']);
}
{
	assert.throws(() => context.syntax('nosuch', ''), /unknown syntax nosuch/);
}

// ====================================
// ======= 5/ Vocabularies ============
// ====================================

{
	// The codes are what the locale keys and the saved plan are named after.
	const values = (table) => Object.values(table);
	same(values(Import.SKIP), [
		'script',
		'form',
		'image',
		'regex',
		'nested_snippet',
		'no_trigger',
		'empty_output',
		'template_refused',
		'unsupported_variable',
		'unsupported_kind',
		'action'
	]);
	same(values(Import.WARN), [
		'unreadable_line',
		'unreadable_entry',
		'stray_apostrophe',
		'rich_text_flattened',
		'encoding_replaced'
	]);
	same(values(Import.LOOKALIKE), [
		'date_token_approximated',
		'date_token_dropped',
		'clipboard_history',
		'case_propagation',
		'key_approximated',
		'option_ignored'
	]);
	same(values(Import.RESOLUTION), ['add', 'off', 'leave', 'keep', 'replace', 'rename']);
}

console.log('hotstring import output and collecting: OK');
