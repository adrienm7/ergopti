// tools/test/web-layout-editor-mutation/test-mutation-keyboard-map-elements.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Map Elements
 * DESCRIPTION:
 * The elements « My keyboard » builds: what el() leaves out, the tags of the
 * list (list.js) and of the marks (marks.js), and the names of keys and
 * modifiers (words.js) that only a driver spells.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { test } = require('node:test');
const { modules, openPage } = require('../lib/mutation-keyboard-map-page.cjs');
const { snapshot } = require('../lib/mutation-keyboard-map-snapshot.cjs');
const { Document } = require('../lib/mutation-keyboard-map-dom.cjs');
const { withMutant } = require('../support/mutant-sandbox.cjs');
const { shared } = require('../../lib/paths.cjs');

const LIST = shared('ui', 'keyboard_map', 'list.js');

/** list.js alone, on an empty document; the headings it reads at load are empty. */
function list() {
	const context = vm.createContext(
		withMutant({
			document: new Document(''),
			KeyboardMapWords: { t: (key) => key },
			KeyboardMapView: {},
			KeyboardMapModel: { FAMILIES: [] }
		})
	);
	vm.runInContext(fs.readFileSync(LIST, 'utf8'), context, { filename: LIST });
	return vm.runInContext('KeyboardMapList', context);
}

test('an element is made without its null attributes and children', () => {
	const { el } = list();
	const bare = el('p');
	assert.equal(bare.tag, 'p');
	assert.equal(bare.childNodes.length, 0);
	const node = el('p', { title: null, lang: 'fr' }, ['a', null]);
	assert.equal(node.getAttribute('title'), null);
	assert.equal(node.getAttribute('lang'), 'fr');
	assert.equal(node.textContent, 'a');
});

test('the list is made of headings, lists and lines, conflicts of a paragraph', () => {
	const page = openPage(snapshot());
	const [conflict, heading, settings] = page.byId('entries').children;
	assert.equal(conflict.tag, 'p');
	assert.equal(conflict.children[0].tag, 'strong');
	assert.equal(heading.tag, 'h3');
	assert.equal(settings.tag, 'ul');
});

test('a search lists only what it finds, a heading and its list', () => {
	const page = openPage(snapshot());
	page.type('search', 'swipe');
	const nodes = page.byId('entries').childNodes;
	assert.deepEqual(
		nodes.map((node) => node.tag),
		['h3', 'ul']
	);
	page.type('search', 'nothing at all');
	assert.equal(page.byId('entries').children[0].tag, 'p');
});

test('everything a key does starts with a button back, then what it types', () => {
	const page = openPage(snapshot());
	page.press('KeyS');
	const [back, typed] = page.byId('entries').children;
	assert.equal(back.tag, 'button');
	assert.equal(typed.tag, 'dl');
});

test('a kind is marked by a path', () => {
	const marks = modules({ document: new Document('') })('KeyboardMapMarks');
	assert.deepEqual(
		marks.mark('layer').children.map((node) => node.tag),
		['path']
	);
	const drawn = openPage(snapshot()).all('#board .km-marks');
	assert.ok(drawn.length > 0);
	for (const group of drawn) for (const node of group.children) assert.equal(node.tag, 'path');
});

test('a key only a driver spells is named, an unknown modifier is refused', () => {
	const load = modules();
	const say = load('KeyboardMapWords').speaker({ os: 'windows', levels: {}, layers: {} }, () => []);
	assert.equal(say.keyName('VolumeUp'), load('keyNameLabel')('volume_up', 'windows'));
	assert.throws(() => say.modifierName('hyper'), /no key hyper/);
});
