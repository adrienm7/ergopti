// packages/features/hotstrings/web/tests/web/unit/HotstringEditor_form_state.test.ts
// @vitest-environment jsdom

// The form shows the hotstring it was opened on, and nothing left of the one before: its boxes,
// its tags, its problems. A submit stays in the page, and every label names one field.

import { flushSync, mount, unmount } from 'svelte';
import { afterEach, describe, expect, it, vi } from 'vitest';
import HotstringEditor from '../../../src/web/HotstringEditor.svelte';
import { DEFAULT_LABELS, emptyDraft } from '../../../src/web/editor_model.js';
import type { Hotstring } from '../../../src/web/types.js';

const of = (trigger: string, more: Partial<Hotstring> = {}): Hotstring => ({
	...emptyDraft(),
	trigger,
	output: `${trigger}!`,
	...more
});
const apps: Record<string, unknown>[] = [];

afterEach(() => {
	for (const app of apps.splice(0)) unmount(app);
	document.body.innerHTML = '';
});

function open(...hotstrings: Hotstring[]) {
	const onchange = vi.fn();
	const target = document.createElement('div');
	document.body.append(target);
	apps.push(mount(HotstringEditor, { target, props: { hotstrings, onchange } }));
	flushSync();
	const press = (label: string, at = 0) => {
		const named = Array.from(target.querySelectorAll('button')).filter((button) =>
			button.textContent!.trim().startsWith(label)
		);
		named[at]!.click();
		flushSync();
	};
	const labelled = (text: string) =>
		Array.from(target.querySelectorAll('label')).find((label) =>
			label.textContent!.trim().startsWith(text)
		);
	const field = (text: string) => {
		const label = labelled(text)!;
		return (
			label.htmlFor ? document.getElementById(label.htmlFor) : label.querySelector('input')
		) as HTMLInputElement;
	};
	return { target, onchange, press, labelled, field };
}

describe('the form', () => {
	it('shows whether the output follows the typed casing', () => {
		const { press, field } = open(of('one', { conformCase: false }), of('two'));
		press('Edit', 0);
		expect(field(DEFAULT_LABELS.conformCase).checked).toBe(false);
		press('Edit', 1);
		expect(field(DEFAULT_LABELS.conformCase).checked).toBe(true);
	});

	it('writes the tags as they are typed, none for a hotstring without', () => {
		const { press, field } = open(of('one', { tags: ['mail', 'work'] }), of('two'));
		press('Edit', 0);
		expect(field(DEFAULT_LABELS.tags).value).toBe('mail, work');
		press('Edit', 1);
		expect(field(DEFAULT_LABELS.tags).value).toBe('');
	});

	it('forgets the problems of the hotstring before', () => {
		const { target, press } = open(of('one'));
		expect(target.querySelector('form')).toBeNull();
		const problems = () => target.querySelector('form [role=alert]');
		press(DEFAULT_LABELS.add);
		expect(problems()).toBeNull();
		press(DEFAULT_LABELS.save);
		expect(problems()?.children).toHaveLength(1);
		press('Edit');
		expect(problems()).toBeNull();
	});

	it('asks for the key only of a hotstring that waits for one', () => {
		const { press, labelled } = open(of('one'), of('two', { expand: 'key', key: 'F2' }));
		const asksKey = () => labelled(DEFAULT_LABELS.key) !== undefined;
		press('Edit', 0);
		expect(asksKey()).toBe(false);
		press('Edit', 1);
		expect(asksKey()).toBe(true);
	});

	it('keeps a submit in the page', () => {
		const { target, press } = open(of('one'));
		press('Edit');
		const submit = new Event('submit', { bubbles: true, cancelable: true });
		target.querySelector('form')!.dispatchEvent(submit);
		expect(submit.defaultPrevented).toBe(true);
	});

	it('names each field once, two editors on one page included', () => {
		const editors = [open(of('one')), open(of('one'))];
		for (const { press } of editors) press('Edit');
		const ids = Array.from(document.querySelectorAll('[id]')).map(({ id }) => id);
		expect(new Set(ids).size).toBe(ids.length);
		for (const { target } of editors) {
			const title = target.querySelector('h2')!;
			expect(title.id).toMatch(/^hse-[a-z0-9]{1,6}-title$/);
			for (const part of ['section', 'form'])
				expect(target.querySelector(part)!.getAttribute('aria-labelledby')).toBe(title.id);
		}
	});
});
