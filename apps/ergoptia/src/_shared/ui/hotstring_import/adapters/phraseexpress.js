// _shared/ui/hotstring_import/adapters/phraseexpress.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — PhraseExpress
 * DESCRIPTION:
 * PhraseExpress keeps its phrases in a .pexdb database (.pxp before v16)
 * whose layout is not published, and has no CSV export. The how-to page has
 * the user copy each folder's autotext and phrase columns into a table; this
 * reader takes that table (autotext, phrase, description, folder) and
 * translates the macros a copied phrase shows as text.
 *
 * FEATURES & RATIONALE:
 * 1. Macros: {#insertclipboard} the clipboard, {#TAB} {#ENTER} {#ESC} and the
 *    arrows keys; {#input …} and {#form…} ask for a value, {#autotext …}
 *    nests a phrase, {#cond}, {#calc} and the rest run logic: skipped and
 *    listed.
 * 2. Never picked by detection alone: the user names the source, as a
 *    PhraseExpress table looks like any other.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
HOTSTRING_IMPORT.registerFormat({
	id: 'phraseexpress',

	detect(source) {
		return source.files.length === 1 &&
			/\{#(insertclipboard|autotext|input)\b/i.test(source.files[0].text)
			? 0.6
			: 0;
	},

	parse(source, ctx, collect) {
		const KEYS = {
			tab: 'tab',
			enter: 'enter',
			esc: 'escape',
			left: 'left',
			right: 'right',
			up: 'up',
			down: 'down',
			home: 'home',
			end: 'end',
			bksp: 'backspace',
			del: 'delete',
			space: 'space'
		};
		const translate = (body) =>
			ctx.translate(body, /\{#(\w+)([^{}]*)\}/g, (found, builder) => {
				const name = found[1].toLowerCase();
				if (name === 'insertclipboard') builder.variable('clipboard');
				else if (KEYS[name])
					builder.key(KEYS[name], Number((/-count\s+(\d+)/.exec(found[2]) || [])[1]) || 1);
				else if (name === 'input' || name.startsWith('form')) return ctx.SKIP.FORM;
				else if (name === 'autotext' || name === 'insert') return ctx.SKIP.NESTED_SNIPPET;
				else return ctx.SKIP.UNSUPPORTED_VARIABLE;
				return true;
			});
		for (const file of source.files)
			ctx.readTable(file, collect, {
				headers: {
					trigger: ['autotext', 'abbreviation'],
					output: ['phrase', 'content', 'text'],
					label: ['description', 'name'],
					category: ['folder']
				},
				positional: ['trigger', 'output', 'label'],
				translate,
				category: []
			});
	}
});
