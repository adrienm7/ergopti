// packages/features/hotstrings/web/tests/web/unit/editor_model.test.ts

import { describe, expect, it } from 'vitest';
import {
	DEFAULT_LABELS,
	emptyDraft,
	errorLabel,
	exportToml,
	importToml,
	normalizeDraft,
	parseTags,
	problemLabel,
	removeAt,
	saveDraft,
	validateDraft
} from '../../../src/web/editor_model.js';
import type { Hotstring } from '../../../src/web/types.js';

const btw: Hotstring = { ...emptyDraft(), trigger: 'btw', output: 'by the way' };

describe('drafts', () => {
	it('ships the English labels the editor renders', () => {
		expect(DEFAULT_LABELS).toEqual({
			title: 'Hotstrings',
			empty: 'No hotstring yet.',
			trigger: 'Trigger',
			output: 'Output',
			expand: 'Expands',
			expandTerminator: 'On a terminator (space, punctuation)',
			expandImmediate: 'At once',
			expandEnter: 'On Enter',
			expandTab: 'On Tab',
			expandKey: 'On a custom key',
			key: 'Key',
			terminator: 'Terminator',
			terminatorEcho: 'Typed after the output',
			terminatorConsume: 'Swallowed',
			caseSensitive: 'Case sensitive',
			conformCase: 'Output follows the typed casing',
			wordStart: 'Only at the start of a word',
			description: 'Description',
			tags: 'Tags (comma separated)',
			add: 'New hotstring',
			edit: 'Edit',
			remove: 'Delete',
			save: 'Save',
			cancel: 'Cancel',
			importToml: 'Import TOML',
			exportToml: 'Export TOML',
			importReplace: 'Replace the list on import',
			errorTriggerEmpty: 'The trigger is empty.',
			errorTriggerDuplicate: 'Another hotstring has this trigger.',
			errorKeyMissing: 'Choose the key.',
			errorLine: 'Line {line}: {message}'
		});
	});

	it('starts from the v2 defaults', () => {
		expect(emptyDraft()).toEqual({
			trigger: '',
			output: '',
			expand: 'terminator',
			terminator: 'echo',
			caseSensitive: false,
			wordStart: true
		});
	});

	it('reads comma-separated tags', () => {
		expect(parseTags(' a, ,b ,')).toEqual(['a', 'b']);
		expect(parseTags('')).toEqual([]);
	});

	it('accepts a valid draft and refuses an empty trigger, a duplicate and a missing key', () => {
		expect(validateDraft(btw, [], null)).toEqual([]);
		expect(validateDraft({ ...btw, trigger: '' }, [], null)).toEqual(['trigger-empty']);
		expect(validateDraft({ ...btw, trigger: 'BTW' }, [btw], null)).toEqual(['trigger-duplicate']);
		expect(validateDraft(btw, [btw], 0)).toEqual([]);
		expect(validateDraft({ ...btw, expand: 'immediate' }, [btw], null)).toEqual([]);
		const strict = { ...btw, caseSensitive: true };
		expect(validateDraft({ ...strict, trigger: 'BTW' }, [strict], null)).toEqual([]);
		expect(validateDraft(strict, [strict], null)).toEqual(['trigger-duplicate']);
		expect(validateDraft({ ...btw, expand: 'key' }, [], null)).toEqual(['key-missing']);
	});

	it('folds the case unless both hotstrings are case sensitive', () => {
		const strict = { ...btw, caseSensitive: true };
		expect(validateDraft({ ...btw, trigger: 'BTW' }, [strict], null)).toEqual([
			'trigger-duplicate'
		]);
		expect(validateDraft({ ...strict, trigger: 'BTW' }, [btw], null)).toEqual([
			'trigger-duplicate'
		]);
		expect(
			validateDraft({ ...strict, trigger: 'BTW' }, [{ ...strict, trigger: 'btw' }], null)
		).toEqual([]);
		expect(validateDraft({ ...btw, trigger: 'omw' }, [btw], null)).toEqual([]);
	});

	it('labels each problem', () => {
		expect(problemLabel('trigger-empty', DEFAULT_LABELS)).toBe(DEFAULT_LABELS.errorTriggerEmpty);
		expect(problemLabel('trigger-duplicate', DEFAULT_LABELS)).toBe(
			DEFAULT_LABELS.errorTriggerDuplicate
		);
		expect(problemLabel('key-missing', DEFAULT_LABELS)).toBe(DEFAULT_LABELS.errorKeyMissing);
	});

	it('drops unused fields and keeps used ones', () => {
		expect(
			normalizeDraft({ ...btw, key: 'F2', conformCase: true, description: '', tags: [] })
		).toEqual(btw);
		const used = {
			...btw,
			expand: 'key' as const,
			key: 'F2',
			conformCase: false,
			description: 'd',
			tags: ['t']
		};
		expect(normalizeDraft(used)).toEqual(used);
		expect(normalizeDraft({ ...btw, caseSensitive: true, conformCase: false })).toEqual({
			...btw,
			caseSensitive: true
		});
	});
});

describe('list edits', () => {
	it('appends, replaces and removes', () => {
		const list = saveDraft([], btw, null);
		expect(list).toEqual([btw]);
		const other = { ...btw, trigger: 'omw' };
		expect(saveDraft([btw, btw], other, 1)).toEqual([btw, other]);
		expect(removeAt([btw, other], 0)).toEqual([other]);
	});

	it('imports by appending or replacing, and exports v2', () => {
		const text = exportToml([btw]);
		expect(importToml([btw], text, false).list).toEqual([btw, btw]);
		expect(importToml([btw], text, true)).toEqual({ list: [btw], errors: [] });
		expect(importToml([], 'a = ?', true).errors).toEqual([
			{ line: 1, message: 'unsupported value' }
		]);
	});

	it('formats an import error', () => {
		expect(errorLabel({ line: 3, message: 'bad' }, DEFAULT_LABELS)).toBe('Line 3: bad');
	});
});
