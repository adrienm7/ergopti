// tools/test/svelte-site/components/site-svelte0-playground-input.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Playground Input Mutation Tests
 * DESCRIPTION:
 * Drives the live part of the playground in Chromium over its fixture: typing
 * on the field, touching the drawn board and the timer.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { run } from '../../../mutation/modules/svelte-site/index.mjs';
import { openPlayground as open } from '../support/site-playground.mjs';

/** The layer the held modifiers show. */
async function showsTheLayers(p) {
	// The four layers.
	const layers = [
		[{ shiftKey: true }, 'shift'],
		[{ modifierAltGraph: true }, 'option'],
		[{ modifierAltGraph: true, shiftKey: true }, 'shift_option'],
		[{}, 'base']
	];
	for (const [modifiers, layer] of layers) {
		await p.key('keydown', 'KeyB', { at: 700, ...modifiers });
		assert.deepEqual(await p.shown(), [layer]);
		assert.deepEqual(await p.down(), [`${layer}:KeyB`]);
		await p.key('keyup', 'KeyB', { at: 710, ...modifiers });
		assert.deepEqual(await p.shown(), [layer]);
		assert.deepEqual(await p.down(), []);
	}
	await p.log();

	// The layer already shown is not toggled again.
	await p.eval(() => {
		window.__changes = [];
		new MutationObserver((all) =>
			window.__changes.push(...all.map((m) => m.target.className))
		).observe(document.getElementById('board'), {
			subtree: true,
			attributes: true,
			attributeFilter: ['class'],
			childList: true
		});
	});
	await p.key('keydown', 'Digit1', { at: 720 });
	await p.key('keyup', 'Digit1', { at: 720 });
	assert.deepEqual(await p.eval(() => window.__changes), []);
	// A code with a quote in it finds no key and breaks nothing.
	await p.key('keydown', 'A"]', { at: 730 });
	await p.key('keyup', 'A"]', { at: 730 });
	await p.log();
}

/** The reader's own edits and what a field cannot do. */
async function editsTheField(p) {
	// No operation: the field is left as the reader put it.
	await p.eval(() => (document.querySelector('textarea').value = 'untouched'));
	await p.queue([]);
	await p.key('keydown', 'KeyB', { at: 800 });
	assert.deepEqual(
		(await p.log()).map(([name]) => name),
		['keydown']
	);
	assert.equal((await p.field())[0], 'untouched');

	// The reader's own edit becomes the text; the selection is the field's.
	await p.page.locator('textarea').fill('hello');
	assert.deepEqual(await p.log(), [['reset']]);
	await p.eval(() => document.querySelector('textarea').setSelectionRange(1, 3));
	const written = (await p.figures())[1];
	// Erasing writes nothing and takes nothing back.
	await p.queue([{ op: 'erase', count: 2 }]);
	await p.key('keydown', 'KeyB', { at: 810 });
	assert.deepEqual((await p.log())[1], ['applyOps', { value: 'hello', start: 1, end: 3 }]);
	assert.deepEqual(await p.field(), ['hel', 3, 3]);
	assert.equal((await p.figures())[1], written);

	// What a field cannot do is said.
	const said = [
		[{ op: 'shortcut', mods: ['ctrl', 'shift'], char: 'c' }, 'Shortcut ctrl + shift + c'],
		[{ op: 'shortcut', mods: ['cmd'], code: 'F5' }, 'Shortcut cmd + F5'],
		[{ op: 'action', action: 'next_tab_now' }, 'Action next tab now'],
		[{ op: 'layer', active: true }, 'Layer on'],
		[{ op: 'other' }, 'Layer on'],
		[{ op: 'layer', active: false }, ''],
		[{ op: 'caps', active: true }, 'CapsWord on'],
		[{ op: 'caps', active: false }, '']
	];
	for (const [op, words] of said) {
		await p.queue([op]);
		await p.key('keydown', 'KeyB', { at: 900 });
		assert.equal(await p.said(), words, JSON.stringify(op));
	}

	// Clear empties everything and gives the field back the focus.
	await p.queue([
		{ op: 'layer', active: true },
		{ op: 'text', text: 'xy' }
	]);
	await p.key('keydown', 'KeyA', { at: 910 });
	await p.log();
	await p.page.click('button');
	assert.deepEqual(await p.log(), [['reset']]);
	assert.deepEqual(await p.field(), ['', 0, 0]);
	assert.deepEqual(await p.figures(), ['0', '0']);
	assert.equal(await p.said(), '');
	assert.equal(await p.eval(() => document.activeElement.tagName), 'TEXTAREA');
	await p.queue([{ op: 'text', text: 'z' }]);
	await p.key('keydown', 'KeyA', { at: 920 });
	assert.deepEqual((await p.log())[1], ['applyOps', { value: '', start: 0, end: 0 }]);
}

async function typing() {
	const p = await open();
	await p.ready();
	await p.log();

	// An ordinary key: kept from the browser, counted, lowered, written.
	await p.queue([{ op: 'text', text: 'ab' }]);
	assert.equal(await p.key('keydown', 'KeyA', { at: 500 }), true);
	assert.deepEqual(await p.log(), [
		['keydown', { code: 'KeyA', shift: false, at: 500 }],
		['applyOps', { value: '', start: 0, end: 0 }]
	]);
	assert.deepEqual(await p.field(), ['ab', 2, 2]);
	assert.deepEqual(await p.figures(), ['1', '2']);
	assert.deepEqual(await p.down(), ['base:KeyA']);

	// A repeat is not counted; Shift moves the key to the layer shown.
	await p.key('keydown', 'KeyA', { at: 510, repeat: true, shiftKey: true });
	assert.deepEqual(await p.figures(), ['1', '2']);
	assert.deepEqual(await p.shown(), ['shift']);
	assert.deepEqual(await p.down(), ['shift:KeyA']);
	await p.log();

	// Its release: time never goes back, and no key stays lowered.
	await p.queue([]);
	assert.equal(await p.key('keyup', 'KeyA', { at: 300 }), true);
	assert.deepEqual(await p.log(), [['keyup', { code: 'KeyA', at: 510 }]]);
	assert.deepEqual(await p.shown(), ['base']);
	assert.deepEqual(await p.down(), []);
	// A key never seen going down is left to the browser.
	assert.equal(await p.key('keyup', 'KeyA', { at: 600 }), false);
	assert.equal(await p.key('keyup', 'KeyB', { at: 600 }), false);
	// A key the browser keeps.
	assert.equal(await p.key('keydown', 'Tab', { at: 600 }), false);
	assert.deepEqual(await p.log(), []);

	await showsTheLayers(p);
	await editsTheField(p);
}

/** The latched modifiers and the key that takes them. */
async function latchesAndTypes(p, key, press) {
	// The modifiers latch and show their layer, without typing.
	const latches = [
		['ShiftLeft', 'shift'],
		['ShiftRight', 'base'],
		['AltLeft', 'option'],
		['ShiftRight', 'shift_option'],
		['AltRight', 'shift']
	];
	for (const [code, layer] of latches) {
		assert.equal(await p.touch(key(code)), true);
		assert.deepEqual(await p.shown(), [layer], code);
	}
	assert.deepEqual(await p.log(), []);
	assert.deepEqual(await p.figures(), ['0', '0']);

	// The next key takes the latches, which then fall.
	await p.eval(() => (window.__now = 40));
	await p.queue([{ op: 'text', text: 'A' }], [{ op: 'text', text: 'b' }]);
	assert.equal(await p.touch(key('KeyA')), true);
	const log = await p.log();
	assert.deepEqual(log[0], press(40, true, false, 'KeyA'));
	assert.deepEqual(log[2], ['keyup', { code: 'KeyA', at: 40 }]);
	const down = `${key('KeyA')}.is-down`;
	await p.page.locator(down).waitFor({ state: 'attached' });
	await p.page.locator(down).waitFor({ state: 'detached' });
	assert.deepEqual(await p.field(), ['Ab', 2, 2]);
	assert.deepEqual(await p.figures(), ['1', '2']);
	assert.deepEqual(await p.shown(), ['base']);
	await p.touch(key('AltRight'));
	await p.eval(() => (window.__now = 10));
	await p.touch(key('KeyB'));
	assert.deepEqual((await p.log())[0], press(40, false, true, 'KeyB'));
	await p.eval(() => (window.__now = 70));
	await p.touch(key('KeyB'));
	const last = await p.log();
	assert.deepEqual(last[0], press(70, false, false, 'KeyB'));
	assert.deepEqual(await p.figures(), ['3', '2']);
}

/** The timer, then the component gone. */
async function ticksAndStops(p, key) {
	// The timer ticks the emulator and writes what it answers.
	assert.deepEqual(await p.eval(() => window.__timers.map(({ ms }) => ms)), [20]);
	await p.eval(() => {
		window.__now = 90;
		window.__tickOps.push([{ op: 'text', text: 'T' }]);
		window.__timers[0].run();
	});
	assert.deepEqual(await p.eval(() => window.__ticks), [90]);
	assert.deepEqual(await p.field(), ['AbT', 3, 3]);

	// Unmounted, the timer is stopped and the board is no longer heard.
	await p.log();
	await p.view.unmount();
	assert.deepEqual(await p.eval(() => window.__cleared), [1]);
	assert.equal(await p.touch(key('KeyA')), false);
	assert.deepEqual(await p.log(), []);
}

async function touching() {
	const p = await open();
	await p.ready();
	await p.log();
	const key = (code) => `#board .is-shown [data-code="${code}"]`;
	const press = (at, shift, option, code) => [
		'keydown',
		{
			code,
			key: '',
			repeat: false,
			caps: false,
			ctrl: false,
			alt: false,
			win: false,
			shift,
			option,
			at
		}
	];

	// Outside a key, nothing.
	assert.equal(await p.touch('#board'), false);
	assert.deepEqual(await p.log(), []);

	// A first touched key types with no modifier at all.
	await p.touch(key('KeyB'));
	assert.deepEqual((await p.log())[0], press(0, false, false, 'KeyB'));
	await p.page.click('button');
	await p.log();

	await latchesAndTypes(p, key, press);
	await ticksAndStops(p, key);
}

await run('site playground input', async () => {
	await typing();
	await touching();
});
