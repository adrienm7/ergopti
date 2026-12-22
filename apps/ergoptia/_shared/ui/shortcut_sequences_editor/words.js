// _shared/ui/shortcut_sequences_editor/words.js

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Editor Words
 * DESCRIPTION:
 * What the shortcut sequence editor says and how it builds its elements: the
 * names of keys, steps and triggers in the active language, the words of every
 * problem the shared check or a tap-hold raises, and the element helpers the
 * page draws with.
 *
 * FEATURES & RATIONALE:
 * 1. One state: `page.state` is the host's last answer; every text is read from
 *    it when it is drawn, so a language or a setting that changes is shown.
 * ==============================================================================
 */

'use strict';
{
	const Core = window.ShortcutSequences;
	const TEXT = 'shortcut_sequences.editor.';
	const NONE = 'none';
	const RELEASE = 'release';
	// The keys that read as a sign rather than a name (display.lua SIGNS).
	const SIGNS = { period: '.', comma: ',', quote: "'", sc029: '²' };
	// The host's last answer, null until the first one.
	const page = { state: null };

	// ======= Text =======

	/** The active locale's text of a key, its {name} placeholders filled. */
	function t(key, values = {}) {
		const text = (window._i18n_strings || {})[key];
		if (typeof text !== 'string') return key;
		return text.replace(/\{(\w+)\}/g, (whole, name) =>
			name in values ? String(values[name]) : whole
		);
	}

	const roleLabel = (role) =>
		keyNameLabel(Core.DATA.role_keys[page.state.platform][role], page.state.platform);

	/** The visible name of a step's key. */
	function keyLabel(key) {
		if (SIGNS[key]) return SIGNS[key];
		return key.length === 1 ? key.toUpperCase() : keyNameLabel(key, page.state.platform);
	}

	/** Names one step: « Ctrl + K », « Shift », the leader's own keys. */
	function stepLabel(step) {
		if (step === Core.DATA.leader_token)
			return page.state.settings.leader
				? stepLabel(page.state.settings.leader)
				: t('shortcut_sequences.leader_unset');
		const part = Core.parseStep(step);
		if (part.refusal) return step;
		return [...(part.roles || []).map(roleLabel), ...(part.key ? [keyLabel(part.key)] : [])].join(
			' + '
		);
	}

	/** The visible name of a physical key (« Left Ctrl »). */
	const physicalLabel = (key) => keyNameLabel(key, page.state.platform);

	const stepsLabel = (steps) => steps.map(stepLabel).join(', ');

	/** Names a trigger, or shows a malformed one as it is written. */
	function triggerLabel(trigger) {
		const parsed = Core.parse(trigger);
		if (parsed.refusal) return trigger;
		if (parsed.kind === RELEASE)
			return t(TEXT + 'released', { keys: parsed.steps.map(physicalLabel).join(' + ') });
		const keys = stepsLabel(parsed.steps);
		return parsed.kind === 'taps' ? t(TEXT + 'times', { keys, n: parsed.count }) : keys;
	}

	// ======= Problems =======

	/** The words of one problem of the shared check. */
	function problemText({ kind, other }) {
		if (kind === 'too_many_taps') return t(TEXT + 'problem.too_many_taps', { n: other });
		if (kind === 'slot_taken' || kind === 'os_reserved')
			return t(TEXT + 'problem.' + kind, { other: stepLabel(other) });
		if (other !== undefined)
			return t(TEXT + 'problem.' + (kind === 'duplicate' ? kind : 'overlap'), {
				other: triggerLabel(other)
			});
		return t(TEXT + 'problem.' + kind);
	}

	/** What the tap-holds take from a trigger that starts with a lone modifier. */
	function claimTexts(trigger) {
		const parsed = Core.parse(trigger);
		if (parsed.refusal) return [];
		const first =
			parsed.steps[0] === Core.DATA.leader_token ? page.state.settings.leader : parsed.steps[0];
		const claims = page.state.claimed.filter((claim) => claim.role === first);
		const texts = claims.map((claim) =>
			t(TEXT + 'claimed', {
				key: keyNameLabel(claim.key, page.state.platform),
				action: claim.label || t(TEXT + 'claimed_dance')
			})
		);
		if (claims.length && !page.state.free_roles.includes(first))
			texts.push(t(TEXT + 'claimed_all'));
		return texts;
	}

	/** What the system does with the two keys of a release: switch the layout. */
	function layoutSwitchTexts(trigger) {
		const parsed = Core.parse(trigger);
		const { pairs, stopped } = page.state.layout_switch;
		if (parsed.kind !== RELEASE || !pairs.some((pair) => pair.join() === parsed.steps.join()))
			return [];
		return [t(stopped ? TEXT + 'layout_switch.stopped' : TEXT + 'layout_switch.both')];
	}

	/** Every problem of the bindings plus one candidate, by trigger. */
	function problemsOf(bindings) {
		const live = bindings
			.filter((binding) => binding.action !== NONE)
			.map(({ trigger, action, scope, apps }) => ({
				trigger,
				action,
				scope: scope === 'all' ? undefined : { mode: scope, apps }
			}));
		return Core.check(live, {
			leader: page.state.settings.leader,
			slots: page.state.slots,
			driver: page.state.platform
		}).problems;
	}

	/** Whether a binding is a shipped trigger the user has not touched. */
	const isDefault = (binding) => binding.shipped === true && binding.changed !== true;

	/** Whether a problem refuses the binding: a chord the system keeps only warns. */
	const refuses = (problem) => problem.kind !== 'os_reserved';

	// ======= Drawing =======

	/** Creates an element with its properties, attributes and children. */
	function make(tag, properties = {}, children = []) {
		const node = document.createElement(tag);
		for (const [name, value] of Object.entries(properties)) {
			if (name.includes('-') || name === 'for' || name === 'role') node.setAttribute(name, value);
			else node[name] = value;
		}
		for (const child of children) node.appendChild(child);
		return node;
	}

	const option = (value, text, selected) =>
		make('option', { value: String(value), textContent: text, selected: selected === true });

	/** The options of a timing: its presets, and the stored value when it is another. */
	function timingOptions(name) {
		const value = page.state.settings[name];
		return [...new Set([...page.state.presets[name], value])]
			.sort((a, b) => a - b)
			.map((ms) => option(ms, t('ui_apps.value_ms', { n: ms }), ms === value));
	}

	/** Replaces the children of a node. */
	function fill(node, children) {
		node.textContent = '';
		for (const child of children) node.appendChild(child);
	}

	window.ShortcutSequenceWords = {
		TEXT,
		NONE,
		RELEASE,
		page,
		t,
		roleLabel,
		keyLabel,
		physicalLabel,
		stepsLabel,
		triggerLabel,
		problemText,
		claimTexts,
		layoutSwitchTexts,
		problemsOf,
		isDefault,
		refuses,
		make,
		option,
		timingOptions,
		fill
	};
}
