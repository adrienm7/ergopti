// tools/test/test-hotstring-editor-results.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Results And Transformations
 * DESCRIPTION:
 * Two parts of the personal hotstrings editor. The « Other results » box
 * (hotstring_editor/results_form.js): the texts are added, ordered against the
 * replacement field and removed from the keyboard, a wrong one is named under its
 * field, and an entry with one text gets no new key. The « Transform text » group
 * (hotstring_template_transform.js): a function goes into the variable at the
 * caret, only where the parser takes it, and its sample shows before and after.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');
const { loadTemplatePage } = require('./lib/hotstring-template-scripts.cjs');
const { miniPage } = require('./lib/mini-page.cjs');

const read = (file) => fs.readFileSync(shared('ui/hotstring_editor', file), 'utf8');
const plain = (value) => JSON.parse(JSON.stringify(value));
const OS = 'linux';

/** The box over a replacement field that holds `first`. */
function box(first, entry, max = 4) {
	const { found, sandbox } = miniPage(read('index.html'));
	vm.createContext(sandbox);
	vm.runInContext(read('results_form.js'), sandbox);
	const state = { first, counts: [] };
	const form = sandbox.HOTSTRING_RESULTS_FORM.create({
		text: (key, n) => key.split('.').pop() + ' ' + n,
		max,
		first: () => state.first,
		setFirst: (text) => (state.first = text),
		refusal: (text) => (text.includes('{nope}') ? 'unknown' : null),
		changed: (count) => state.counts.push(count)
	});
	form.fill(entry);
	const saved = () => {
		const result = {};
		form.read(result);
		return plain(result);
	};
	const click = (id) => found[id].listeners.click();
	const write = (index, text) => {
		found['result-' + index].value = text;
		found['result-' + index].listeners.input();
	};
	return { found, form, state, saved, click, write };
}

// One text writes nothing; added texts keep their order, breaks become {enter}.
{
	const it = box('Hello', {});
	assert.deepEqual(it.saved(), {});
	assert.equal(it.found['results-pick'].hidden, true, 'no mode to choose for one text');
	it.click('results-add');
	assert.equal(it.found.focused.id, 'result-0', 'the new field takes the focus');
	assert.equal(it.state.counts.at(-1), 1, 'the page hears that the entry is a template now');
	it.write(0, 'two\nlines');
	it.click('results-add');
	it.write(1, 'Hey');
	assert.deepEqual(it.saved(), { alternatives: ['two{enter}lines', 'Hey'], pick: 'choose' });
	it.click('results-add');
	assert.equal(it.found['results-add'].disabled, true, 'the limit of the registry holds');
}

// The order includes the replacement field, and the focus follows the result.
{
	const it = box('A', { alternatives: ['B', 'C{enter}'], pick: 'random' });
	assert.equal(it.found['result-1'].value, 'C\n');
	it.click('result-up-1');
	assert.deepEqual(it.saved(), { alternatives: ['C{enter}', 'B'], pick: 'random' });
	assert.equal(it.found.focused.id, 'result-up-0');
	it.click('result-up-0');
	assert.equal(it.state.first, 'C{enter}', 'the second result becomes the first');
	assert.deepEqual(it.saved().alternatives, ['A', 'B']);
	it.click('result-down-0');
	assert.deepEqual(it.saved().alternatives, ['B', 'A']);
	assert.equal(it.found.focused.id, 'result-1', 'a disabled button never holds the focus');
	it.click('result-remove-1');
	it.click('result-remove-0');
	assert.deepEqual(it.saved(), {}, 'the last one removed drops both keys');
	assert.equal(it.found.focused.id, 'results-add');
}

// A wrong text is named as it is typed; an empty one only when saving.
{
	const it = box('A', { alternatives: ['B'] });
	const error = (index) => it.found['result-err-' + index].text;
	it.write(0, 'A');
	assert.equal(error(0), 'err_same 2');
	it.write(0, 'x {nope}');
	assert.equal(error(0), 'unknown');
	assert.equal(it.found['result-0'].attributes['aria-invalid'], 'true');
	it.write(0, 'fine');
	assert.equal(error(0), '');
	assert.equal(it.form.check(), true);
	it.click('results-add');
	assert.equal(error(1), '', 'a field just added is not an error yet');
	assert.equal(it.form.check(), false);
	assert.equal(error(1), 'err_empty 3');
	assert.equal(it.found.focused.id, 'result-1');
	it.form.fill({});
	assert.equal(it.form.count(), 0, 'another entry starts clean');
}

// A function goes into the variable at the caret, where the parser takes it.
{
	const { context, registry, Template, Picker } = loadTemplatePage();
	const engine = Template.create(registry);
	const transform = vm
		.runInContext('HOTSTRING_TEMPLATE_TRANSFORM', context)
		.create(engine, Picker.create(registry, engine));
	const filter = (id) => registry.filters.find((known) => known.id === id);
	/** The text after a function was added at the « | » of `text`, its selection in [ ]. */
	const added = (text, id) => {
		const at = text.indexOf('^');
		const whole = text.replace('^', '');
		const change = transform.add(whole, at, filter(id), OS);
		if (!change) return null;
		const [from, to] = change.select;
		const tag = change.text;
		const shown = tag.slice(0, from) + '[' + tag.slice(from, to) + ']' + tag.slice(to);
		return whole.slice(0, change.from) + shown + whole.slice(change.to);
	};
	assert.equal(added('Hi {clip^board}!', 'upper'), 'Hi {clipboard|upper}[]!');
	assert.equal(added('Hi {clipboard}^', 'trim'), 'Hi {clipboard|trim}[]', 'right after it too');
	assert.equal(
		added('{^clipboard|trim}{date}', 'replace'),
		'{clipboard|trim|replace:[a,b]}{date}',
		'after the functions already there, the part to fill in selected'
	);
	assert.equal(added('{date}{url^}', 'upper'), '{date}{url|upper}[]', 'the variable of the caret');
	for (const text of ['Hi^ {clipboard}', '{{clip^board}}', '{key:en^ter}', '{clip^board', ''])
		assert.equal(added(text.includes('^') ? text : '^', 'upper'), null, text);
	const shown = transform.sample('Hi {calc:1+2}', 6, filter('pad'), OS);
	assert.deepEqual(plain(shown), { before: '3', after: '0003' });
	assert.equal(transform.sample('Hi', 1, filter('upper'), OS), null);
	for (const known of registry.filters)
		assert.ok(added('{clip^board}', known.id), `${known.id} is offered on the clipboard`);
}

// The page wires both.
const form = read('entry_form.js');
assert.match(form, /resultsForm\(\)\.fill\(e\)/);
assert.match(form, /resultsForm\(\)\.read\(entry\)/);
assert.match(form, /resultsForm\(\)\.check\(\)/);
assert.match(read('script.js'), /entry\.kind === 'filter'/);

console.log(
	'hotstring editor results: the list, its order, its errors and the transformations hold'
);
