// packages/features/hotstrings-web/tests/web/unit/typing_session.ts

/**
 * Types a text into the typography engine the way a driver does: one character
 * at a time, a buffer of the last characters, the edits applied to a screen.
 * The command characters are those of typography_vectors.json (`_comment`).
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
	language: 'french',
	apostrophe: true,
	quotes: true,
	spaces: true,
	ellipsis: true,
	dashes: true
};

const PAUSE = '⏸';
const MOVED = '⎋';
const BACKSPACE = '⌫';

/** Replaces the end of a text; a buffer emptied by a pause may be shorter than the edit. */
function replaceTail(text: string, tail: string, by: string): string {
	return text.slice(0, Math.max(0, text.length - tail.length)) + by;
}

/**
 * @param typed The text and its commands.
 * @param changes Settings that differ from the defaults.
 * @returns What the application shows.
 */
export function typeText(typed: string, changes: Partial<TypographySettings> = {}): string {
	const engine = new TypographyEngine(DATA, { ...DEFAULTS, ...changes });
	let screen = '';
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
			screen = replaceTail(screen, tail, by);
			buffer = replaceTail(buffer, tail, by);
		} else {
			const edit = engine.typed(char, buffer, known);
			screen += char;
			buffer += char;
			if (edit !== null) {
				if (!screen.endsWith(edit.erase))
					throw new Error('an edit must take away what the screen ends with');
				screen = replaceTail(screen, edit.erase, edit.insert);
				buffer = replaceTail(buffer, edit.erase, edit.insert);
			}
			last = edit !== null && edit.undoable ? edit : null;
			if (buffer.length > DATA.context_chars) {
				buffer = buffer.slice(-DATA.context_chars);
				known = false;
			}
		}
	}
	return screen;
}
