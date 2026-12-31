// common/ui/hotstring_import/adapters/parts/textexpander_macros.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — TextExpander Macro Syntax
 * DESCRIPTION:
 * The % macros TextExpander introduced and aText and Breevy read too:
 * %clipboard, %| (the cursor), %key:enter%, the strftime date and time
 * macros (%d/%m/%Y), their %@+1D adjustment, %% for a percent sign; the
 * fill-ins (%filltext:…%, %fillpopup:…%…) and %snippet:…% are skipped and
 * listed by the reader that uses this syntax.
 *
 * FEATURES & RATIONALE:
 * 1. A run of date macros with their separators (« %A %e %B %Y ») becomes one
 *    in-app date, so the separators stay where they were.
 * 2. A % that starts no macro stays a literal percent sign (« 100% sure »).
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
HOTSTRING_IMPORT.registerSyntax('textexpander', (body, ctx) => {
	const DATE = '%[YymdeHIMSAaBbhp]';
	const ADJUST_UNITS = { Y: 'y', M: 'm', D: 'd', h: 'h', m: 'min', s: 's' };
	// Looked up by what the file says: no name an object inherits may answer.
	const KEYS = {
		__proto__: null,
		enter: 'enter',
		return: 'enter',
		tab: 'tab',
		esc: 'escape',
		escape: 'escape',
		left: 'left',
		right: 'right',
		up: 'up',
		down: 'down',
		home: 'home',
		end: 'end',
		delete: 'delete',
		backspace: 'backspace',
		space: 'space'
	};
	const pattern = new RegExp(
		[
			'%clipboard',
			'%\\|',
			'%key:(\\w+)%',
			'%(fill\\w*):[^%]*%',
			'%snippet:[^%]*%',
			`((?:%@[+-]\\d+[YMDhms])*)((?:${DATE}(?:[^%\\n]{0,3}?(?=${DATE}))?)+)`,
			'%%'
		].join('|'),
		'g'
	);
	return ctx.translate(body, pattern, (found, builder) => {
		const [whole, key, fill, adjustments, dates] = found;
		if (whole === '%clipboard') builder.variable('clipboard');
		else if (whole === '%|') builder.cursor();
		else if (whole === '%%') builder.text('%');
		else if (key !== undefined) {
			if (!KEYS[key.toLowerCase()]) return ctx.SKIP.UNSUPPORTED_VARIABLE;
			builder.key(KEYS[key.toLowerCase()]);
		} else if (fill !== undefined) return ctx.SKIP.FORM;
		else if (whole.startsWith('%snippet:')) return ctx.SKIP.NESTED_SNIPPET;
		else {
			// Only a run of date codes is left, with the offsets before it.
			const translated = ctx.translateDate(dates, 'strftime');
			translated.lookalikes.forEach((code) => builder.lookalike(code));
			const offset = [...(adjustments || '').matchAll(/%@([+-]\d+)([YMDhms])/g)]
				.map((adjust) => adjust[1] + ADJUST_UNITS[adjust[2]])
				.join('');
			const format = translated.format.replace(/[\\{}|,=~]/g, (character) => '\\' + character);
			builder.variable('datetime', offset ? `${offset},${format}` : format, true);
		}
		return true;
	});
});
