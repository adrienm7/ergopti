// _shared/ui/hotstring_import/adapters/circut.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Circut
 * DESCRIPTION:
 * Reads a Circut profile (macOS, the .circutprofile JSON file Circut keeps in
 * the folder the user chose): its circuts, each with trigger, keywords,
 * expandedText, autoExpand, isEnabled and isDraft.
 *
 * FEATURES & RATIONALE:
 * 1. Variables: {cursor}, {clipboard} and its case filters, {date} and {time}
 *    with a style, a Unicode pattern and an offset ({date+3d:d MMMM}),
 *    {random:MIN-MAX}, {uuid}; {password:N} and the other filters have no
 *    in-app twin and the circut is skipped and listed. {{ and }} are braces.
 * 2. A circut expanded from the palette only is imported for a terminator; a
 *    disabled circut or a draft with a trigger arrives turned off.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
HOTSTRING_IMPORT.registerSyntax('circut', (body, ctx) => {
	// Looked up by what the file says: no name an object inherits may answer.
	const FILTERS = {
		__proto__: null,
		upper: 'upper',
		lower: 'lower',
		capitalize: 'capitalize',
		trim: 'trim',
		slug: 'slug'
	};
	const STYLES = new Set(['short', 'medium', 'long', 'full']);
	const pattern =
		/\{\{|\}\}|\{(clipboard|cursor|date|time|random|uuid|password)([+-]\d+(?:d|w|m|y|min|h))?(?::([^{}]*))?\}/g;

	/** {date}, {time}: their style, or their format, shifted. */
	const date = (name, offset, argument, builder) => {
		if (argument === undefined || STYLES.has(argument)) {
			if (argument !== undefined) builder.lookalike(ctx.LOOKALIKE.DATE_TOKEN_APPROXIMATED);
			builder.variable(name, offset, true);
		} else builder.date(name, argument, 'icu', offset);
		return true;
	};
	const HANDLERS = {
		cursor: (argument, builder) => Boolean(builder.cursor()),
		uuid: (argument, builder) => Boolean(builder.variable('uuid')),
		password: () => ctx.SKIP.UNSUPPORTED_VARIABLE,
		random: (argument, builder) =>
			/^\d+-\d+$/.test(argument || '')
				? Boolean(builder.variable('random', argument, true))
				: ctx.SKIP.UNSUPPORTED_VARIABLE,
		clipboard(argument, builder) {
			if (argument === undefined) builder.variable('clipboard');
			else if (FILTERS[argument]) builder.variable(`clipboard|${FILTERS[argument]}`);
			else return ctx.SKIP.UNSUPPORTED_VARIABLE;
			return true;
		}
	};

	return ctx.translate(body, pattern, (found, builder) => {
		const [whole, name, offset, argument] = found;
		if (name === undefined) return Boolean(builder.text(whole[0]));
		return HANDLERS[name]
			? HANDLERS[name](argument, builder)
			: date(name, offset, argument, builder);
	});
});

(function () {
	'use strict';

	/** The trigger and the keywords of a circut, each once. */
	function triggersOf(circut) {
		const keywords = Array.isArray(circut.keywords) ? circut.keywords : [];
		return [circut.trigger, ...keywords].filter(
			(value, position, list) =>
				typeof value === 'string' && value && list.indexOf(value) === position
		);
	}

	/** Hands one circut to the collector. */
	function readCircut(circut, where, ctx, collect) {
		if (!circut || typeof circut !== 'object')
			return collect.warn(ctx.WARN.UNREADABLE_ENTRY, where);
		const triggers = triggersOf(circut);
		if (!triggers.length) return collect.skip(ctx.SKIP.NO_TRIGGER, '', where);
		const translated = ctx.syntax('circut', String(circut.expandedText || ''));
		const palette = circut.autoExpand === false;
		for (const trigger of triggers)
			collect.item({
				trigger,
				builder: translated.builder,
				skip: translated.skip,
				flags: { is_word: palette, auto_expand: !palette },
				category: [],
				where,
				enabled: circut.isEnabled !== false && circut.isDraft !== true
			});
	}

	HOTSTRING_IMPORT.registerFormat({
		id: 'circut',

		detect(source) {
			return source.files.some(
				(file) => /"circuts"\s*:/.test(file.text) && /"expandedText"\s*:/.test(file.text)
			)
				? 0.99
				: 0;
		},

		parse(source, ctx, collect) {
			for (const file of source.files) {
				let document;
				try {
					document = JSON.parse(file.text);
				} catch (_) {
					collect.warn(ctx.WARN.UNREADABLE_ENTRY, file.path);
					continue;
				}
				(document.circuts || []).forEach((circut, index) =>
					readCircut(circut, `${file.path}#${index + 1}`, ctx, collect)
				);
			}
		}
	});
})();
