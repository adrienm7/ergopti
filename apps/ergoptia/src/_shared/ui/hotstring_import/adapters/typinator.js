// _shared/ui/hotstring_import/adapters/typinator.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Typinator
 * DESCRIPTION:
 * Reads a Typinator set exported as tab-delimited text or CSV (Action menu >
 * Export…): one abbreviation and its expansion per row. The .tyset bundle is
 * Typinator's own format and is not read: the how-to page exports text.
 *
 * FEATURES & RATIONALE:
 * 1. Markers: {clip} is the clipboard, {tab} and {return} keys, the date
 *    markers {YYYY} {YY} {MM} {M} {DD} {D} {NN} {hh} {mm} {ss} a date;
 *    {{?…}} asks for a value, {"…"} nests an abbreviation, {/AppleScript …}
 *    and the other {/…} functions run code: skipped and listed.
 * 2. The set's file name becomes the category.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
HOTSTRING_IMPORT.registerFormat({
	id: 'typinator',

	detect(source) {
		return source.files.length === 1 &&
			/\{clip\}|\{\{\?|\{YYYY\}|\{\/(AppleScript|Uppercase)/.test(source.files[0].text)
			? 0.6
			: 0;
	},

	parse(source, ctx, collect) {
		const DATES = {
			YYYY: 'YYYY',
			YY: 'YY',
			MM: 'MM',
			M: 'MM',
			DD: 'DD',
			D: 'DD',
			NN: 'MMMM',
			hh: 'HH',
			mm: 'mm',
			ss: 'ss'
		};
		const translate = (body) =>
			ctx.translate(
				body,
				/\{\{[^{}]*\}\}|\{"[^"]*"\}|\{\/[^{}]*\}|\{(clip|tab|return|YYYY|YY|MM|M|DD|D|NN|hh|mm|ss)\}/g,
				(found, builder) => {
					const [whole, name] = found;
					if (whole.startsWith('{{')) return ctx.SKIP.FORM;
					if (whole.startsWith('{"')) return ctx.SKIP.NESTED_SNIPPET;
					if (whole.startsWith('{/')) return ctx.SKIP.SCRIPT;
					if (name === 'clip') builder.variable('clipboard');
					else if (name === 'tab') builder.key('tab');
					else if (name === 'return') builder.key('enter');
					else {
						if (name === 'M' || name === 'D')
							builder.lookalike(ctx.LOOKALIKE.DATE_TOKEN_APPROXIMATED);
						builder.variable('date', DATES[name], true);
					}
					return true;
				}
			);
		const set = source.name.replace(/\.(txt|csv|tsv)$/i, '');
		for (const file of source.files)
			ctx.readTable(file, collect, {
				positional: ['trigger', 'output'],
				translate,
				category: [set]
			});
	}
});
