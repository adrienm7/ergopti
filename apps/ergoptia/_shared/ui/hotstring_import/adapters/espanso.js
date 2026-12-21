// _shared/ui/hotstring_import/adapters/espanso.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Espanso
 * DESCRIPTION:
 * Reads Espanso match files (match/*.yml, packages included): `matches` with
 * `trigger` or `triggers`, `replace`, `word`, `propagate_case`, the global
 * and local `vars`, `$|$` for the cursor, `html` and `markdown` bodies.
 *
 * FEATURES & RATIONALE:
 * 1. Timing: Espanso expands as soon as the trigger is typed, inside a word
 *    too; `word: true` waits for a word boundary on both sides, which is
 *    Ergoptia's word trigger with a terminator.
 * 2. Variables: date (strftime, with an offset in seconds), clipboard, echo
 *    and random map to Ergoptia; a form, a choice, a shell or script
 *    variable, a nested match and a regex trigger are skipped and listed.
 * 3. Category: the file's folder and name (base.yml stays uncategorized).
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
HOTSTRING_IMPORT.registerFormat({
	id: 'espanso',

	detect(source) {
		const yaml = source.files.filter((file) => ['yml', 'yaml'].includes(file.extension));
		if (!yaml.length) return 0;
		return yaml.some((file) => /^\s*matches\s*:/m.test(file.text)) ? 0.95 : 0;
	},

	parse(source, ctx, collect) {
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

		/** Appends one variable to the builder, or returns why it cannot be. */
		const appendVariable = (variable, field, builder) => {
			const params = variable.params || {};
			switch (variable.type) {
				case 'date': {
					const translated = ctx.translateDate(String(params.format || '%c'), 'strftime');
					translated.lookalikes.forEach((code) => builder.lookalike(code));
					const offset = Number(params.offset) ? offsetOf(Number(params.offset)) + ',' : '';
					const format = translated.format.replace(/[\\{}|,=~]/g, (character) => '\\' + character);
					builder.variable('date', offset + format, true);
					return true;
				}
				case 'clipboard':
					builder.variable('clipboard');
					return true;
				case 'echo':
					builder.text(String(params.echo || ''));
					return true;
				case 'random': {
					const choices = (params.choices || []).map(String);
					if (!choices.length) return ctx.SKIP.UNSUPPORTED_VARIABLE;
					builder.variable('choose', choices.map(ctx.escapeArgument).join('|'), true);
					return true;
				}
				case 'form':
				case 'choice':
					return ctx.SKIP.FORM;
				case 'shell':
				case 'script':
					return ctx.SKIP.SCRIPT;
				case 'match':
					return ctx.SKIP.NESTED_SNIPPET;
				default:
					return field ? ctx.SKIP.FORM : ctx.SKIP.UNSUPPORTED_VARIABLE;
			}
		};

		const globals = new Map();
		const documents = [];
		for (const file of source.files) {
			if (!['yml', 'yaml'].includes(file.extension)) continue;
			let document;
			try {
				document = ctx.yaml().load(file.text) || {};
			} catch (error) {
				const line = error && error.mark ? error.mark.line + 1 : '';
				collect.warn(ctx.WARN.UNREADABLE_ENTRY, `${file.path}${line ? ':' + line : ''}`);
				continue;
			}
			for (const variable of document.global_vars || [])
				if (variable && variable.name) globals.set(variable.name, variable);
			documents.push({ file, document });
		}

		for (const { file, document } of documents) {
			const stem = file.path.replace(/\.(ya?ml)$/i, '');
			const category = stem
				.split('/')
				.filter((segment) => !['match', 'packages', 'base', 'package'].includes(segment));
			(document.matches || []).forEach((match, index) => {
				const where = `${file.path}#${index + 1}`;
				if (!match || typeof match !== 'object') {
					collect.warn(ctx.WARN.UNREADABLE_ENTRY, where);
					return;
				}
				const triggers = match.triggers || (match.trigger !== undefined ? [match.trigger] : []);
				const label = match.label || '';
				if (match.regex) return collect.skip(ctx.SKIP.REGEX, label, where);
				if (match.form) return collect.skip(ctx.SKIP.FORM, String(triggers[0] || label), where);
				if (match.image_path)
					return collect.skip(ctx.SKIP.IMAGE, String(triggers[0] || label), where);
				let body = match.replace;
				if (body === undefined && match.html !== undefined) {
					body = ctx.htmlToText(String(match.html));
					collect.warn(ctx.WARN.RICH_TEXT_FLATTENED, where);
				}
				if (body === undefined && match.markdown !== undefined) {
					body = String(match.markdown);
					collect.warn(ctx.WARN.RICH_TEXT_FLATTENED, where);
				}
				const locals = new Map(
					(match.vars || []).filter((v) => v && v.name).map((v) => [v.name, v])
				);
				const translated = ctx.translate(
					String(body === undefined ? '' : body),
					/\{\{\s*([\w-]+)(?:\.(\w+))?\s*\}\}|\$\|\$/g,
					(found, builder) => {
						if (found[0] === '$|$') {
							builder.cursor();
							return true;
						}
						const variable = locals.get(found[1]) || globals.get(found[1]);
						if (!variable) return ctx.SKIP.UNSUPPORTED_VARIABLE;
						return appendVariable(variable, found[2], builder);
					}
				);
				if (match.propagate_case || match.uppercase_style)
					translated.builder.lookalike(ctx.LOOKALIKE.CASE_PROPAGATION);
				if (match.filter_class || match.filter_title || match.filter_exec || match.filter_os)
					translated.builder.lookalike(ctx.LOOKALIKE.OPTION_IGNORED);
				const word = match.word === true || match.left_word === true || match.right_word === true;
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
			});
		}
	}
});
