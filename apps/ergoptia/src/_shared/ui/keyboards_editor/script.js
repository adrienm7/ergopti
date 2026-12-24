// _shared/ui/keyboards_editor/script.js

/**
 * ==============================================================================
 * MODULE: Keyboards Editor Page
 * DESCRIPTION:
 * Edits what the keys of one keyboard do (tap_hold.toml `[keyboards]`): the
 * keyboards that have keys of their own, a drawing whose keys are chosen, and
 * the list of what is set. The host owns the file: the page sends one message
 * per change and draws the state the host answers with
 * (tap_hold/engine/keyboards_editor.lua).
 *
 * FEATURES & RATIONALE:
 * 1. Three ways to a key: the drawing, the list, and pressing it, the only way
 *    to a key no drawing has.
 * 2. The drawing and the list say the same: every key drawn has its whole
 *    meaning in its name.
 * 3. While it listens for a key, Tab still leaves and Escape stops, so the
 *    keyboard is never trapped.
 * 4. A change redraws the page and the focus stays on the control used.
 * ==============================================================================
 */
'use strict';
{
	const Keys = KeyboardsEditorKeys;
	const { hold: holdWord, speaker, t, whole } = KeyboardMapWords;
	const TEXT = 'keyboards_editor.';
	const LISTENING = 'shortcut_sequences.editor.recording';
	// What the host answers to a change, in words.
	const NOTICES = Object.freeze({
		saved: 'keepawake.library.saved',
		write_refused: 'shortcut_sequences.editor.write_refused',
		picker_refused: 'shortcut_sequences.editor.picker_refused'
	});
	const BUILT_IN = 'built_in';
	const NO_HOLD = 'none';
	const HOLD_SEPARATOR = ':';
	const NO_BREAK_SPACE = '\u00A0';
	const REMOVE_SIGN = '\u00D7';
	// The keyboards drawn, the most common first.
	const FORMS = Object.freeze([
		'apple_iso',
		'apple_ansi',
		'iso',
		'ansi',
		'jis',
		'abnt',
		'ortho_4x12'
	]);

	const post = makeHostBridge('keyboards_editor_bridge');
	const $ = (id) => document.getElementById(id);
	let state = null;
	let say = null;
	const chosen = { keyboard: null, name: null, form: null };
	// The key being waited for: null, or the modifier key down alone.
	let listening = null;

	const send = (message) => post({ session: state.session, ...message });
	const announce = (text, shown = true) => {
		$('status').classList.toggle('status-said', !shown);
		$('status').textContent = text;
	};

	/** Asks the host for a change of the key chosen. */
	const change = (action, rest) =>
		send({ action, keyboard: chosen.keyboard, key: chosen.name, ...rest });

	// ======= Words =======

	const modifierWord = (id) => keyNameLabel(Keys.NAMES[state.platform][id], state.platform);

	/** A key's name, or its number when it has none. */
	function keyWords(code) {
		const number = Keys.numberOf(code);
		return number ? t(TEXT + 'numbered', { number }) : say.keyName(code);
	}

	/** « Ctrl + A », as the keyboard's own layout names the key. */
	function nameWords(name) {
		const { code, held } = Keys.parse(name);
		return [...held.map(modifierWord), keyWords(code)].join(' + ');
	}

	function keyboardWords(keyboard) {
		const name = keyboard.id === BUILT_IN ? t(TEXT + 'built_in') : keyboard.name || keyboard.id;
		return keyboard.connected === false ? t(TEXT + 'disconnected', { name }) : name;
	}

	const holdOf = (hold) =>
		state.holds.find((option) => option.kind === hold.kind && option.id === hold.id);

	/** What a setting does when the key is pressed. */
	const tapWords = (setting) =>
		!setting.native && setting.tap ? setting.label : t(TEXT + 'plain');

	/** What a setting does while the key is held, empty for nothing. */
	function heldWords({ hold }) {
		const held = hold && holdOf(hold);
		return hold ? (held ? held.label : hold.id) : '';
	}

	/** The two in one line. */
	function settingWords(setting) {
		if (!setting) return t(TEXT + 'general');
		if (!setting.hold) return tapWords(setting);
		const holds = t('common.label_value', { 1: whole(holdWord()), 2: heldWords(setting) });
		return `${tapWords(setting)}, ${holds}`;
	}

	// ======= Drawing =======

	const option = (value, text) => {
		const node = document.createElement('option');
		node.value = value;
		node.textContent = text;
		return node;
	};

	/** Fills a list and keeps what was chosen in it. */
	function fill(select, options, value) {
		select.replaceChildren(...options.map(([id, text]) => option(id, text)));
		if (options.some(([id]) => id === value)) select.value = value;
	}

	const current = () => state.keyboards.find((keyboard) => keyboard.id === chosen.keyboard) || null;

	function drawKeyboards() {
		const listed = state.keyboards;
		if (!current()) chosen.keyboard = listed.length > 0 ? listed[0].id : null;
		$('keyboards-empty').hidden = listed.length > 0;
		$('current').hidden = listed.length === 0;
		$('name-field').hidden = chosen.keyboard === BUILT_IN;
		fill(
			$('keyboard'),
			listed.map((keyboard) => [keyboard.id, keyboardWords(keyboard)]),
			chosen.keyboard
		);
		$('name').value = current() ? current().name : '';
		$('adding').hidden = state.connected.length === 0;
		// With no keyboard yet, adding one is the only thing to do.
		$('add').classList.toggle('primary', listed.length === 0);
		$('none-connected').hidden = state.connected.length > 0;
		fill(
			$('connected'),
			state.connected.map((keyboard) => [keyboard.id, keyboardWords(keyboard)]),
			$('connected').value
		);
	}

	const heldNow = () =>
		Keys.MODIFIERS.map(({ id }) => id).filter((id) => $(`modifier-${id}`).checked);

	/** The four modifiers a shortcut may hold. */
	function drawModifiers() {
		const held = chosen.name ? Keys.parse(chosen.name).held : heldNow();
		for (const { id } of Keys.MODIFIERS) {
			$(`modifier-${id}`).checked = held.includes(id);
			$(`modifier-${id}`).labels[0].textContent = modifierWord(id);
		}
	}

	/** What a keycap prints: bare, never absent, where the driver could not read the layout. */
	function capOf(code) {
		const text = say.shortName(code);
		return text === code && Keys.typesCharacter(code) ? NO_BREAK_SPACE : text;
	}

	/** One key as keyviz draws it: what it does with the modifiers held, or its name. */
	function drawnKey(keyboard, code, held) {
		const setting = Keys.settingOf(keyboard, Keys.nameOf(code, Keys.isModifier(code) ? [] : held));
		const picked = chosen.name && Keys.parse(chosen.name).code === code;
		const short = capOf(code);
		const words = setting && (setting.native ? short : setting.label || short);
		const option = setting && setting.hold && holdOf(setting.hold);
		return {
			classes: [setting ? 'ke-set' : 'ke-quiet', ...(picked ? ['ke-chosen'] : [])],
			name: `${say.keyName(code)}, ${settingWords(setting)}`,
			tooltip: setting ? settingWords(setting) : say.keyName(code),
			...(setting
				? {
						action: {
							words,
							name: settingWords(setting),
							...(option ? { held: option.label } : {})
						}
					}
				: { caption: short, captionSize: 'word' })
		};
	}

	function drawBoard(keyboard) {
		const geometry = LAYOUT_KEYVIZ.shippedGeometry(chosen.form, { functionRow: true });
		const codes = geometry.keys.filter((key) => key.code).map((key) => key.id);
		const held = heldNow();
		const code = chosen.name ? Keys.parse(chosen.name).code : null;
		LAYOUT_KEYVIZ.draw($('board'), {
			model: LAYOUT_KEYVIZ.cellsModel(state.layout, {}, {}),
			geometry,
			layerKeys: false,
			focusKey: codes.includes(code) ? code : codes[0],
			onKey: ({ key }) => codes.includes(key.id) && choose(key.id, heldNow()),
			options: {
				name: keyboardWords(keyboard),
				single: 'base',
				keys: Object.fromEntries(codes.map((each) => [each, drawnKey(keyboard, each, held)]))
			}
		});
	}

	/** The key chosen: what it does and what can be done with it. */
	function drawChosen(keyboard) {
		$('chosen').hidden = !chosen.name;
		if (!chosen.name) return;
		const setting = Keys.settingOf(keyboard, chosen.name);
		const { held } = Keys.parse(chosen.name);
		const hold = setting && setting.hold;
		$('chosen-title').textContent = nameWords(chosen.name);
		$('chosen-tap').textContent = settingWords(setting);
		$('modifier-note').hidden = held.length > 0;
		$('hold-field').hidden = held.length > 0;
		$('plain').hidden = held.length > 0 || Boolean(setting && setting.native);
		$('clear').hidden = !setting;
		fill(
			$('hold'),
			[
				[NO_HOLD, t('common.none')],
				...state.holds.map(({ kind, id, label }) => [kind + HOLD_SEPARATOR + id, label])
			],
			hold ? hold.kind + HOLD_SEPARATOR + hold.id : NO_HOLD
		);
	}

	/** What a line shows beside its key; the key's button already says it. */
	function shownWords(kind, words) {
		const node = document.createElement('span');
		node.className = kind;
		node.setAttribute('aria-hidden', 'true');
		node.textContent = words;
		return node;
	}

	/** One button of a setting's line. */
	function lineButton(id, shown, spoken) {
		const button = document.createElement('button');
		button.type = 'button';
		button.id = id;
		button.textContent = shown;
		button.setAttribute('aria-label', spoken);
		return button;
	}

	/** A setting's line: its key, what it does, and the button that takes it away. */
	function settingLine(setting) {
		const name = nameWords(setting.name);
		const pick = lineButton(
			`set-${setting.name}`,
			name,
			t('common.label_value', { 1: name, 2: settingWords(setting) })
		);
		pick.setAttribute('aria-pressed', String(setting.name === chosen.name));
		const general = t(TEXT + 'clear');
		const remove = lineButton(
			`remove-${setting.name}`,
			REMOVE_SIGN,
			t('common.label_value', { 1: general, 2: name })
		);
		remove.className = 'remove';
		remove.title = general;
		remove.addEventListener('click', (event) => {
			event.stopPropagation();
			send({ action: 'clear', keyboard: chosen.keyboard, key: setting.name });
		});
		const held = shownWords('held', heldWords(setting));
		held.dataset.label = t('common.label_value', { 1: whole(holdWord()), 2: '' });
		const line = document.createElement('li');
		line.className = 'line';
		line.classList.toggle('picked', setting.name === chosen.name);
		line.append(pick, shownWords('tap', tapWords(setting)), held, remove);
		// The whole line is the target of the pointer; the keyboard has the key's button.
		line.addEventListener('click', () => {
			const { code, held: modifiers } = Keys.parse(setting.name);
			choose(code, modifiers);
		});
		return line;
	}

	/** What is set on the keyboard, a line each. */
	function drawList(keyboard) {
		const settings = Keys.settings(keyboard);
		$('list-empty').hidden = settings.length > 0;
		$('columns').hidden = settings.length === 0;
		$('list').replaceChildren(...settings.map(settingLine));
	}

	/** Draws the whole state, the focus kept on the control in use. */
	function draw() {
		const focused = document.activeElement && document.activeElement.id;
		drawKeyboards();
		const keyboard = current();
		$('keys-section').hidden = !keyboard;
		if (keyboard) {
			drawModifiers();
			drawBoard(keyboard);
			drawChosen(keyboard);
			drawList(keyboard);
		}
		const target = focused && $(focused);
		if (target && !target.hidden && target !== document.activeElement) target.focus();
		// The line just taken away held the focus: it goes to the list's next stop.
		else if (focused && !target && keyboard)
			(document.querySelector('#list button') || $('press')).focus();
	}

	// ======= Choosing a key =======

	/** Chooses a key with the modifiers held; a modifier key is always alone. */
	function choose(code, held) {
		chosen.name = Keys.nameOf(code, Keys.isModifier(code) ? [] : held);
		draw();
		announce(
			`${nameWords(chosen.name)}, ${settingWords(Keys.settingOf(current(), chosen.name))}`,
			false
		);
	}

	/** Chooses the key heard, by its name in the file. */
	function pick(name) {
		listen(false);
		const { code, held } = Keys.parse(name);
		choose(code, held);
	}

	function listen(on) {
		listening = on ? { lone: null } : null;
		$('press').setAttribute('aria-pressed', String(on));
		$('press').textContent = t(on ? LISTENING : TEXT + 'press');
		// The host hears the keys that reach no window.
		send({ action: 'listen', on });
	}

	/** Reads a key while the page listens for one. */
	function hear(event) {
		if (!listening || event.key === 'Tab') return;
		event.preventDefault();
		event.stopPropagation();
		if (event.key === 'Escape') return listen(false);
		const heard = Keys.read(event, listening.lone);
		listening.lone = heard.lone;
		if (!heard.name) return;
		pick(heard.name);
	}

	// ======= The page =======

	/** The host's state, after « ready » and after each change. */
	window.receiveKeyboards = function (next) {
		if (state && next.session !== state.session) return;
		const before = state;
		state = next;
		say = speaker({ os: next.platform, levels: next.levels, layers: {} }, () => []);
		if (chosen.form === null) {
			chosen.form = KEYVIZ.platformGeometry(next.platform);
			fill(
				$('form'),
				FORMS.map((form) => [form, KEYVIZ.getGeometry(form).name]),
				chosen.form
			);
		}
		// A keyboard just added is the one to set.
		const added =
			before && next.keyboards.find(({ id }) => !before.keyboards.some((one) => one.id === id));
		if (added) Object.assign(chosen, { keyboard: added.id, name: null });
		draw();
		if (next.notice) announce(t(NOTICES[next.notice]));
		if (next.heard && listening) pick(next.heard);
	};

	/** The four boxes, made once so that the focus stays on the one ticked. */
	for (const { id } of Keys.MODIFIERS) {
		const box = document.createElement('input');
		box.type = 'checkbox';
		box.id = `modifier-${id}`;
		box.addEventListener('change', () => {
			if (chosen.name) choose(Keys.parse(chosen.name).code, heldNow());
			else draw();
		});
		const label = document.createElement('label');
		label.htmlFor = box.id;
		const line = document.createElement('span');
		line.className = 'check';
		line.append(box, label);
		$('modifiers').append(line);
	}

	$('keyboard').addEventListener('change', () => {
		Object.assign(chosen, { keyboard: $('keyboard').value, name: null });
		draw();
	});
	$('form').addEventListener('change', () => {
		chosen.form = $('form').value;
		draw();
	});
	$('name').addEventListener('change', () => {
		const name = $('name').value.trim();
		if (name) send({ action: 'rename', keyboard: chosen.keyboard, name });
		else draw();
	});
	$('add').addEventListener('click', () => send({ action: 'add', keyboard: $('connected').value }));
	$('forget').addEventListener('click', () =>
		send({ action: 'remove', keyboard: chosen.keyboard })
	);
	$('hold').addEventListener('change', () => {
		const [kind, ...id] = $('hold').value.split(HOLD_SEPARATOR);
		change('hold', { kind, id: id.join(HOLD_SEPARATOR) });
	});
	/** Chooses the key whose number is written, or says that no key has it. */
	function takeNumber() {
		const name = Keys.fromNumber($('number').value);
		$('number').setAttribute('aria-invalid', String(name === null));
		$('number-refused').hidden = name !== null;
		if (name) choose(name, heldNow());
	}
	$('take-number').addEventListener('click', takeNumber);
	$('number').addEventListener('keydown', (event) => {
		if (event.key === 'Enter') takeNumber();
	});
	$('choose').addEventListener('click', () => change('assign'));
	$('plain').addEventListener('click', () => change('native'));
	$('clear').addEventListener('click', () => change('clear'));
	$('press').addEventListener('click', () => state && listen(!listening));
	$('press').addEventListener('keydown', hear);
	$('press').addEventListener('keyup', hear);
	$('press').addEventListener('blur', () => listening && listen(false));

	const close = () => post({ action: 'cancel', session: state ? state.session : '' });
	$('close').addEventListener('click', close);
	document.addEventListener('keydown', (event) => {
		if (event.key === 'Escape' && !listening && !event.defaultPrevented) close();
	});
	document.addEventListener('i18n:applied', () => state && draw());
	post('ready');
}
