// _shared/ui/hotstring_import/core/collector.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Collector
 * DESCRIPTION:
 * What a reader fills: the items, the snippets that are not imported and the
 * lines that could not be read, each with a code of the closed vocabularies.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/**
	 * The collector a reader fills: items, skipped records and warnings.
	 * @param {Object} source - The source being read.
	 * @param {string} formatId - The reader.
	 * @returns {Object} The collector.
	 */
	function collector(source, formatId) {
		const result = { format: formatId, source: source.name, items: [], skipped: [], warnings: [] };
		return {
			result,
			/**
			 * Adds a snippet.
			 * @param {Object} entry - { trigger, builder, skip, flags, category: string[], label, where,
			 *   enabled } where `enabled: false` is a snippet turned off in the source.
			 */
			item(entry) {
				const trigger = typeof entry.trigger === 'string' ? entry.trigger : '';
				if (!trigger.trim())
					return this.skip(parts.SKIP.NO_TRIGGER, entry.label || '', entry.where);
				if (entry.skip) return this.skip(entry.skip.code, trigger, entry.where, entry.skip.detail);
				if (entry.builder.empty) return this.skip(parts.SKIP.EMPTY_OUTPUT, trigger, entry.where);
				const built = entry.builder.build();
				if (built.refusal)
					return this.skip(parts.SKIP.TEMPLATE_REFUSED, trigger, entry.where, built.refusal.reason);
				const flags = Object.assign(
					{ is_word: true, auto_expand: false, is_case_sensitive: false, final_result: false },
					entry.flags || {}
				);
				const item = {
					trigger,
					output: built.output,
					template: built.template,
					flags,
					category: (entry.category || []).filter(Boolean),
					label: entry.label || '',
					where: entry.where || '',
					lookalikes: built.lookalikes
				};
				// Like the personal file, an item says `enabled` only when it is off.
				if (entry.enabled === false) item.enabled = false;
				if (built.alternatives)
					Object.assign(item, { alternatives: built.alternatives, pick: built.pick });
				if (Number.isInteger(entry.priority)) item.priority = entry.priority;
				result.items.push(item);
			},
			/** Records a snippet that is not imported. */
			skip(code, label, where, detail) {
				if (!Object.values(parts.SKIP).includes(code))
					throw new Error(`hotstring import: unknown skip ${code}`);
				result.skipped.push({
					code,
					label: label || '',
					where: where || '',
					detail: detail || null
				});
			},
			/** Records what could not be read. */
			warn(code, where, detail) {
				if (!Object.values(parts.WARN).includes(code))
					throw new Error(`hotstring import: unknown warning ${code}`);
				result.warnings.push({ code, where: where || '', detail: detail || null });
			}
		};
	}

	Object.assign(parts, { collector });
})(HOTSTRING_IMPORT_PARTS);
