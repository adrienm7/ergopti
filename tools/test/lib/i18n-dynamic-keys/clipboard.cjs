// tools/test/lib/i18n-dynamic-keys/clipboard.cjs

/**
 * ==============================================================================
 * MODULE: Clipboard History Key Families
 * DESCRIPTION:
 * The run-time key families of the clipboard history's page: it names what a
 * copy is and what joins several, both told by the rules file the page is given.
 * ==============================================================================
 */

'use strict';

const ctx = require('./context.cjs');

const RULES = ctx.repoRel('ergoptia.shared', 'clipboard/clipboard.json');
const page = (name) => ctx.repoRel('lab.ui', `clipboard_history/page/${name}.js`);

// What the page answers for a copy no rule recognizes, and for a picture.
const BESIDE_THE_RULES = ['text', 'image'];

// The kinds a whole copy may be: those a rule recognizes.
const wholeKinds = (rules) => Object.keys(rules.kinds).filter((kind) => rules.kinds[kind].pattern);

module.exports = [
	{
		prefix: 'clipboard_history.kind.',
		files: [page('detail'), page('words')],
		source: 'the kinds with a pattern and the parts of clipboard.json, a plain text and a picture',
		keys: () => {
			const rules = ctx.json(RULES);
			return ctx.keysOf('clipboard_history.kind.', [
				...new Set([
					...wholeKinds(rules),
					...rules.parts.map((part) => part.kind),
					...BESIDE_THE_RULES
				])
			]);
		}
	},
	{
		prefix: 'clipboard_history.join.',
		files: [page('view')],
		source: 'the joins of clipboard.json',
		keys: () =>
			ctx.keysOf(
				'clipboard_history.join.',
				ctx.json(RULES).joins.map((join) => join.id)
			)
	}
];
