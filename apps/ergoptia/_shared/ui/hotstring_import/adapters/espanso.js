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

/* global HOTSTRING_IMPORT, HOTSTRING_IMPORT_PARTS */
(function () {
	'use strict';

	const isYaml = (file) => ['yml', 'yaml'].includes(file.extension);
	// Folder and file names every Espanso configuration has: no category.
	const COMMON_NAMES = ['match', 'packages', 'base', 'package'];

	/** The YAML documents of a source and their global variables. */
	function readDocuments(source, ctx, collect) {
		const globals = new Map();
		const documents = [];
		for (const file of source.files.filter(isYaml)) {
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
		return { globals, documents };
	}

	HOTSTRING_IMPORT.registerFormat({
		id: 'espanso',

		detect(source) {
			const yaml = source.files.filter((file) => ['yml', 'yaml'].includes(file.extension));
			if (!yaml.length) return 0;
			return yaml.some((file) => /^\s*matches\s*:/m.test(file.text)) ? 0.95 : 0;
		},

		parse(source, ctx, collect) {
			const { globals, documents } = readDocuments(source, ctx, collect);
			for (const { file, document } of documents) {
				const category = file.path
					.replace(/\.(ya?ml)$/i, '')
					.split('/')
					.filter((segment) => !COMMON_NAMES.includes(segment));
				(document.matches || []).forEach((match, index) => {
					const where = `${file.path}#${index + 1}`;
					if (!match || typeof match !== 'object') collect.warn(ctx.WARN.UNREADABLE_ENTRY, where);
					else
						HOTSTRING_IMPORT_PARTS.espansoMatch({ match, globals, category, where }, ctx, collect);
				});
			}
		}
	});
})();
