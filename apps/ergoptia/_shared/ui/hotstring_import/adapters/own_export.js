// _shared/ui/hotstring_import/adapters/own_export.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — The Editor's Own Export
 * DESCRIPTION:
 * Reads what the personal hotstrings editor exports (its « Export… » buttons,
 * _shared/ui/hotstring_editor/library_export.js): the sections of a library
 * with their hotstrings, to share them with someone or bring them to another
 * computer.
 *
 * FEATURES & RATIONALE:
 * 1. The outputs are already in the application's spelling: they are taken as written,
 *    and a template is compiled again before it is offered, since the file may
 *    come from anyone.
 * 2. Every option travels, the priority and the off state included.
 * 3. A hotstring that runs an action is listed, never imported: the preview
 *    shows a text, and a file must not bring an action nobody saw.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
HOTSTRING_IMPORT.registerFormat({
	id: 'own_export',

	detect(source) {
		return source.files.some((file) => /"format"\s*:\s*"personal-hotstrings\//.test(file.text))
			? 1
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
			for (const section of Array.isArray(document.sections) ? document.sections : []) {
				const name = String((section && (section.description || section.name)) || '');
				const entries = section && Array.isArray(section.entries) ? section.entries : [];
				entries.forEach((entry, index) => {
					const where = `${file.path}#${name}:${index + 1}`;
					if (!entry || typeof entry.trigger !== 'string' || typeof entry.output !== 'string')
						return collect.warn(ctx.WARN.UNREADABLE_ENTRY, where);
					collect.item({
						trigger: entry.trigger,
						builder: ctx.written(entry.output, entry.template === true),
						skip: entry.action ? { code: ctx.SKIP.ACTION, detail: String(entry.action) } : null,
						flags: {
							is_word: entry.is_word === true,
							auto_expand: entry.auto_expand === true,
							is_case_sensitive: entry.is_case_sensitive === true,
							final_result: entry.final_result === true
						},
						priority: entry.priority,
						category: [name],
						where,
						enabled: entry.enabled !== false
					});
				});
			}
		}
	}
});
