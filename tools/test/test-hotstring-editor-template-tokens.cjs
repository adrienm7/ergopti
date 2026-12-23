'use strict';
// tools/test/test-hotstring-editor-template-tokens.cjs
//
// Field bug (v1.1.3): an output written with command chips or an Enter line
// break, then turned into a template, kept the command spelling {Enter}; the
// template refused it as an unknown variable and asked for {enter}, so the
// entry could not be saved. The field must be read in the language it changes
// to, and every template it produces must be one the template engine accepts.
const assert = require('node:assert/strict');
const { loadTemplatePage } = require('./lib/hotstring-template-scripts.cjs');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { loadCompanions } = require('./lib/hotstring-editor-companions.cjs');

const ui = path.join(__dirname, '../../apps/ergoptia/src/_shared/ui');
const source = fs.readFileSync(path.join(ui, 'hotstring_editor/script.js'), 'utf8');
const marker = source.indexOf('// ======= 15/ Event Wiring');
assert.ok(marker > 0, 'the editor script keeps its event-wiring section');

const element = (tag) => {
	const node = { nodeType: 1, tagName: tag.toUpperCase(), dataset: {}, className: '' };
	node.classList = { contains: (name) => node.className.split(' ').includes(name) };
	return node;
};
const document = {
	createTextNode: (text) => ({ nodeType: 3, textContent: text }),
	createElement: element
};
const context = vm.createContext({
	document,
	makeHostBridge: () => () => {},
	setTimeout() {},
	clearTimeout() {}
});
context.window = context;
// The scripts the page loads before script.js, as the page loads them.
loadCompanions(context);
vm.runInContext(source.slice(0, marker), context);

// The template engine of the page, over the registry it is generated from.
const registry = JSON.parse(
	fs.readFileSync(path.join(ui, '../hotstrings/data/template_variables.json'), 'utf8')
);
const engine = loadTemplatePage().Template.create(registry);

const asTemplate = (commands) =>
	context.serializeEditor({ childNodes: context.parseToNodes(commands, false) }, true);

// Every command the editor offers reads as a template token the engine accepts.
for (const token of vm.runInContext('TOKEN_NAMES', context)) {
	const template = asTemplate('x{' + token + '}y');
	assert.doesNotMatch(template, /\{[A-Z]/, token + ' keeps no command spelling: ' + template);
	const compiled = engine.compile(template, { os: 'windows' });
	assert.ok(compiled.ok, token + ' becomes a valid template: ' + template + ' ' + compiled.reason);
}
assert.equal(asTemplate('Hi{Enter}there{Tab}{Left}'), 'Hi{enter}there{tab}{key:left}');

// A template saved with {enter} reopens as a line break and saves back unchanged.
for (const template of ['a{enter}b', '{clipboard}{enter}{tab}{key:left}{title}', 'x{enter}']) {
	const nodes = context.parseToNodes(template, true);
	assert.equal(
		context.serializeEditor({ childNodes: nodes }, true),
		template,
		'round-trip: ' + template
	);
}

// Clearing the template box turns the template keys back into commands.
assert.equal(context.commandsFromTemplate('a{key:left}{key:f5}b'), 'a{Left}{key:f5}b');
assert.equal(
	context.serializeEditor({ childNodes: context.parseToNodes('a{enter}b', true) }, false),
	'a{Enter}b'
);

// A brace the plain output types stays that brace in the template, and back again.
for (const [commands, template] of [
	['Dear {{}name{}},', 'Dear {{name}},'],
	['{}}{{}', '}}{{']
]) {
	assert.equal(context.bracesForTemplate(asTemplate(commands)), template);
	assert.equal(context.commandsFromTemplate(template), commands);
}
assert.equal(
	context.commandsFromTemplate('{date}}}{clipboard|replace:\\},x}'),
	'{date}{}}{clipboard|replace:\\},x}',
	'the braces of a tag are not text'
);

console.log('hotstring editor keeps template tokens in the template spelling');
