// packages/features/hotstrings/web/tests/web/unit/typing_session.ts

/**
 * Types a text into the typography engine the way a driver does: one character
 * at a time, a buffer of the last characters, the edits applied to a screen.
 * The command characters are those of typography.cases.json (`_comment`).
 */

import { readFileSync } from 'node:fs';
import {
	TypographyEngine,
	type TypographyData,
	type TypographyEdit,
	type TypographySettings
} from '../../../src/web/index.js';
import { repositoryPath } from './repository_root.js';

export const DATA = JSON.parse(
	readFileSync(repositoryPath('hotstrings.catalog', 'common/typography.json'), 'utf8')
) as TypographyData;

export const DEFAULTS: TypographySettings = {
	language: 'fr',
	apostrophe: true,
	quotes: true,
	spaces: true,
	ellipsis: true,
	dashes: true
};

const PAUSE = '⏸';
const MOVED = '⎋';
const BACKSPACE = '⌫';
/** How much of the end of the screen stays at hand, well past what the engine reads. */
const END_CHARS = 1000;

/** Replaces the end of a text; a buffer emptied by a pause may be shorter than the edit. */
function replaceTail(text: string, tail: string, by: string): string {
	return text.slice(0, Math.max(0, text.length - tail.length)) + by;
}

/**
 * What the application shows. Only its end can change, so what is above it is kept
 * apart: an edit that took the whole text again made a novel cost its length squared.
 */
class Screen {
	private readonly above: string[] = [];
	private end = '';

	/** Adds what was typed. */
	add(text: string): void {
		this.end += text;
		if (this.end.length < 2 * END_CHARS) return;
		this.above.push(this.end.slice(0, -END_CHARS));
		this.end = this.end.slice(-END_CHARS);
	}

	/** @returns Whether the screen ends with this text. */
	endsWith(tail: string): boolean {
		this.reach(tail.length);
		return this.end.endsWith(tail);
	}

	/** Replaces the end of the screen, of the length of `tail`. */
	replace(tail: string, by: string): void {
		this.reach(tail.length);
		this.end = replaceTail(this.end, tail, by);
	}

	/** @returns The whole text. */
	text(): string {
		return this.above.join('') + this.end;
	}

	/** Takes back from above what an edit of this length needs. */
	private reach(length: number): void {
		while (this.end.length < length && this.above.length > 0)
			this.end = this.above.pop() + this.end;
	}
}

/**
 * @param typed The text and its commands.
 * @param changes Settings that differ from the defaults.
 * @returns What the application shows.
 */
export function typeText(typed: string, changes: Partial<TypographySettings> = {}): string {
	const engine = new TypographyEngine(DATA, { ...DEFAULTS, ...changes });
	const screen = new Screen();
	let buffer = '';
	let known = true;
	let last: TypographyEdit | null = null;
	for (const char of typed) {
		if (char === PAUSE) {
			engine.hold(buffer);
			buffer = '';
			known = true;
		} else if (char === MOVED) {
			buffer = '';
			known = false;
			last = null;
		} else if (char === BACKSPACE) {
			const undone = last;
			last = null;
			if (undone !== null) engine.undone(undone.erase);
			const [tail, by] = undone === null ? [' ', ''] : [undone.insert, undone.erase];
			screen.replace(tail, by);
			buffer = replaceTail(buffer, tail, by);
		} else {
			const edit = engine.typed(char, buffer, known);
			screen.add(char);
			buffer += char;
			if (edit !== null) {
				if (!screen.endsWith(edit.erase))
					throw new Error('an edit must take away what the screen ends with');
				screen.replace(edit.erase, edit.insert);
				buffer = replaceTail(buffer, edit.erase, edit.insert);
			}
			last = edit !== null && edit.undoable ? edit : null;
			if (buffer.length > DATA.context_chars) {
				buffer = buffer.slice(-DATA.context_chars);
				known = false;
			}
		}
	}
	return screen.text();
}
