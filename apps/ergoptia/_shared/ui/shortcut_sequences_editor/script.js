// _shared/ui/shortcut_sequences_editor/script.js

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Editor Page
 * DESCRIPTION:
 * Edits the double taps and sequences of config.toml [shortcuts.sequences]
 * (ADR 013) on the three hosts: the bound shortcuts and their options, a new
 * one pressed or composed from lists, the settings and the group names. The
 * host owns the file: the page sends one message per change and draws the
 * state the host answers with.
 *
 * FEATURES & RATIONALE:
 * 1. Two ways in. The recorder reads the keys as the user will press them; the
 *    lists reach every trigger without pressing it, for a reader whose screen
 *    reader or switch keeps the keys.
 * 2. While it records, the host lets every key through: a bound double Shift
 *    must not open its action in the middle of its own recording. Tab always
 *    leaves the recording, so the focus is never trapped.
 * 3. A trigger is judged by the page twin of the driver's own check, with the
 *    same words for a new shortcut and for one already in the file. A key whose
 *    taps belong to a tap-hold is named with what its tap runs.
 * 4. A change redraws the page and puts the focus back on the control used.
 * ==============================================================================
 */
(function () {
	'use strict';
	const Core = window.ShortcutSequences;
	const { Recorder } = window.ShortcutSequenceRecorder;
	const post = makeHostBridge('shortcut_sequences_bridge');
	const TEXT = 'shortcut_sequences.editor.';
	const NONE = 'none';
	const SEQUENCE = 'sequence';
	const TIMINGS = ['double_tap_window_ms', 'next_key_timeout_ms', 'hint_delay_ms'];
	// The keys that read as a sign rather than a name (display.lua SIGNS).
	const SIGNS = { period: '.', comma: ',', quote: "'", sc029: '²' };
	// What an application is called on each host, shown as an example.
	const APP_EXAMPLE = {
		windows: 'code.exe, winword.exe',
		macos: 'com.apple.Safari, com.apple.mail',
		linux: 'firefox, code'
	};
	let state = null;
	let recording = null;
	let draft = null;
	const el = (id) => document.getElementById(id);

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
		keyNameLabel(Core.DATA.role_keys[state.platform][role], state.platform);

	/** The visible name of a step's key. */
	function keyLabel(key) {
		if (SIGNS[key]) return SIGNS[key];
		return key.length === 1 ? key.toUpperCase() : keyNameLabel(key, state.platform);
	}

	/** Names one step: « Ctrl + K », « Shift », the leader's own keys. */
	function stepLabel(step) {
		if (step === Core.DATA.leader_token)
			return state.settings.leader
				? stepLabel(state.settings.leader)
				: t('shortcut_sequences.leader_unset');
		const part = Core.parseStep(step);
		if (part.refusal) return step;
		return [...(part.roles || []).map(roleLabel), ...(part.key ? [keyLabel(part.key)] : [])].join(
			' + '
		);
	}

	const stepsLabel = (steps) => steps.map(stepLabel).join(', ');

	/** Names a trigger, or shows a malformed one as it is written. */
	function triggerLabel(trigger) {
		const parsed = Core.parse(trigger);
		if (parsed.refusal) return trigger;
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
			return t(TEXT + (kind === 'duplicate' ? 'problem.duplicate' : 'problem.overlap'), {
				other: triggerLabel(other)
			});
		return t(TEXT + 'problem.' + kind);
	}

	/** What the tap-holds take from a trigger that starts with a lone modifier. */
	function claimTexts(trigger) {
		const parsed = Core.parse(trigger);
		if (parsed.refusal) return [];
		const first =
			parsed.steps[0] === Core.DATA.leader_token ? state.settings.leader : parsed.steps[0];
		const claims = state.claimed.filter((claim) => claim.role === first);
		const texts = claims.map((claim) =>
			t(TEXT + 'claimed', {
				key: keyNameLabel(claim.key, state.platform),
				action: claim.label || t(TEXT + 'claimed_dance')
			})
		);
		if (claims.length && !state.free_roles.includes(first)) texts.push(t(TEXT + 'claimed_all'));
		return texts;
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
			leader: state.settings.leader,
			slots: state.slots,
			driver: state.platform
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

	/** Replaces the children of a node. */
	function fill(node, children) {
		node.textContent = '';
		for (const child of children) node.appendChild(child);
	}

	/** A button that posts one message about a trigger, described by its name. */
	function actionButton(id, text, describedBy, onClick) {
		const button = make('button', { type: 'button', id, textContent: text });
		button.setAttribute('aria-describedby', describedBy);
		button.addEventListener('click', onClick);
		return button;
	}

	const send = (message) => post({ session: state.session, ...message });

	/** The options of one binding: its first presses and where it works. */
	function optionsForm(binding, id) {
		const parsed = Core.parse(binding.trigger);
		const field = (name) => `${id}-${name}`;
		const children = [make('summary', { textContent: t(TEXT + 'options'), id: field('options') })];
		const swallow = make('input', {
			type: 'checkbox',
			id: field('swallow'),
			checked: binding.swallow === true
		});
		if (parsed.kind === 'taps')
			children.push(
				make('p', { className: 'check' }, [
					swallow,
					make('label', { for: swallow.id, textContent: t(TEXT + 'swallow') })
				])
			);
		const scope = make(
			'select',
			{ id: field('scope') },
			Core.DATA.scope_modes.map((mode) =>
				option(mode, t(TEXT + 'scope.' + mode), mode === binding.scope)
			)
		);
		const apps = make('input', {
			type: 'text',
			id: field('apps'),
			value: binding.apps.join(', '),
			autocomplete: 'off',
			spellcheck: false
		});
		const example = make('span', {
			className: 'note',
			id: field('example'),
			textContent: APP_EXAMPLE[state.platform]
		});
		apps.setAttribute('aria-describedby', example.id);
		const appsField = make('p', { className: 'field', hidden: binding.scope === 'all' }, [
			make('label', { for: apps.id, textContent: t(TEXT + 'apps') }),
			apps,
			example
		]);
		scope.addEventListener('change', () => {
			appsField.hidden = scope.value === 'all';
		});
		children.push(
			make('p', { className: 'field' }, [
				make('label', { for: scope.id, textContent: t(TEXT + 'scope') }),
				scope
			]),
			appsField,
			actionButton(field('save'), t('button.save'), field('keys'), () => {
				const names = apps.value
					.split(',')
					.map((name) => name.trim())
					.filter((name) => name !== '');
				if (scope.value !== 'all' && names.length === 0) {
					announce(t(TEXT + 'problem.invalid_scope'));
					apps.focus();
					return;
				}
				send({
					action: 'options',
					trigger: binding.trigger,
					swallow: swallow.checked,
					scope: scope.value,
					apps: scope.value === 'all' ? [] : names
				});
			})
		);
		return make('details', { className: 'options', id: field('details') }, children);
	}

	/** One bound shortcut: its keys, its action, what is wrong with it, its buttons. */
	function bindingRow(binding, index, problems) {
		const id = 'binding-' + index;
		const off = binding.action === NONE;
		const keys = make('p', {
			className: 'keys',
			id: id + '-keys',
			textContent: triggerLabel(binding.trigger)
		});
		const texts = off
			? []
			: [
					...problems.filter((one) => one.trigger === binding.trigger).map(problemText),
					...claimTexts(binding.trigger)
				];
		const buttons = [];
		if (!Core.parse(binding.trigger).refusal)
			buttons.push(
				actionButton(id + '-change', t(TEXT + 'choose'), keys.id, () =>
					send({ action: 'assign', trigger: binding.trigger })
				)
			);
		if (binding.shipped && off)
			buttons.push(
				actionButton(id + '-toggle', t(TEXT + 'switch_on'), keys.id, () =>
					send({ action: 'restore', trigger: binding.trigger })
				)
			);
		else
			buttons.push(
				actionButton(
					id + '-toggle',
					t(binding.shipped ? TEXT + 'switch_off' : 'button.remove'),
					keys.id,
					() => send({ action: 'remove', trigger: binding.trigger })
				)
			);
		const row = make('li', {}, [
			keys,
			make('p', { className: 'action', textContent: off ? t('menu.agent.off') : binding.label }),
			make(
				'ul',
				{ className: 'problems' },
				texts.map((text) => make('li', { textContent: text }))
			),
			make('p', { className: 'actions' }, buttons)
		]);
		if (!off && !Core.parse(binding.trigger).refusal) row.appendChild(optionsForm(binding, id));
		return row;
	}

	/** The options of a timing: its presets, and the stored value when it is another. */
	function timingOptions(name) {
		const value = state.settings[name];
		return [...new Set([...state.presets[name], value])]
			.sort((a, b) => a - b)
			.map((ms) => option(ms, t('ui_apps.value_ms', { n: ms }), ms === value));
	}

	// ======= Composing from lists =======

	/**
	 * The controls of one step: its modifiers and its key.
	 * @param {HTMLElement} box The fieldset to fill.
	 * @param {string} id
	 * @param {string} legend
	 * @param {string} emptyKey The text of « no key ».
	 * @param {string|null} step The step shown.
	 * @param {function()} onChange
	 */
	function drawStep(box, id, legend, emptyKey, step, onChange) {
		const part = step ? Core.parseStep(step) : {};
		const roles = Object.keys(Core.DATA.role_keys[state.platform]);
		const key = make('select', { id: id + '-key' }, [
			option('', emptyKey, !part.key),
			...Core.DATA.keys.map((name) => option(name, keyLabel(name), name === part.key))
		]);
		key.addEventListener('change', onChange);
		fill(box, [
			make('legend', { textContent: legend }),
			make(
				'p',
				{ className: 'row' },
				roles.map((role) => {
					const box = make('input', {
						type: 'checkbox',
						id: `${id}-${role}`,
						checked: (part.roles || []).includes(role)
					});
					box.addEventListener('change', onChange);
					return make('span', { className: 'check' }, [
						box,
						make('label', { for: box.id, textContent: roleLabel(role) })
					]);
				})
			),
			make('p', { className: 'field' }, [
				make('label', { for: key.id, textContent: t('keyviz.key') }),
				key
			])
		]);
	}

	/** The step a set of controls composes, '' for none. */
	function readStep(id) {
		const roles = Object.keys(Core.DATA.role_keys[state.platform]).filter(
			(role) => el(`${id}-${role}`).checked
		);
		return [...roles, el(id + '-key').value].filter((token) => token !== '').join('_');
	}

	/** Draws the composer for the kind chosen: one step for taps, all for a sequence. */
	function drawComposer() {
		const count = el('kind').value === SEQUENCE ? Core.DATA.max_steps : 1;
		fill(
			el('steps'),
			Array.from({ length: count }, (_, index) => {
				const box = make('fieldset', { className: 'step' });
				drawStep(
					box,
					'step-' + index,
					t(TEXT + 'step', { n: index + 1 }),
					t(index === 0 ? TEXT + 'modifier_alone' : 'common.none'),
					null,
					compose
				);
				return make('li', {}, [box]);
			})
		);
	}

	/** Draws the kinds of trigger, then the controls of the one chosen. */
	function drawKinds() {
		const chosen = el('kind').value;
		fill(el('kind'), [
			...Core.DATA.tap_kinds.map((_, index) =>
				option(index + 2, t(TEXT + 'kind.taps', { n: index + 2 }))
			),
			option(SEQUENCE, t(TEXT + 'kind.sequence'))
		]);
		if (chosen) el('kind').value = chosen;
		drawComposer();
	}

	/** Reads the composer into the draft. */
	function compose() {
		const kind = el('kind').value;
		const steps = [];
		for (let index = 0; el(`step-${index}-key`); index++) {
			const step = readStep('step-' + index);
			if (step !== '') steps.push(step);
		}
		if (steps.length === 0) return setDraft(null);
		const trigger =
			kind === SEQUENCE ? Core.id('sequence', steps) : Core.id('taps', steps, Number(kind));
		if (trigger) return setDraft({ trigger });
		return setDraft({ refusal: kind === SEQUENCE && steps.length < 2 ? 'one_step' : 'invalid' });
	}

	// ======= The draft =======

	/** Shows the trigger recorded or composed, and what is wrong with it. */
	function setDraft(next) {
		draft = next;
		const trigger = next && next.trigger;
		el('draft').textContent = trigger ? triggerLabel(trigger) : '';
		let texts = [];
		let refused = !trigger;
		if (trigger) {
			// As the driver reads them: the user's own, this one, then the shipped
			// triggers, which a conflict refuses in its place.
			const own = state.bindings.filter((binding) => !isDefault(binding));
			const shipped = state.bindings.filter(
				(binding) => !own.includes(binding) && binding.trigger !== trigger
			);
			const candidate = { trigger, action: 'candidate', scope: 'all', apps: [] };
			const before = problemsOf(own).length;
			const problems = problemsOf([
				...own.filter((binding) => !(binding.trigger === trigger && binding.action === NONE)),
				candidate,
				...shipped
			]).slice(before);
			const mine = problems.filter((one) => one.trigger === trigger);
			refused = mine.some(refuses);
			const displaced = problems.filter((one) => one.trigger !== trigger && refuses(one));
			texts = [
				...mine.map(problemText),
				...(refused
					? []
					: displaced.map((one) =>
							t(TEXT + 'problem.displaces', { other: triggerLabel(one.trigger) })
						)),
				...claimTexts(trigger)
			];
		} else if (next && next.refusal && next.refusal !== 'cancelled' && next.refusal !== 'empty')
			texts = [t(TEXT + 'problem.' + next.refusal)];
		fill(
			el('draft-problems'),
			texts.map((text) => make('li', { textContent: text }))
		);
		el('choose').disabled = refused;
	}

	// ======= Recording =======

	/** Starts reading the keys pressed; the host lets them all through. */
	function startRecording() {
		recording = {
			recorder: new Recorder({
				platform: state.platform,
				doubleWindowMs: state.settings.double_tap_window_ms,
				leader: state.settings.leader || null
			}),
			timer: null
		};
		setDraft(null);
		el('record').setAttribute('aria-pressed', 'true');
		el('record').textContent = t(TEXT + 'recording');
		send({ action: 'recording', on: true });
	}

	/** Ends the recording and shows what it read. */
	function stopRecording() {
		if (!recording) return;
		clearTimeout(recording.timer);
		const result = recording.recorder.result();
		recording = null;
		el('record').setAttribute('aria-pressed', 'false');
		el('record').textContent = t(TEXT + 'record');
		send({ action: 'recording', on: false });
		setDraft(result);
	}

	/** Hands one key event to the recorder. */
	function recordKey(event) {
		// Tab leaves the button, and with it the recording: no keyboard trap.
		if (!recording || event.key === 'Tab') return;
		event.preventDefault();
		event.stopPropagation();
		const outcome = recording.recorder[event.type === 'keydown' ? 'keyDown' : 'keyUp'](
			event,
			event.timeStamp
		);
		if (outcome.cancelled) return stopRecording();
		if (outcome.step === undefined) return;
		el('draft').textContent = stepsLabel(recording.recorder.steps);
		clearTimeout(recording.timer);
		recording.timer = setTimeout(stopRecording, state.settings.next_key_timeout_ms);
	}

	// ======= The page =======

	/** Says something once, in the live status line. */
	function announce(text) {
		el('status').textContent = text;
	}

	/** The group prefixes the bound sequences pass through, each once. */
	function groupPrefixes() {
		const prefixes = new Set(Object.keys(state.groups));
		for (const { trigger, action } of state.bindings) {
			const parsed = Core.parse(trigger);
			if (action === NONE || parsed.kind !== 'sequence') continue;
			for (let last = 2; last < parsed.steps.length; last++)
				prefixes.add(
					[Core.DATA.sequence_kind, ...parsed.steps.slice(0, last)].join(Core.DATA.separator)
				);
		}
		return [...prefixes].sort();
	}

	/** Draws the group names. */
	function drawGroups() {
		const prefixes = groupPrefixes();
		el('groups-section').hidden = prefixes.length === 0;
		fill(
			el('groups'),
			prefixes.map((prefix, index) => {
				const parsed = Core.parse(prefix);
				const input = make('input', {
					type: 'text',
					id: 'group-' + index,
					value: state.groups[prefix] || '',
					autocomplete: 'off'
				});
				input.addEventListener('change', () =>
					send({ action: 'group', prefix, label: input.value.trim() })
				);
				return make('li', { className: 'field' }, [
					make('label', {
						for: input.id,
						textContent: parsed.refusal ? prefix : stepsLabel(parsed.steps)
					}),
					input
				]);
			})
		);
	}

	/** Draws the settings. */
	function drawSettings() {
		for (const name of TIMINGS) fill(el(name), timingOptions(name));
		fill(
			el('unknown_continuation'),
			Core.DATA.unknown_continuation.map((value) =>
				option(
					value,
					t(TEXT + 'continuation.' + value),
					value === state.settings.unknown_continuation
				)
			)
		);
		el('show_hints').checked = state.settings.show_hints;
		drawStep(
			el('leader'),
			'leader-step',
			t('menu.shortcuts.sequences.leader'),
			t(state.settings.leader ? TEXT + 'modifier_alone' : 'common.none'),
			state.settings.leader || null,
			() => {
				const leader = readStep('leader-step');
				if (Core.leader(leader).refusal) return announce(t(TEXT + 'problem.invalid'));
				return send({ action: 'setting', key: 'leader', value: leader });
			}
		);
	}

	/** Draws the whole state, the focus kept on the control in use. */
	function draw() {
		const focused = document.activeElement && document.activeElement.id;
		const open = state.bindings
			.map((binding, index) => [binding.trigger, el(`binding-${index}-details`)])
			.filter(([, details]) => details && details.open)
			.map(([trigger]) => trigger);
		const problems = problemsOf(state.bindings);
		fill(
			el('bindings'),
			state.bindings.map((binding, index) => bindingRow(binding, index, problems))
		);
		state.bindings.forEach((binding, index) => {
			const details = el(`binding-${index}-details`);
			if (details && open.includes(binding.trigger)) details.open = true;
		});
		el('list-empty').hidden = state.bindings.length > 0;
		drawSettings();
		drawGroups();
		if (!el('kind').firstChild) drawKinds();
		setDraft(draft);
		// A removed row takes its button away: the list's heading names where one is.
		const target = focused && (el(focused) || (/^binding-/.test(focused) ? el('record') : null));
		if (target && target !== document.activeElement) target.focus();
	}

	/** The host's state, after « ready » and after each change. */
	window.receiveShortcutSequences = function (next) {
		if (state && next.session !== state.session) return;
		state = next;
		if (next.notice === 'saved') draft = null;
		draw();
		if (next.notice === 'saved') announce(t('keepawake.library.saved'));
		else if (next.notice) announce(t(TEXT + next.notice));
	};

	/** Posts a setting as its control changes. */
	function bindSetting(name, read) {
		el(name).addEventListener('change', () =>
			send({ action: 'setting', key: name, value: read(el(name)) })
		);
	}

	for (const name of TIMINGS) bindSetting(name, (node) => Number(node.value));
	bindSetting('unknown_continuation', (node) => node.value);
	bindSetting('show_hints', (node) => node.checked);
	el('kind').addEventListener('change', () => {
		drawComposer();
		compose();
	});
	el('record').addEventListener('click', () => {
		if (!state) return;
		if (recording) stopRecording();
		else startRecording();
	});
	el('record').addEventListener('keydown', recordKey);
	el('record').addEventListener('keyup', recordKey);
	el('record').addEventListener('blur', stopRecording);
	el('choose').addEventListener('click', () => {
		if (draft && draft.trigger) send({ action: 'assign', trigger: draft.trigger });
	});
	el('close').addEventListener('click', () =>
		post({ action: 'cancel', session: state ? state.session : '' })
	);
	document.addEventListener('keydown', (event) => {
		if (event.key !== 'Escape' || recording) return;
		post({ action: 'cancel', session: state ? state.session : '' });
	});
	document.addEventListener('i18n:applied', () => {
		if (!state) return;
		drawKinds();
		draw();
	});
	post('ready');
})();
