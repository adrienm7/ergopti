// _shared/ui/hotstring_import/adapters/parts/espanso_match.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — One Espanso Match
 * DESCRIPTION:
 * Reads one entry of a `matches:` list: its triggers, its body whatever its
 * form (replace, html, markdown), and the options the app cannot reproduce.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/** Why a whole match is not imported, or null. */
	function refusal(match, first, ctx) {
		if (match.regex) return [ctx.SKIP.REGEX, match.label || ''];
		if (match.form) return [ctx.SKIP.FORM, first];
		return match.image_path ? [ctx.SKIP.IMAGE, first] : null;
	}

	/** The text of a match and whether its formatting was dropped. */
	function bodyOf(match, ctx) {
		if (match.replace !== undefined) return { text: String(match.replace), rich: false };
		if (match.html !== undefined) return { text: ctx.htmlToText(String(match.html)), rich: true };
		if (match.markdown !== undefined) return { text: String(match.markdown), rich: true };
		return { text: '', rich: false };
	}

	/** Flags the options a translation leaves out. */
	function flagOptions(match, builder, ctx) {
		if (match.propagate_case || match.uppercase_style)
			builder.lookalike(ctx.LOOKALIKE.CASE_PROPAGATION);
		if (match.filter_class || match.filter_title || match.filter_exec || match.filter_os)
			builder.lookalike(ctx.LOOKALIKE.OPTION_IGNORED);
	}

	/**
	 * Hands one match to the collector.
	 * @param {Object} read - { match, globals, category, where }.
	 * @param {Object} ctx - The readers' context.
	 * @param {Object} collect - The collector.
	 */
	function espansoMatch({ match, globals, category, where }, ctx, collect) {
		const triggers = match.triggers || (match.trigger !== undefined ? [match.trigger] : []);
		const label = match.label || '';
		const refused = refusal(match, String(triggers[0] || label), ctx);
		if (refused) return collect.skip(refused[0], refused[1], where);
		const body = bodyOf(match, ctx);
		if (body.rich) collect.warn(ctx.WARN.RICH_TEXT_FLATTENED, where);
		const locals = new Map((match.vars || []).filter((v) => v && v.name).map((v) => [v.name, v]));
		const translated = ctx.syntax('espanso', {
			text: body.text,
			// {{clipboard}} without its declaration still means the clipboard.
			variableOf: (name) =>
				locals.get(name) ||
				globals.get(name) ||
				(name === 'clipboard' ? { type: 'clipboard' } : undefined)
		});
		flagOptions(match, translated.builder, ctx);
		const word = [match.word, match.left_word, match.right_word].includes(true);
		for (const trigger of triggers)
			collect.item({
				trigger: String(trigger),
				builder: translated.builder,
				skip: translated.skip,
				flags: { is_word: word, auto_expand: !word },
				label,
				category,
				where
			});
		if (!triggers.length) collect.skip(ctx.SKIP.NO_TRIGGER, label, where);
	}

	Object.assign(parts, { espansoMatch });
})(HOTSTRING_IMPORT_PARTS);
