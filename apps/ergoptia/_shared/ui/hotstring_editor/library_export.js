// _shared/ui/hotstring_editor/library_export.js

/**
 * ==============================================================================
 * MODULE: Personal Hotstring Editor — Export
 * DESCRIPTION:
 * Writes a section, or the ticked hotstrings, to a file the user names, to share
 * them or bring them to another computer. The page builds the text and the host
 * asks where to save it; the import dialog reads the file back
 * (hotstring_import/adapters/own_export.js).
 *
 * FEATURES & RATIONALE:
 * 1. One readable JSON format on the three systems, with only the options an
 *    entry really has, its other results included.
 * 2. An entry that runs an action is left out and counted: the action belongs to
 *    this computer, and the import refuses it.
 * 3. The answer is said in words; a cancelled dialog says nothing.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var LIBRARY_EXPORT = (function () {
	'use strict';

	const FORMAT = 'personal-hotstrings/1';
	// Several hotstrings have no name of their own.
	const SELECTION_FILE = 'personal-hotstrings';
	const FLAGS = ['is_word', 'auto_expand', 'is_case_sensitive', 'final_result', 'template'];

	// How many entries the file being saved leaves out.
	let leftOut = 0;

	/**
	 * Builds one entry of the file.
	 * @param {Object} entry - A library entry.
	 * @returns {Object} Its trigger, its output and the options it has.
	 */
	function exported(entry) {
		const out = { trigger: entry.trigger, output: entry.output };
		FLAGS.forEach((flag) => {
			if (entry[flag] === true) out[flag] = true;
		});
		if (Array.isArray(entry.alternatives) && entry.alternatives.length) {
			out.alternatives = entry.alternatives.slice();
			if (entry.pick) out.pick = entry.pick;
		}
		if (typeof entry.priority === 'number') out.priority = entry.priority;
		if (entry.enabled === false) out.enabled = false;
		return out;
	}

	/**
	 * Builds the file of some entries.
	 * @param {{section: Object, entries: Object[]}[]} groups - The entries by section.
	 * @returns {{content: string, count: number, leftOut: number}} The text, and
	 *   how many entries it holds and leaves out.
	 */
	function build(groups) {
		let count = 0;
		let actions = 0;
		const sections = groups
			.map(({ section, entries }) => {
				const kept = entries.filter((entry) => !entry.action);
				count += kept.length;
				actions += entries.length - kept.length;
				return {
					name: section.name,
					description: section.description || section.name,
					entries: kept.map(exported)
				};
			})
			.filter((section) => section.entries.length);
		const content = JSON.stringify({ format: FORMAT, sections }, null, '\t') + '\n';
		return { content, count, leftOut: actions };
	}

	/** Says one line under the list, or hides it. */
	function say(text) {
		const note = document.getElementById('export-note');
		note.textContent = text;
		note.hidden = !text;
	}

	/** The line that counts the entries left out, or an empty text. */
	function leftOutText() {
		return leftOut
			? ' ' + _t('editor.hotstrings.export_left_out').replace('{count}', String(leftOut))
			: '';
	}

	/**
	 * Hands a file to the host, which asks where to save it.
	 * @param {string} name - The proposed name, without its extension.
	 * @param {{section: Object, entries: Object[]}[]} groups - What to write.
	 * @returns {boolean} Whether there was something to write.
	 */
	function send(name, groups) {
		const file = build(groups);
		leftOut = file.leftOut;
		if (!file.count) {
			say(_t('editor.hotstrings.export_nothing') + leftOutText());
			return false;
		}
		say('');
		toLua('export_file', { name: name + '.json', content: file.content });
		return true;
	}

	/** Exports one section; its button calls it. */
	function section(si) {
		const source = D.sections[si];
		return send(source.description || source.name, [
			{ section: source, entries: source.entries || [] }
		]);
	}

	/** Exports the ticked entries; the selection bar calls it. */
	function selection() {
		const groups = new Map();
		document.querySelectorAll('.entry-cb:checked').forEach((box) => {
			const source = D.sections[Number(box.dataset.si)];
			if (!groups.has(source)) groups.set(source, { section: source, entries: [] });
			groups.get(source).entries.push(source.entries[Number(box.dataset.ei)]);
		});
		const list = [...groups.values()];
		const only = list.length === 1 && list[0].entries.length === 1 ? list[0].entries[0] : null;
		return send(only ? toShown(only.trigger) : SELECTION_FILE, list);
	}

	/**
	 * Says how the save ended.
	 * @param {{ok: boolean, path: ?string, reason: ?string}} result - The host's answer.
	 */
	function receive(result) {
		if (!result) return;
		if (result.ok === true)
			say(
				_t('editor.hotstrings.export_done').replace('{path}', () => String(result.path)) +
					leftOutText()
			);
		else if (result.reason === 'cancelled') say('');
		else say(_t('editor.hotstrings.export_failed'));
	}

	/** Wires the page once it is ready. */
	function wire() {
		document.getElementById('bulk-export').addEventListener('click', selection);
		window.exportResult = receive;
	}

	return Object.freeze({ wire, build, section, selection, FORMAT });
})();
