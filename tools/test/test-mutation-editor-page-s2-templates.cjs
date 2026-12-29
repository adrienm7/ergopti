// tools/test/test-mutation-editor-page-s2-templates.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — The Template Box and Its Panel
 * DESCRIPTION:
 * Runs the whole editor page: the preview's refusals, the other results judged
 * as the text changes, the box ticked and cleared, the panel's lines and badges,
 * a system that cannot run templates, and what is built only once.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, entry, payload, strings } = require('./lib/mutation-editor-page.cjs');

const said = (key) => strings['hotstring_template.' + key];

/** A new form of an open page. */
function newForm(options) {
	const p = openPage(options).open(payload([{ name: 'a', entries: [], _exp: true }]));
	p.click(p.$('.btn-add'));
	p.tick(80);
	p.byId('e-trig').textContent = 'x';
	return p;
}
const tickBox = (p) => p.click('cb-template', 0);
const write = (p, text) => {
	p.byId('e-out').replaceChildren(p.doc.createTextNode(text));
	p.fire('e-out', 'input', {});
};
const item = (p, id) => p.$(`#tpl-groups [data-item="${id}"]`);
const error = (p) => [p.text('out-err'), p.byId('out-err').classList.contains('on')];
const refusalOf = (p, method, text) =>
	p.run(
		`templateModel().describeRefusal(templateModel().${method}(${JSON.stringify(text)}, 'linux'), _t)`
	);

// A refused template says why, with the name it was close to; one that reads
// but cannot be rendered says why too.
{
	const p = newForm();
	tickBox(p);
	write(p, '{dat}');
	assert.ok(refusalOf(p, 'validate', '{dat}') !== refusalOf(p, 'previewOf', '{dat}'));
	assert.deepEqual(error(p), [refusalOf(p, 'validate', '{dat}'), true]);
	write(p, '{counter:abc}');
	assert.deepEqual(error(p), [refusalOf(p, 'previewOf', '{counter:abc}'), true]);
	assert.equal(p.byId('tpl-preview').hidden, true);
}

// The other results are judged again as the replacement changes.
{
	const p = newForm();
	tickBox(p);
	p.click('results-add', 0);
	p.byId('result-0').value = 'same';
	p.fire('result-0', 'input', {});
	assert.equal(p.text('result-err-0'), '');
	write(p, 'same');
	assert.equal(
		p.text('result-err-0'),
		strings['editor.hotstrings.results.err_same'].replace('{n}', '2')
	);
	write(p, 'other');
	assert.equal(p.text('result-err-0'), '');
}

// Clearing the box drops the template's refusal.
{
	const p = newForm();
	tickBox(p);
	write(p, '{dat}');
	tickBox(p);
	assert.deepEqual(error(p), ['', false]);
	assert.equal(p.byId('e-out').classList.contains('field-error'), false);
}

// An item inserted into plain text turns its commands into template tags.
{
	const p = newForm();
	p.type('e-out', 'a{left}');
	assert.equal(p.byId('e-out').querySelectorAll('kbd').length, 1);
	p.click(item(p, 'variable:clipboard'), 0);
	assert.equal(p.byId('e-out').querySelectorAll('kbd').length, 0);
	assert.equal(p.byId('e-out').textContent, 'a{key:left}{clipboard}');
}

// The panel holds its groups and tokens only, and each line says what it may.
{
	const p = newForm();
	const elementsOnly = (id) => p.byId(id).childNodes.every((node) => node.nodeType === 1);
	assert.ok(elementsOnly('tpl-groups'));
	assert.ok(elementsOnly('tpl-tokens'));
	for (const group of p.$$('#tpl-groups .tpl-group')) {
		const title = group.querySelector('.tpl-family');
		assert.equal(title.textContent, said('family.' + title.id.slice('tpl-fam-'.length)));
		assert.ok(title.id.startsWith('tpl-fam-'), title.id);
	}
	assert.equal(item(p, 'variable:ask').querySelector('.tpl-sample'), null);
	const badge = item(p, 'variable:url').querySelector('.tpl-avail').textContent;
	assert.equal(badge, `${said('availability.partial')} — ${said('reason.browser_only')}`);
}

// A system without an executor says why, under the box and on every line.
{
	const why = 'No executor here yet.';
	const p = openPage({
		strings: { ...strings, 'hotstring_template.reason.executor': why }
	}).open(
		payload([{ name: 'a', entries: [entry('t', '{date}', { template: true })], _exp: true }])
	);
	p.run("HOTSTRING_TEMPLATE_REGISTRY.pending_executors.linux = 'executor'");
	p.click(p.$('.trig-lbl'), 0);
	assert.equal(p.text('desc-template'), why);
	assert.equal(p.text('tpl-pending'), why);
	assert.equal(
		item(p, 'filter:upper').querySelector('.tpl-avail').textContent,
		`${said('availability.no')} — ${why}`
	);
	// Results cannot be judged where templates do not run.
	p.click('results-add', 0);
	p.byId('result-0').value = '{dat}';
	p.fire('result-0', 'input', {});
	p.byId('result-err-0').textContent = 'untouched';
	write(p, 'z');
	assert.equal(p.text('result-err-0'), 'untouched');
	// Back on a system that runs them, nothing is left to say.
	p.run("closeModal('entry-modal'); delete HOTSTRING_TEMPLATE_REGISTRY.pending_executors.linux");
	p.click(p.$('.trig-lbl'), 0);
	assert.equal(p.text('tpl-pending'), '');
}

// The panel is wired once, however many forms open; the engine and the picker
// are built once.
{
	const p = openPage().open(payload([{ name: 'a', entries: [], _exp: true }]));
	const built = [];
	for (const name of ['HOTSTRING_TEMPLATE', 'HOTSTRING_TEMPLATE_PICKER']) {
		const real = p.win[name];
		p.win[name] = { ...real, create: (...args) => (built.push(name), real.create(...args)) };
	}
	p.click(p.$('.btn-add'));
	p.run("closeModal('entry-modal')");
	p.click(p.$('.btn-add'));
	p.click('results-add', 0);
	p.byId('result-0').value = 'again';
	p.fire('result-0', 'input', {});
	assert.deepEqual(built.sort(), ['HOTSTRING_TEMPLATE', 'HOTSTRING_TEMPLATE_PICKER']);
	p.click('tpl-chord-capture', 0);
	assert.equal(p.text('tpl-chord-capture'), said('chord_waiting'));
}

console.log('hotstring editor judges and offers templates');
