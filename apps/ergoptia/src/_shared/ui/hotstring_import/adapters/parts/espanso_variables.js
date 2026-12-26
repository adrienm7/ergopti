// _shared/ui/hotstring_import/adapters/parts/espanso_variables.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Espanso Variables
 * DESCRIPTION:
 * The {{variables}} of an Espanso match: the date, clipboard, echo and random
 * extensions translate; forms, scripts and nested matches are skipped and
 * listed.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
HOTSTRING_IMPORT.registerSyntax('espanso', ({ text, variableOf }, ctx) => {
	const SECONDS = [
		[86400 * 365, 'y'],
		[86400 * 7, 'w'],
		[86400, 'd'],
		[3600, 'h'],
		[60, 'min'],
		[1, 's']
	];
	const offsetOf = (seconds) => {
		const sign = seconds < 0 ? '-' : '+';
		const absolute = Math.abs(seconds);
		const unit = SECONDS.find(([size]) => absolute % size === 0);
		return `${sign}${absolute / unit[0]}${unit[1]}`;
	};

	const HANDLERS = {
		date(params, builder) {
			const seconds = Number(params.offset) || 0;
			// A part of a second has no unit here: list the match, keep the rest.
			if (!Number.isInteger(seconds)) return ctx.SKIP.UNSUPPORTED_VARIABLE;
			const format = String(params.format || '%c');
			return Boolean(builder.date('date', format, 'strftime', seconds ? offsetOf(seconds) : ''));
		},
		clipboard: (params, builder) => Boolean(builder.variable('clipboard')),
		echo: (params, builder) => Boolean(builder.text(String(params.echo || ''))),
		random(params, builder) {
			const choices = (params.choices || []).map(String);
			if (!choices.length) return ctx.SKIP.UNSUPPORTED_VARIABLE;
			return Boolean(builder.variable('choose', choices.map(ctx.escapeArgument).join('|'), true));
		},
		form: () => ctx.SKIP.FORM,
		choice: () => ctx.SKIP.FORM,
		shell: () => ctx.SKIP.SCRIPT,
		script: () => ctx.SKIP.SCRIPT,
		match: () => ctx.SKIP.NESTED_SNIPPET
	};

	/** Appends one variable to the builder, or returns why it cannot be. */
	const appendVariable = (variable, field, builder) => {
		if (Object.prototype.hasOwnProperty.call(HANDLERS, variable.type))
			return HANDLERS[variable.type](variable.params || {}, builder);
		return field ? ctx.SKIP.FORM : ctx.SKIP.UNSUPPORTED_VARIABLE;
	};

	return ctx.translate(text, /\{\{\s*([\w-]+)(?:\.(\w+))?\s*\}\}|\$\|\$/g, (found, builder) => {
		if (found[0] === '$|$') return Boolean(builder.cursor());
		const variable = variableOf(found[1]);
		return variable ? appendVariable(variable, found[2], builder) : ctx.SKIP.UNSUPPORTED_VARIABLE;
	});
});
