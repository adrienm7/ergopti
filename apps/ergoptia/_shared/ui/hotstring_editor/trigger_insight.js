// _shared/ui/hotstring_editor/trigger_insight.js

/**
 * ==============================================================================
 * MODULE: Personal Hotstring Editor — Trigger Insight
 * DESCRIPTION:
 * The editor's view of _shared/ui/hotstring_trigger_conflicts.js: while a trigger is
 * typed it says whether it is free, taken or shadowed (and which entry it would
 * hide), with the other entry's replacement on hover; it proposes short free
 * triggers built from the replacement; it marks the rows that can never fire
 * and offers a « Conflicts » filter only while such rows exist; it says how
 * many rows a filtered list shows out of how many (« 12 of 191 »).
 *
 * FEATURES & RATIONALE:
 * 1. Same rules as the engines (hotstring_trigger_conflicts.js). The end characters are
 *    the defaults generated from Terminators.spec.js: a user who enabled more
 *    end characters may meet a conflict the editor did not predict, never the
 *    reverse for the default set.
 * 2. Only the personal library is compared: the shipped catalogue is not
 *    loaded in this page.
 * 3. Announced politely (role="status") and never blocking: the save keeps
 *    its own confirmation for a taken trigger and asks again for a shadowed one.
 * 4. Reads the page's own state (D, edEntry, TRIGGER_CHAR, STAR) and calls
 *    back into script.js only through render(); loaded before script.js, its
 *    functions are called after the page has initialised.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var TRIGGER_INSIGHT = (function () {
	'use strict';

	// Literal keys, so the translation audit sees every one.
	const SUGGESTION_KEYS = Object.freeze({
		free: 'editor.hotstrings.suggestion_free',
		taken: 'editor.hotstrings.suggestion_taken',
		shadowed: 'editor.hotstrings.suggestion_shadowed'
	});

	let conflictsOnly = false;
	let lost = new Map();

	/** @returns {{terminators: string[], suffix?: string}} The analysis options. */
	function options(suffix) {
		const o = { terminators: Array.from(DEFAULT_TERMINATOR_CHARS) };
		if (suffix) o.suffix = suffix;
		return o;
	}

	/**
	 * Lists every entry of the library with its section, in file order.
	 * @returns {{entry: Object, section: Object}[]} The rows.
	 */
	function rows() {
		const out = [];
		((D && D.sections) || []).forEach((section) => {
			(section.entries || []).forEach((entry) => out.push({ entry, section }));
		});
		return out;
	}

	/**
	 * Finds the section an entry belongs to.
	 * @param {Object} entry - A library entry.
	 * @returns {string} The section's shown name, or an empty string.
	 */
	function sectionOf(entry) {
		const row = rows().find((r) => r.entry === entry);
		return row ? row.section.description || row.section.name : '';
	}

	/**
	 * Fills a message template with the other entry's trigger and section.
	 * @param {string} key - The locale key.
	 * @param {Object} other - The other entry.
	 * @returns {string} The plain text.
	 */
	function say(key, other) {
		return _t(key)
			.replace('{trigger}', toShown(other.trigger))
			.replace('{section}', sectionOf(other));
	}

	// ============================
	// ======= 1/ List ============
	// ============================

	/** @returns {boolean} True unless the user turned the entry off. */
	function active(entry) {
		return entry.enabled !== false;
	}

	/** Recomputes the lost rows; render() calls it before drawing. */
	function refresh() {
		lost = HOTSTRING_TRIGGER_CONFLICTS.losses(
			rows()
				.map((r) => r.entry)
				.filter(active),
			options()
		);
		if (lost.size === 0) conflictsOnly = false;
	}

	/**
	 * Tells render() whether the conflicts filter keeps an entry.
	 * @param {Object} entry - A library entry.
	 * @returns {boolean} True when the entry is shown.
	 */
	function admits(entry) {
		return !conflictsOnly || lost.has(entry);
	}

	/** @returns {boolean} True while the conflicts filter narrows the list. */
	function filtering() {
		return conflictsOnly;
	}

	/**
	 * Returns the row badge of a lost entry, or an empty string.
	 * @param {Object} entry - A library entry.
	 * @returns {string} The `<li>` tag HTML.
	 */
	function badge(entry) {
		const loss = lost.get(entry);
		if (!loss) return '';
		const key =
			loss.kind === HOTSTRING_TRIGGER_CONFLICTS.VERDICT.taken
				? 'editor.hotstrings.conflict_lost_taken'
				: 'editor.hotstrings.conflict_lost_shadowed';
		return (
			'<li class="tag tag-conflict" title="' +
			escapeHtml(say(key, loss.by) + '\n→ ' + toShown(loss.by.output || '')) +
			'">' +
			escapeHtml(_t('editor.hotstrings.tag_conflict')) +
			'</li>'
		);
	}

	/**
	 * Updates the count and the filter button after a render.
	 * @param {number} shown - Rows the list shows.
	 * @param {number} total - Rows of the library.
	 */
	function afterRender(shown, total) {
		const count = document.getElementById('list-count');
		const narrowed = shown !== total;
		count.textContent = narrowed
			? _t('editor.hotstrings.list_count_filtered')
					.replace('{shown}', shown.toLocaleString(document.documentElement.lang))
					.replace('{total}', total.toLocaleString(document.documentElement.lang))
			: _t('editor.hotstrings.list_count').replace(
					'{total}',
					total.toLocaleString(document.documentElement.lang)
				);
		const button = document.getElementById('conflicts-filter');
		button.hidden = lost.size === 0;
		button.textContent = _t('editor.hotstrings.filter_conflicts').replace(
			'{count}',
			String(lost.size)
		);
		button.setAttribute('aria-pressed', String(conflictsOnly));
	}

	/** Turns the conflicts filter on or off. */
	function toggleFilter() {
		conflictsOnly = !conflictsOnly && lost.size > 0;
		render();
	}

	// ============================
	// ======= 2/ Form ============
	// ============================

	/**
	 * Reads the entry being edited from the form.
	 * @returns {Object} The candidate entry.
	 */
	function candidate() {
		return {
			trigger: serializeTrigEditor(document.getElementById('e-trig')),
			is_word: document.getElementById('cb-word').checked,
			auto_expand: document.getElementById('cb-auto').checked,
			is_case_sensitive: document.getElementById('cb-case').checked
		};
	}

	/** @returns {Object[]} Every entry except the one being edited. */
	function others() {
		const editing =
			edEntry && edEntry.ei !== null ? D.sections[edEntry.si].entries[edEntry.ei] : null;
		// A turned-off entry neither takes a trigger nor hides one.
		return rows()
			.map((r) => r.entry)
			.filter((e) => e !== editing && active(e));
	}

	/**
	 * Analyses the form's trigger against the library.
	 * @returns {Object} The hotstring_trigger_conflicts analysis.
	 */
	function current() {
		return HOTSTRING_TRIGGER_CONFLICTS.analyse(candidate(), others(), options());
	}

	/**
	 * Shows the verdict of the trigger, which also describes its field.
	 * @param {boolean} [spoken] - Whether the user just changed what it judges: the
	 *   verdict is then said too. A form that opens says nothing.
	 */
	function showVerdict(spoken = false) {
		drawVerdict();
		sayInForm(spoken ? document.getElementById('trig-verdict').textContent : '');
	}

	/** Draws the verdict and the suggestions. */
	function drawVerdict() {
		const out = document.getElementById('trig-verdict');
		if (!document.getElementById('cb-enabled').checked) {
			out.textContent = _t('editor.hotstrings.verdict_off');
			out.dataset.verdict = 'off';
			out.title = '';
			showSuggestions();
			return;
		}
		const result = current();
		const V = HOTSTRING_TRIGGER_CONFLICTS.VERDICT;
		let text = '';
		let other = null;
		if (result.verdict === V.taken) {
			other = result.taken[0];
			text = say('editor.hotstrings.verdict_taken', other);
		} else if (result.verdict === V.shadowed) {
			other = result.shadowedBy[0];
			text = say('editor.hotstrings.verdict_shadowed', other);
		} else if (result.shadows.length) {
			other = result.shadows[0];
			text = say('editor.hotstrings.verdict_shadows', other);
		} else if (candidate().trigger) {
			text = _t('editor.hotstrings.verdict_free');
		}
		out.textContent = text;
		out.dataset.verdict =
			result.shadows.length && result.verdict === V.free ? 'shadows' : result.verdict;
		// Hover (and the reader's description) shows what the other entry types.
		out.title = other ? toShown(other.output || '') : '';
		showSuggestions();
	}

	/** Proposes free triggers while the trigger field is empty. */
	function showSuggestions() {
		const list = document.getElementById('trig-suggestions');
		const label = document.getElementById('trig-suggestions-label');
		list.innerHTML = '';
		const output = document.getElementById('e-out').textContent;
		const c = candidate();
		const proposals =
			c.trigger || !output.trim()
				? []
				: HOTSTRING_TRIGGER_CONFLICTS.suggest(output, c, others(), options());
		list.hidden = proposals.length === 0;
		label.hidden = list.hidden;
		proposals.forEach((p) => {
			const item = document.createElement('li');
			const button = document.createElement('button');
			button.type = 'button';
			button.className = 'btn btn-sm btn-s trig-suggestion';
			button.dataset.verdict = p.verdict;
			button.textContent = toShown(p.trigger);
			button.title = _t(SUGGESTION_KEYS[p.verdict]);
			button.addEventListener('click', () => {
				const field = document.getElementById('e-trig');
				setTrigContent(field, p.trigger);
				field.focus();
				showVerdict(true);
			});
			item.appendChild(button);
			list.appendChild(item);
		});
	}

	/**
	 * Asks before saving a trigger that would never fire.
	 * @param {Function} save - Saves the entry; takes { off } or { other }.
	 * @returns {boolean} True when the question was asked (the save waits).
	 */
	function confirmShadowed(save) {
		const result = current();
		if (result.verdict !== HOTSTRING_TRIGGER_CONFLICTS.VERDICT.shadowed) return false;
		const other = result.shadowedBy[0];
		showConfirm(escapeHtml(say('editor.hotstrings.confirm_shadowed', other)), () => save(), {
			okLabel: _t('editor.hotstrings.btn_save_anyway'),
			isWarning: true,
			alternatives: [
				{ label: _t('editor.hotstrings.btn_save_off'), run: () => save({ off: true }) },
				{ label: _t('editor.hotstrings.btn_turn_other_off'), run: () => save({ other }) }
			]
		});
		return true;
	}

	/** Wires the form's fields once the page is ready. */
	function wire() {
		['e-trig', 'e-out'].forEach((id) =>
			document.getElementById(id).addEventListener('input', () => showVerdict(true))
		);
		['cb-word', 'cb-auto', 'cb-case', 'cb-enabled'].forEach((id) =>
			document.getElementById(id).addEventListener('change', () => showVerdict(true))
		);
		document.getElementById('conflicts-filter').addEventListener('click', toggleFilter);
	}

	return Object.freeze({
		refresh,
		admits,
		filtering,
		badge,
		afterRender,
		showVerdict,
		confirmShadowed,
		wire
	});
})();
