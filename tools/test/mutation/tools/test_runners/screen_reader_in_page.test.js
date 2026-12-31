// tools/test/mutation/tools/test_runners/screen_reader_in_page.test.js

/**
 * ==============================================================================
 * MODULE: What The Screen Reader Adapters Do Inside A Page
 * DESCRIPTION:
 * The marker a reader must read first, the element that holds the focus wherever it
 * lies, and the dry reader, which says the page's own tree as a reader words it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { TOP, playedReaders } from './lib/played_guidepup.js';
import { tinyDocument, tinyPage } from './lib/tiny_document.js';

const open = (name, says = () => {}, more = {}) => {
	const dom = tinyDocument();
	const world = playedReaders(says, { dom: dom.globals, ...more });
	return { dom, world, ...world, reader: world.openReader(name).reader };
};
const atTop = (name) =>
	({ 'nvda.reportTitle': 'My page', '{"keyCode":["key.Home"],"modifiers":["with.Control"]}': TOP })[
		name
	];

test('the top marker is a line of text nobody sees, put first and once', async () => {
	const { dom, reader } = open('nvda', atTop);
	const other = dom.element('P');
	dom.body.prepend(other);
	await reader.toContent(tinyPage(dom));
	await reader.toContent(tinyPage(dom));
	const [marker] = dom.children;
	assert.deepEqual(
		[dom.children.length, dom.children[1], marker.tagName, marker.id, marker.textContent],
		[2, other, 'DIV', '__sr_top__', TOP]
	);
	assert.equal(
		marker.style.cssText,
		'position:absolute;top:0;left:0;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0);white-space:nowrap'
	);
});

test('a field that holds the focus is left, a page without a focus is at its body', async () => {
	const { dom, reader } = open('nvda', atTop);
	let left = 0;
	const field = dom.element('INPUT', {
		blur() {
			left += 1;
			dom.document.activeElement = null;
		}
	});
	dom.document.activeElement = field;
	await reader.toContent(tinyPage(dom));
	assert.equal(left, 1);
	const stuck = open('nvda', atTop);
	stuck.dom.document.activeElement = stuck.dom.element('SELECT', { blur() {} });
	await assert.rejects(stuck.reader.toContent(tinyPage(stuck.dom)), {
		message: 'NVDA: a field of the page kept the focus before the walk: SELECT'
	});
});

test('the marker of VoiceOver is a field it can search for, gone once it is in', async () => {
	let seen;
	const says = (name) => {
		if (name === 'vo.openItemChooser') [seen] = [{ ...world.dom.children[0] }];
		return { 'vo.openItemChooser': 'Item Chooser', 'type w': 'Web Content' }[name];
	};
	const world = open('voiceover', says);
	await world.reader.start();
	await world.reader.toContent(tinyPage(world.dom));
	await world.reader.stop();
	assert.deepEqual(
		[seen.tagName, seen.id, seen.readOnly, seen.tabIndex, seen.style.cssText],
		[
			'INPUT',
			'__sr_marker__',
			true,
			-1,
			'position:absolute;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0)'
		]
	);
	assert.deepEqual([...seen.attributes], [['aria-label', 'Guidepup Marker']]);
	assert.deepEqual(world.dom.children, []);
});

test('the focused element is read wherever it lies, and left as it was', async () => {
	const { dom, focusedControl } = open('dry');
	const page = tinyPage(dom);
	const button = dom.element('BUTTON');
	const deep = dom.element('BUTTON', { shadowRoot: { activeElement: null } });
	const host = dom.element('DIV', { shadowRoot: { activeElement: deep } });
	const old = dom.element('P');
	old.setAttribute('data-sr-focus', '');
	dom.body.prepend(old);
	for (const active of [button, deep]) {
		dom.body.prepend(active);
		dom.document.activeElement = active === deep ? host : active;
		const marks = [];
		const { setAttribute } = active;
		active.setAttribute = (...given) => (marks.push(given), setAttribute(...given));
		assert.deepEqual(await focusedControl(page), { role: 'button', name: 'Save' });
		assert.deepEqual(marks, [['data-sr-focus', '']]);
		assert.ok(dom.children.every(({ attributes }) => attributes.size === 0));
	}
	assert.deepEqual(page.asked, Array(2).fill(['[data-sr-focus]', { timeout: 5000 }]));
});

test('a focus on no element of the content is no control', async () => {
	const { dom, focusedControl } = open('dry');
	const page = tinyPage(dom);
	const { document } = dom;
	for (const active of [
		null,
		document.body,
		document.documentElement,
		dom.element('IFRAME'),
		dom.element('BUTTON', { isConnected: false })
	]) {
		document.activeElement = active;
		assert.equal(await focusedControl(page), null, String(active?.tagName));
	}
	document.activeElement = dom.element('BUTTON');
	document.hasFocus = () => false;
	assert.equal(await focusedControl(page), null);
	assert.deepEqual(page.asked, []);
});

test('the focus is looked for in each frame, past one that is gone', async () => {
	const { dom, focusedControl } = open('dry');
	const gone = {
		evaluate: async () => {
			throw new Error('detached');
		}
	};
	const elsewhere = { evaluate: async () => false };
	dom.document.activeElement = dom.element('BUTTON');
	const inner = tinyPage(dom, { marked: '- link "Next"' });
	const page = tinyPage(dom, { frames: [gone, elsewhere, inner] });
	assert.deepEqual(await focusedControl(page), { role: 'link', name: 'Next' });
});

test('the dry reader says the tree of the page, from its top each time', async () => {
	const { dom, reader } = open('dry');
	assert.deepEqual([reader.name, reader.landmarks], ['dry', true]);
	const snapshot =
		'- main:\n- navigation "Menu":\n- heading "One" [level=1]\n- heading "Two" [level=2]';
	const page = tinyPage(dom, { snapshot });
	for (let walks = 0; walks < 2; walks++) {
		await reader.toContent(page);
		const said = [];
		for (let count = 0; count < 3; count++) said.push(await reader.nextHeading());
		for (let count = 0; count < 3; count++) said.push(await reader.nextLandmark());
		assert.deepEqual(said, [
			['One, heading, level 1'],
			['Two, heading, level 2'],
			['no next heading'],
			['main landmark'],
			['navigation landmark, Menu'],
			['no next landmark']
		]);
	}
	assert.deepEqual(page.asked[0], ['body', undefined]);
	await reader.start();
	await reader.stop();
});

test('the dry reader says the control a Tab reaches, with its states', async () => {
	const says = async (marked, hasFocus = true) => {
		const { dom, reader } = open('dry');
		const page = tinyPage(dom, { marked });
		await reader.toContent(page);
		if (hasFocus) dom.document.activeElement = dom.element('BUTTON');
		const said = await reader.tab();
		assert.deepEqual(page.keys, ['Tab']);
		return said;
	};
	assert.deepEqual(await says('', false), []);
	for (const [marked, said] of [
		['- button "Save"', 'Save, button'],
		['- textbox "Name"', 'Name, edit'],
		['- searchbox "Find"', 'Find, search edit'],
		['- combobox "Kind" [expanded=false]', 'Kind, combo box, collapsed'],
		['- combobox "Kind" [expanded]', 'Kind, combo box, expanded'],
		['- checkbox "Dark"', 'Dark, check box, not checked'],
		['- checkbox "Dark" [checked]', 'Dark, check box, checked'],
		['- button "Bold" [pressed] [disabled]', 'Bold, button, pressed, unavailable'],
		['- button "Bold" [pressed=false] [disabled=false]', 'Bold, button']
	])
		assert.deepEqual(await says(marked), [said]);
});

test('the dry reader hears each region shown with a text while an action runs', async () => {
	const { dom, world, reader } = open('dry');
	await reader.toContent(tinyPage(dom));
	const region = dom.element('P', { textContent: ' before ' });
	dom.body.prepend(region);
	const heard = await reader.during(async ({ settle }) => {
		await settle();
		const [observer] = dom.observers;
		assert.deepEqual(observer.watched, [
			dom.body,
			{ subtree: true, childList: true, characterData: true, attributes: true }
		]);
		region.textContent = ' Saved\n';
		dom.change();
		region.shown = false;
		dom.change();
		Object.assign(region, { shown: true, textContent: ' ' });
		dom.change();
	});
	assert.deepEqual([heard, dom.observers.size, world.slept], [['Saved'], 0, [300]]);
	assert.equal(
		dom.selected.at(-1),
		'[aria-live]:not([aria-live="off"]), [role="status"], [role="alert"], [role="log"], output'
	);
});
