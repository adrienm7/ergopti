// tools/test/test-web-text-admission.cjs

/**
 * Execute the web text owners against literal input: the site keyboards'
 * renderer (@ergopti/keyviz), the icon demo, and the Studio's
 * « Essayer » typist (layout_try/typing.js), whose typed text reaches the
 * text area as literal text. The former « Essayer » page's emulator and text
 * replacement viewer were retired with the page (maintainer, 2026-11-21).
 */
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const vm = require('node:vm');

const root = path.resolve(__dirname, '../..');

/**
 * The site's keyboards draw a layout's text with @ergopti/keyviz: whatever a
 * .keylayout types reaches the SVG and the table as text, never as markup.
 */
async function checkKeyboardText() {
	const keyviz = await import('@ergopti/keyviz');
	const hostile = '<img src=x onerror="throw 1">';
	const text = [
		'<?xml version="1.1" encoding="UTF-8"?>',
		'<keyboard group="126" id="-2" name="&lt;b&gt;bold&lt;/b&gt;">',
		'<layouts><layout first="0" last="0" mapSet="s" modifiers="m"/></layouts>',
		'<modifierMap id="m" defaultIndex="0"><keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect></modifierMap>',
		'<keyMapSet id="s"><keyMap index="0">',
		`<key code="12" output="${hostile.replaceAll('<', '&lt;').replaceAll('"', '&quot;')}"/>`,
		'<key code="13" output="&amp;amp;"/>',
		'</keyMap></keyMapSet></keyboard>'
	].join('\n');
	const model = keyviz.parseKeylayout(text);
	assert.equal(model.keys.KeyQ.base.text, hostile, 'the reader decodes references once');
	assert.equal(model.keys.KeyW.base.text, '&amp;', 'an escaped entity stays literal text');
	const view = keyviz.buildViewModel(model, keyviz.getGeometry('iso'));
	for (const markup of [keyviz.renderSvg(view), keyviz.renderTable(view)]) {
		assert.ok(!markup.includes('<img'), 'layout text never becomes an element');
		assert.ok(!markup.includes('<b>'), 'the layout name never becomes an element');
		assert.ok(
			markup.includes('&lt;img src=x onerror=&quot;throw 1&quot;&gt;'),
			'the text is escaped'
		);
		assert.ok(markup.includes('&amp;amp;'), 'an entity is escaped, not decoded again');
	}
}

/** The Studio's typist returns a layout's text as it is, never as markup or an escape. */
function checkTryLiteral() {
	const realm = vm.createContext({});
	vm.runInContext(fs.readFileSync(repoPaths.abs('lab.ui', 'layout_try/typing.js'), 'utf8'), realm);
	const typist = realm.LAYOUT_TRY_TYPING.create({
		id: 'literal',
		rows: {
			KeyA: ['<img src=x onerror=1>', '&amp;', '\\n', null],
			KeyB: [{ dead: 'grave' }, null, null, null],
			Space: [' ', null, null, null]
		},
		dead: { grave: { ' ': '`', '<img src=x onerror=1>': '<b>' } }
	});
	assert.equal(typist.press('KeyA', {}).text, '<img src=x onerror=1>', 'markup stays text');
	assert.equal(typist.press('KeyA', { shift: true }).text, '&amp;', 'an entity stays text');
	assert.equal(typist.press('KeyA', { altgr: true }).text, '\\n', 'an escape is not decoded');
	assert.equal(
		typist.press('KeyA', { shift: true, altgr: true }).text,
		'',
		'an empty level types nothing'
	);
	typist.press('KeyB', {});
	assert.equal(typist.press('KeyA', {}).text, '<b>', "a dead key's rule stays text");
	const page = fs.readFileSync(repoPaths.abs('lab.ui', 'layout_try/try_page.js'), 'utf8');
	assert.equal((page.match(/\.innerHTML\s*=/g) || []).length, 1, 'only the fixed markup is parsed');
	assert.ok(page.includes('root.innerHTML = MARKUP;'), 'the one HTML write is the page markup');
	assert.ok(page.includes('area.setRangeText(result.text'), 'typed text enters the field as text');
}

const controls = {
	layout: checkKeyboardText,
	try: checkTryLiteral
};
const requested = process.argv.slice(2);
const selected = requested.length ? requested : Object.keys(controls);
assert.ok(
	selected.length > 0 && selected.every((name) => Object.hasOwn(controls, name)),
	'only nonempty registered text controls may be selected'
);
async function main() {
	for (const name of selected) await controls[name]();
	console.log(`PASS ${selected.length} web text controls: ${selected.join(', ')}.`);
}
main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
