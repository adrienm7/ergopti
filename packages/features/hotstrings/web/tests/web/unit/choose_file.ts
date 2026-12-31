// packages/features/hotstrings/web/tests/web/unit/choose_file.ts

import { flushSync } from 'svelte';

/** Chooses a file of this content in an editor, as its user does, and waits until it is read. */
export async function chooseFile(editor: HTMLElement, content: string) {
	const input = editor.querySelector('input[type=file]') as HTMLInputElement;
	const file = new File([content], 'h.toml');
	// jsdom's File has no text(); every browser has it.
	Object.defineProperty(file, 'text', { value: async () => content });
	Object.defineProperty(input, 'files', { value: [file], configurable: true });
	input.dispatchEvent(new Event('change', { bubbles: true }));
	await new Promise((resolve) => setTimeout(resolve, 0));
	flushSync();
}
