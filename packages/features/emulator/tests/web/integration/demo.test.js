// packages/features/emulator/tests/web/integration/demo.test.js

/**
 * ==============================================================================
 * MODULE: Emulator Demo Page Test
 * DESCRIPTION:
 * A visit to the demo page: what it writes, what its field holds once keys are
 * pressed, and what each control changes.
 *
 * ROOT CAUSE ENCODED:
 * The page stops every key press before the browser types it. A part wired badly
 * leaves a field that takes nothing, on a page that still opens.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { CATALOGUE, compileLayout } from '@ergopti/layouts';
import { DEFAULT_MAGIC_KEY } from '@ergopti/keyboard-web';
import { defaultSelection, loadCatalogue } from '@ergopti/hotstrings/web';
import { textPlanner } from '../../../src/web/index.js';
import demoServer from '../../../vite.config.js';
import { openDemo } from './demo_page.js';

const { alias } = demoServer.resolve;
const { labels, samples } = JSON.parse(
	fs.readFileSync(path.join(alias['#emulator-languages'], 'english', 'demo.json'), 'utf8')
);

/** Hands on the keyboard of an open page. */
function handsOn({ clock, parts, form }) {
	const field = parts['.emu-field textarea'];
	const press = (code, held = {}) => {
		let stopped = false;
		const at = (clock.now += 40);
		field.fire('keydown', {
			code,
			timeStamp: at,
			getModifierState: () => false,
			preventDefault: () => (stopped = true),
			...held
		});
		return stopped;
	};
	const lift = (code, after = 80) => {
		let stopped = false;
		const timeStamp = (clock.now += after);
		field.fire('keyup', { code, timeStamp, preventDefault: () => (stopped = true) });
		return stopped;
	};
	const layout = () => {
		const entry = CATALOGUE.find(({ id }) => id === form.elements.layout.value);
		const file = path.join(alias['#layouts-registry'], entry.file);
		return compileLayout(fs.readFileSync(file, 'utf8'), entry.keycode_convention);
	};
	const type = (text) => {
		const steps = textPlanner(layout(), (code) => code)(text);
		assert.ok(steps, `the layout types ${text}`);
		for (const { key, mods } of steps) {
			const altGraph = mods.includes('altgr');
			press(key, {
				shiftKey: mods.includes('shift'),
				getModifierState: (name) => altGraph && name === 'AltGraph'
			});
			lift(key);
		}
	};
	return { field, press, lift, type };
}

/** The figures the page shows, by their label. */
const figures = ({ parts }) => {
	const shown = parts['.emu-metrics dl'].children.map(({ textContent }) => textContent);
	return Object.fromEntries(
		shown.flatMap((text, at) => (at % 2 ? [] : [[text, Number(shown[at + 1])]]))
	);
};
const events = ({ parts }) =>
	parts['.emu-events ol'].children.map(({ textContent }) => textContent);
/** Picks a value or ticks a box, as the reader does, and lets the page build again. */
async function change({ form }, name, facts) {
	Object.assign(form.elements[name], facts);
	await form.fire('change', { target: { name } });
}

test('the page opens on its words, its layouts and its first sample', async (t) => {
	const page = await openDemo(t);
	for (const { dataset, textContent } of page.labelled) {
		assert.ok(textContent, dataset.label);
		assert.doesNotMatch(textContent, /[{}]/, 'every product name is written');
	}
	assert.equal(page.parts['.emu-status'].hidden, true);
	assert.equal(page.form.hidden, false);
	const { layout, sample } = page.form.elements;
	assert.deepEqual(
		layout.options.map(({ value }) => value),
		CATALOGUE.map(({ id }) => id)
	);
	assert.equal(layout.options.filter(({ selected }) => selected).length, 1);
	assert.equal(page.parts['.emu-sample'].textContent, samples[0].text);
	await change(page, 'sample', { value: samples[1].id });
	assert.equal(page.parts['.emu-sample'].textContent, samples[1].text);
	assert.equal(sample.options.length, samples.length);
});

test('the field holds what the keys type, never what the browser would', async (t) => {
	const page = await openDemo(t);
	const { field, press, lift, type } = handsOn(page);
	assert.equal(press('KeyA'), true, 'the browser types nothing on a press');
	assert.equal(lift('KeyA'), true, 'nor on a release');
	press('Backspace');
	lift('Backspace');
	assert.equal(field.value, '');
	type('the lazy dog');
	assert.equal(field.value, 'the lazy dog');
	assert.equal(field.selectionStart, field.value.length);
	assert.ok(figures(page)[labels.keystrokes] >= 'the lazy dog'.length);
	assert.ok(figures(page)[labels.wpm] > 0);
});

test('a key typed after the caret moved goes where the caret is', async (t) => {
	const page = await openDemo(t);
	const { field, type } = handsOn(page);
	type('dog');
	page.form.elements.caps_word.fire('click');
	const click = { type: 'pointerdown', pointerType: 'mouse', button: 0, timeStamp: page.clock.now };
	field.fire('pointerdown', click);
	assert.equal(events(page)[0], `${labels.caps_word}: ↑`, 'a click ends CapsWord');
	field.setSelectionRange(0, 0);
	type('a');
	assert.equal(field.value, 'adog');
});

test('the repeat key saves a key while its box is ticked, and is typed once it is not', async (t) => {
	const page = await openDemo(t);
	const { field, type } = handsOn(page);
	type('po');
	type(DEFAULT_MAGIC_KEY);
	assert.equal(field.value, 'poo');
	const off = { checked: false };
	for (const name of ['repeat_key', 'hotstrings', 'tap_hold', 'nav_layer'])
		await change(page, name, off);
	assert.equal(field.value, '', 'a new keyboard starts on an empty field');
	type('po');
	type(DEFAULT_MAGIC_KEY);
	assert.equal(field.value, `po${DEFAULT_MAGIC_KEY}`);
	assert.equal(figures(page)[labels.saved], 0);
});

test('a shipped hotstring is replaced as its last key is typed, and counted', async (t) => {
	const folder = alias['#hotstrings-catalogue'];
	const read = (file) => JSON.parse(fs.readFileSync(path.join(folder, file), 'utf8'));
	const index = read('index.json');
	const list = await loadCatalogue(index, defaultSelection(index, 'recommended'), async (file) =>
		read(file)
	);
	const plain = ({ trigger, output, expand }) =>
		expand === 'terminator' && /^[a-z]{3,6}$/.test(trigger) && /^[a-z]+$/.test(output);
	const { trigger, output } = list.find(
		(one) => plain(one) && one.output.length > one.trigger.length
	);
	const page = await openDemo(t);
	const { field, type } = handsOn(page);
	type(`${trigger} `);
	assert.equal(field.value, `${output} `);
	assert.ok(figures(page)[labels.saved] > 0);
});

test('the French typography is applied once its box is ticked', async (t) => {
	const page = await openDemo(t);
	const { field, type } = handsOn(page);
	await change(page, 'typography', { checked: true });
	type("l'or...");
	assert.equal(field.value, 'l\u2019or\u2026');
});

test('the button turns CapsWord on for one word, says so and gives the field back', async (t) => {
	const page = await openDemo(t);
	const { field, type } = handsOn(page);
	page.form.elements.caps_word.fire('click');
	assert.equal(field.focused, true);
	assert.equal(events(page)[0], `${labels.caps_word}: ↓`);
	type('dog day');
	assert.equal(field.value, 'DOG day');
	assert.equal(events(page)[0], `${labels.caps_word}: ↑`);
});

test('what a field cannot do is listed: a layer held, a shortcut sent', async (t) => {
	const page = await openDemo(t);
	const { field, press, lift } = handsOn(page);
	press('AltLeft');
	page.clock.now += 400;
	page.tick();
	assert.match(events(page)[0], new RegExp(`^${labels.layer_on}: .+ ↓$`));
	lift('AltLeft');
	assert.match(events(page)[0], new RegExp(`^${labels.layer_on}: .+ ↑$`));
	press('CapsLock');
	page.clock.now += 400;
	page.tick();
	press('KeyA');
	lift('KeyA');
	lift('CapsLock');
	assert.ok(events(page).some((text) => new RegExp(`^${labels.shortcut}: ctrl \\+ .+`).test(text)));
	press('F5', { ctrlKey: true });
	lift('F5');
	assert.equal(events(page)[0], `${labels.shortcut}: ctrl + F5`, 'a key without a character');
	press('ShiftLeft');
	lift('ShiftLeft');
	assert.equal(events(page)[0], `${labels.action}: copy`);
	assert.equal(field.value, '', 'and none of it is typed');
});

test('a script that does not load is told to the reader', async (t) => {
	const page = await openDemo(t, { broken: true });
	assert.match(page.error.message, /did not load/);
	assert.equal(page.parts['.emu-status'].textContent, page.error.message);
	assert.equal(page.parts['.emu-status'].hidden, false);
	assert.equal(page.form.hidden, true, 'the controls stay away');
});

test('a data file, a label or a product name the page lacks is told by its name', async (t) => {
	const saying = async (files, message) => {
		const { error, parts } = await openDemo(t, { files });
		assert.equal(error?.message, message);
		assert.equal(parts['.emu-status'].textContent, message);
	};
	const relabelled = (change) => ({
		edit: (file, content) =>
			file.endsWith('demo.json') ? { ...content, labels: change({ ...content.labels }) } : content
	});
	await saying(
		{ has: (file) => !file.endsWith('demo.json') },
		'demo: no file ending /english/demo.json'
	);
	await saying(
		relabelled(({ field: _field, ...others }) => others),
		'demo: no label field'
	);
	await saying(
		relabelled((all) => ({ ...all, title: 'Try {@nobody}' })),
		'demo: no product name nobody'
	);
});

test('a one-shot Shift gives the next key its capital, by what the layout types there', async (t) => {
	const page = await openDemo(t);
	const { field, press, lift, type } = handsOn(page);
	press('ControlRight');
	lift('ControlRight');
	type('dog');
	assert.equal(field.value, 'Dog');
});

test('a key the field has no use for changes nothing and is not listed', async (t) => {
	const page = await openDemo(t);
	const { field, press, lift, type } = handsOn(page);
	type('dog');
	press('F5');
	lift('F5');
	assert.equal(field.value, 'dog');
	assert.deepEqual(events(page), []);
});

test('the demo server refuses to start outside the repository', async (t) => {
	t.mock.method(fs, 'existsSync', () => false);
	await assert.rejects(import('../../../vite.config.js?no-repository'), {
		message: 'no repository above the emulator demo'
	});
});
