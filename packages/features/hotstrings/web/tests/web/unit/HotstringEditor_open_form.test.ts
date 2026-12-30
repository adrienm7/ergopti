// packages/features/hotstrings/web/tests/web/unit/HotstringEditor_open_form.test.ts
// @vitest-environment jsdom

// The list can change while the form is open: a row deleted, a file imported. What is saved must
// still be the hotstring that was opened, never the one that took its place. A file that cannot
// be read must not empty the list it was meant to replace.

import { flushSync, mount, unmount } from 'svelte';
import { afterEach, describe, expect, it, vi } from 'vitest';
import HotstringEditor from '../../../src/web/HotstringEditor.svelte';
import { emptyDraft } from '../../../src/web/editor_model.js';
import { serializeHotstrings } from '../../../src/web/toml.js';
import type { Hotstring } from '../../../src/web/types.js';

const of = (trigger: string): Hotstring => ({ ...emptyDraft(), trigger, output: `${trigger}!` });
let app: Record<string, unknown> | null = null;

afterEach(() => {
	if (app) unmount(app);
	app = null;
	document.body.innerHTML = '';
});

/** The editor over three hotstrings, and the gestures of its user. */
function open(triggers = ['one', 'two', 'three']) {
	const onchange = vi.fn();
	const target = document.createElement('div');
	document.body.append(target);
	app = mount(HotstringEditor, { target, props: { hotstrings: triggers.map(of), onchange } });
	flushSync();
	const press = (label: string, row = '') => {
		const found = Array.from(target.querySelectorAll('button')).filter(
			(button) => button.textContent!.replace(/\s/g, '') === `${label}${row}`.replace(/\s/g, '')
		);
		expect(found).toHaveLength(1);
		found[0]!.click();
		flushSync();
	};
	const output = () => target.querySelector('textarea') as HTMLTextAreaElement;
	const write = (text: string) => {
		output().value = text;
		output().dispatchEvent(new Event('input', { bubbles: true }));
		flushSync();
	};
	const load = async (text: string, replace: boolean) => {
		const box = Array.from(target.querySelectorAll('label')).find((label) =>
			label.textContent!.includes('Replace the list')
		)!.firstElementChild as HTMLInputElement;
		box.checked = replace;
		box.dispatchEvent(new Event('change', { bubbles: true }));
		const input = target.querySelector('input[type=file]') as HTMLInputElement;
		const file = new File([text], 'h.toml');
		// jsdom's File has no text(); every browser has it.
		Object.defineProperty(file, 'text', { value: async () => text });
		Object.defineProperty(input, 'files', { value: [file], configurable: true });
		input.dispatchEvent(new Event('change', { bubbles: true }));
		await new Promise((resolve) => setTimeout(resolve, 0));
		flushSync();
	};
	const saved = () =>
		Object.fromEntries(
			(onchange.mock.lastCall![0] as Hotstring[]).map(({ trigger, output }) => [trigger, output])
		);
	return { target, press, output, write, load, saved, onchange };
}

describe('the form while the list changes', () => {
	it('saves the hotstring that was opened after one above it is deleted', () => {
		const { press, write, saved } = open();
		press('Edit', 'two');
		write('changed');
		press('Delete', 'one');
		press('Save');
		expect(saved()).toEqual({ two: 'changed', three: 'three!' });
	});

	it('keeps what is being written when a file is added to the list', async () => {
		const { press, output, write, load, saved } = open();
		press('Edit', 'three');
		write('changed');
		await load(serializeHotstrings([of('four')]), false);
		expect(output().value).toBe('changed');
		press('Save');
		expect(saved()).toEqual({ one: 'one!', two: 'two!', three: 'changed', four: 'four!' });
	});

	it('closes when the hotstring it holds is deleted', () => {
		const { target, press } = open();
		press('Edit', 'two');
		press('Delete', 'two');
		expect(target.querySelector('form')).toBeNull();
	});

	it('adds what was written when a file replaced the hotstring it held', async () => {
		const { press, write, load, saved } = open();
		press('Edit', 'two');
		write('changed');
		await load(serializeHotstrings([of('four'), of('five'), of('six')]), true);
		press('Save');
		expect(saved()).toEqual({ four: 'four!', five: 'five!', six: 'six!', two: 'changed' });
	});

	it('keeps the form of another hotstring, and a new one, through a deletion', () => {
		const { target, press, write, saved } = open();
		press('New hotstring');
		write('none');
		press('Delete', 'one');
		expect(target.querySelector('form')).not.toBeNull();
		press('Cancel');
		press('Edit', 'two');
		write('changed');
		press('Delete', 'three');
		press('Save');
		expect(saved()).toEqual({ two: 'changed' });
	});

	it('keeps the list when the file meant to replace it holds no hotstring', async () => {
		const { target, press, write, load, onchange, saved } = open();
		press('Edit', 'two');
		write('changed');
		await load('this is no TOML', true);
		expect(onchange).not.toHaveBeenCalled();
		expect(target.querySelectorAll('code')).toHaveLength(3);
		expect(target.querySelector('[role=alert]')!.textContent).toContain('Line 1');
		press('Save');
		expect(saved()).toEqual({ one: 'one!', two: 'changed', three: 'three!' });
	});

	it('empties the list when the file meant to replace it is empty and right', async () => {
		const { target, load } = open();
		await load(serializeHotstrings([]), true);
		expect(target.querySelectorAll('code')).toHaveLength(0);
	});
});
