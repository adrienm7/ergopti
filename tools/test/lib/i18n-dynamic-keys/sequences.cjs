// tools/test/lib/i18n-dynamic-keys/sequences.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Key Families
 * DESCRIPTION:
 * The run-time key families of the shortcut sequence editor: its texts name the
 * problems the shared sequence check reports (ADR 013).
 * ==============================================================================
 */

'use strict';

const ctx = require('./context.cjs');

const SEQUENCE_WORDS = ctx.repoRel('ergoptia.shared', 'ui/shortcut_sequences_editor/words.js');
const SEQUENCE_CHECK = ctx.repoRel('ergoptia.shared', 'shortcuts/engine/sequences/check.lua');

module.exports = [
	{
		prefix: 'shortcut_sequences.editor.problem.',
		files: [SEQUENCE_WORDS],
		source:
			'the problems of the shared sequence check (check.lua REFUSALS and WARNINGS): the two kinds of clash share one text',
		keys: () => {
			const declared = /M\.REFUSALS = \{[\s\S]*?M\.WARNINGS = \{.*\}/.exec(
				ctx.read(SEQUENCE_CHECK)
			);
			if (!declared) throw new Error(`${SEQUENCE_CHECK} declares no problem kinds`);
			const kinds = [...declared[0].matchAll(/(\w+) = true/g)].map(([, kind]) =>
				['prefix', 'double_vs_sequence'].includes(kind) ? 'overlap' : kind
			);
			if (kinds.length === 0) throw new Error('no sequence problem found');
			return ctx.keysOf('shortcut_sequences.editor.problem.', [...new Set(kinds)]);
		}
	}
];
