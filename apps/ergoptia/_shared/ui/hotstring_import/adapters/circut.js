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
 *    Ergoptia twin and the circut is skipped and listed. {{ and }} are braces.
 * 2. A circut expanded from the palette only is imported for a terminator; a
 *    disabled circut or a draft is listed, not imported.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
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
		const FILTERS = {
			upper: 'upper',
			lower: 'lower',
			capitalize: 'capitalize',
			trim: 'trim',
			slug: 'slug'
		};
		const STYLES = new Set(['short', 'medium', 'long', 'full']);
		const translate = (body) =>
			ctx.translate(
				body,
				/\{\{|\}\}|\{(clipboard|cursor|date|time|random|uuid|password)([+-]\d+(?:d|w|m|y|min|h))?(?::([^{}]*))?\}/g,
				(found, builder) => {
					const [whole, name, offset, argument] = found;
					if (whole === '{{' || whole === '}}') {
						builder.text(whole[0]);
						return true;
					}
					if (name === 'cursor') builder.cursor();
					else if (name === 'uuid') builder.variable('uuid');
					else if (name === 'password') return ctx.SKIP.UNSUPPORTED_VARIABLE;
					else if (name === 'random') {
						if (!/^\d+-\d+$/.test(argument || '')) return ctx.SKIP.UNSUPPORTED_VARIABLE;
						builder.variable('random', argument, true);
					} else if (name === 'clipboard') {
						if (argument === undefined) builder.variable('clipboard');
						else if (FILTERS[argument]) builder.variable(`clipboard|${FILTERS[argument]}`);
						else return ctx.SKIP.UNSUPPORTED_VARIABLE;
					} else if (argument === undefined || STYLES.has(argument)) {
						if (argument !== undefined) builder.lookalike(ctx.LOOKALIKE.DATE_TOKEN_APPROXIMATED);
						if (offset) builder.variable(name, offset, true);
						else builder.variable(name);
					} else {
						const translated = ctx.translateDate(argument, 'icu');
						translated.lookalikes.forEach((code) => builder.lookalike(code));
						const format = translated.format.replace(
							/[\\{}|,=~]/g,
							(character) => '\\' + character
						);
						builder.variable(name, offset ? `${offset},${format}` : format, true);
					}
					return true;
				}
			);
		for (const file of source.files) {
			let document;
			try {
				document = JSON.parse(file.text);
			} catch (_) {
				collect.warn(ctx.WARN.UNREADABLE_ENTRY, file.path);
				continue;
			}
			(document.circuts || []).forEach((circut, index) => {
				const where = `${file.path}#${index + 1}`;
				if (!circut || typeof circut !== 'object')
					return collect.warn(ctx.WARN.UNREADABLE_ENTRY, where);
				const triggers = [
					circut.trigger,
					...(Array.isArray(circut.keywords) ? circut.keywords : [])
				].filter(
					(value, position, list) =>
						typeof value === 'string' && value && list.indexOf(value) === position
				);
				if (circut.isEnabled === false || circut.isDraft === true)
					return collect.skip(ctx.SKIP.DISABLED, triggers[0] || '', where);
				if (!triggers.length) return collect.skip(ctx.SKIP.NO_TRIGGER, '', where);
				const translated = translate(String(circut.expandedText || ''));
				const palette = circut.autoExpand === false;
				for (const trigger of triggers)
					collect.item({
						trigger,
						builder: translated.builder,
						skip: translated.skip,
						flags: { is_word: palette, auto_expand: !palette },
						category: [],
						where
					});
			});
		}
	}
});
