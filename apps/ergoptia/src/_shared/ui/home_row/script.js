// _shared/ui/home_row/script.js

/**
 * ==============================================================================
 * MODULE: Home Row Window
 * DESCRIPTION:
 * Sets the home row modifiers (tap_hold.toml `[home_row]`): a drawing whose two
 * hands are told apart and whose home row says what each key holds, the times in
 * plain words, the one-shots on a layer, and a field to try it that says how each
 * letter was understood. The host owns the file: the page sends one message per
 * change and draws the state the host answers with
 * (tap_hold/engine/home_row_editor.lua).
 *
 * FEATURES & RATIONALE:
 * 1. The hands are told apart by a colour and by an edge, and every key's name says
 *    its hand, so the drawing is read without colour and without sight.
 * 2. Any key can be chosen: one of the home row for its modifier, another for the
 *    hand that types it.
 * 3. The field shows the driver's own decisions. Where the driver cannot tell them,
 *    the page sends its keys and the same machine answers.
 * ==============================================================================
 */
'use strict';
{
	const { speaker, t } = KeyboardMapWords;
	const Keys = KeyboardsEditorKeys;
	const TEXT = 'home_row.';
	const HELD = 'keyboards_editor.hold';
	const NOTICES = Object.freeze({
		saved: 'keepawake.library.saved',
		write_refused: 'shortcut_sequences.editor.write_refused'
	});
	const HAND_WORDS = Object.freeze({
		left: 'layout_analysis.details.hand_left',
		right: 'layout_analysis.details.hand_right',
		both: TEXT + 'both_hands'
	});
	const TIMES = Object.freeze(['hold_ms', 'prior_idle_ms', 'quick_tap_ms']);
	const TIME_STEP_MS = 10;
	const OWN_ORDER = 'own';
	const NOTHING = '';
	const HEARD_MAX = 6;
	// They are under no hand and hold nothing, and a Mac draws them too small to choose.
	const ARROW = /^Arrow/;
	const DOWN = 1;
	const UP = 0;

	const post = makeHostBridge('home_row_bridge');
	const $ = (id) => document.getElementById(id);
	let state = null;
	let say = null;
	let chosen = null;
	let timer = null;

	const send = (message) => post({ session: state.session, ...message });
	const announce = (text) => {
		$('status').textContent = text;
	};

	/** Asks the host to keep the settings on screen with these changes. */
	function change(values) {
		const settings = { ...state.settings, ...values };
		send({
			action: 'set',
			home_row: HomeRowModel.stored(settings, state.board, state.platform)
		});
	}

	// ======= Words =======

	const modifierWord = (id) => keyNameLabel(Keys.NAMES[state.platform][id], state.platform);
	const labelled = (label, value) => t('common.label_value', { 1: label, 2: value });
	const isHomeRow = (code) =>
		[...state.board.fingers.left, ...state.board.fingers.right].includes(code);
	const handWord = (code) => t(HAND_WORDS[state.settings.hands[code] || 'both']);

	/** « Super, Alt, Ctrl, Shift », from the little finger to the index. */
	const orderWords = (order) =>
		state.board.presets[order].map(modifierWord).join(', ') +
		(order === state.board.default_preset[state.platform] ? ` (${t(TEXT + 'recommended')})` : '');

	/** A key's whole meaning, which its drawing shows in color and in short. */
	function keyWords(code) {
		const modifier = state.settings.keys[code];
		const holds = modifier ? `, ${labelled(t(HELD), modifierWord(modifier))}` : '';
		return `${say.keyName(code)}, ${handWord(code)}${holds}`;
	}

	// ======= Drawing =======

	function fill(select, options, value) {
		select.replaceChildren(
			...options.map(([id, text]) => {
				const node = document.createElement('option');
				node.value = id;
				node.textContent = text;
				return node;
			})
		);
		select.value = value;
	}

	function drawnKey(code) {
		if (ARROW.test(code)) return { hidden: true };
		const { hands, keys } = state.settings;
		const modifier = keys[code];
		const picked = code === chosen ? ['hr-chosen'] : [];
		const words = keyWords(code);
		const short = Keys.capOf(code, say.shortName(code));
		const drawn = {
			classes: [`hr-${hands[code] || 'both'}`, ...picked],
			name: words,
			tooltip: words,
			// In place of the shipped fingering's, whose hand may not be the one set here.
			description: handWord(code)
		};
		if (!isHomeRow(code)) return { ...drawn, caption: short, captionSize: 'word' };
		return {
			...drawn,
			action: {
				words: short,
				name: words,
				...(modifier ? { held: modifierWord(modifier) } : {})
			}
		};
	}

	function drawBoard() {
		const geometry = LAYOUT_KEYVIZ.shippedGeometry(KEYVIZ.platformGeometry(state.platform), {});
		const codes = geometry.keys.filter((key) => key.code).map((key) => key.id);
		const choosable = (code) => Boolean(HomeRowModel.boardHands(state.board)[code]);
		LAYOUT_KEYVIZ.draw($('board'), {
			model: LAYOUT_KEYVIZ.cellsModel(state.layout, {}, {}),
			geometry,
			layerKeys: false,
			focusKey: codes.includes(chosen) ? chosen : state.board.fingers.left[0],
			onKey: ({ key }) => choosable(key.id) && choose(key.id),
			options: {
				name: t(TEXT + 'title'),
				single: 'base',
				keys: Object.fromEntries(codes.map((code) => [code, drawnKey(code)]))
			}
		});
	}

	/** The key chosen: a modifier for the home row, a hand for the others. */
	function drawChosen() {
		$('chosen-field').hidden = chosen === null;
		if (chosen === null) return;
		const name = say.keyName(chosen);
		const home = isHomeRow(chosen);
		$('chosen-label').textContent = labelled(name, t(home ? HELD : 'ui_typing.sfb_table_hand'));
		if (home)
			fill(
				$('chosen'),
				[
					[NOTHING, t('common.none')],
					...state.board.modifiers.order.map((id) => [id, modifierWord(id)])
				],
				state.settings.keys[chosen] || NOTHING
			);
		else
			fill(
				$('chosen'),
				['left', 'right'].map((hand) => [hand, t(HAND_WORDS[hand])]),
				state.settings.hands[chosen]
			);
	}

	function drawOrder() {
		const { board, settings } = state;
		const order = HomeRowModel.orderOf(board, settings.keys);
		const options = Object.keys(board.presets).map((id) => [id, orderWords(id)]);
		if (order === null) options.push([OWN_ORDER, t(TEXT + 'own_order')]);
		fill($('order'), options, order || OWN_ORDER);
		const hands = state.fingering && HomeRowModel.handsOfProfile(state.fingering, board);
		$('fingering-item').hidden = !hands || HomeRowModel.same(hands, settings.hands);
	}

	/** The three times, made once so that the focus stays on the one changed. */
	function drawTimes() {
		for (const name of TIMES) {
			if (!$(name)) {
				const field = document.createElement('p');
				field.className = 'field';
				const label = document.createElement('label');
				label.htmlFor = name;
				const input = document.createElement('input');
				Object.assign(input, { type: 'number', id: name, step: TIME_STEP_MS });
				[input.min, input.max] = state.board.bounds[name];
				input.setAttribute('aria-describedby', `${name}-note`);
				input.addEventListener('change', () => keepTime(name, input));
				const note = document.createElement('small');
				note.id = `${name}-note`;
				note.className = 'note';
				field.append(label, input, note);
				$('times').append(field);
			}
			$(name).labels[0].textContent = t(TEXT + name);
			$(`${name}-note`).textContent = t(`${TEXT}${name}_note`);
			$(name).value = state.settings[name];
		}
	}

	/** Keeps a time within its bounds, or puts back the one in force. */
	function keepTime(name, input) {
		const value = Math.round(Number(input.value));
		if (input.value === '' || !Number.isFinite(value)) return drawTimes();
		change({ [name]: Math.min(Math.max(value, Number(input.min)), Number(input.max)) });
	}

	function draw() {
		const focused = document.activeElement && document.activeElement.id;
		const { settings } = state;
		$('enabled').checked = settings.enabled;
		$('opposite').checked = settings.opposite_hand;
		$('one-shots').checked = settings.layer_one_shots;
		$('layer-hand-field').hidden = !settings.layer_one_shots;
		fill(
			$('layer-hand'),
			Object.keys(HAND_WORDS).map((hand) => [hand, t(HAND_WORDS[hand])]),
			settings.one_shot_hand
		);
		$('reason').hidden = !state.reason;
		$('reason').textContent = state.reason ? t(state.reason) : '';
		$('restart-section').hidden = !state.needs_restart;
		drawOrder();
		drawChosen();
		drawBoard();
		drawTimes();
		const target = focused && $(focused);
		if (target && target !== document.activeElement && !target.hidden) target.focus();
	}

	function choose(code) {
		chosen = code;
		draw();
		$('chosen').focus();
	}

	// ======= The field to try it =======

	/** One letter, as it was understood: what it became, then why. */
	function showDecision({ code, became, modifier, why, waited }) {
		const what =
			became === 'modifier'
				? labelled(say.keyName(code), modifierWord(modifier))
				: labelled(say.keyName(code), t(TEXT + 'letter'));
		const line = document.createElement('li');
		const result = document.createElement('strong');
		result.textContent = what;
		const reason = document.createElement('small');
		reason.textContent = t(`${TEXT}why.${why}`, { ms: waited });
		line.append(result, reason);
		$('heard').prepend(line);
		while ($('heard').children.length > HEARD_MAX) $('heard').lastChild.remove();
	}

	/** Sends a key where the driver does not tell its decisions; it ignores it elsewhere. */
	function forward(event, value) {
		if (!event.code || event.repeat) return;
		send({ action: 'key', code: event.code, value, at: Math.round(performance.now()) });
	}

	/** The machine's next deadline on the page's clock. */
	function wait(deadline) {
		clearTimeout(timer);
		if (deadline === false) return;
		timer = setTimeout(
			() => send({ action: 'tick', at: Math.round(performance.now()) }),
			Math.max(0, deadline - performance.now()) + 1
		);
	}

	// ======= The page =======

	/** The host's state, or what became of a letter in the field. */
	window.receiveHomeRow = function (next) {
		if (state && next.session !== state.session) return;
		if (next.decision) return state && showDecision(next.decision);
		if ('deadline' in next) return wait(next.deadline);
		state = next;
		say = speaker({ os: next.platform, levels: next.levels, layers: {} }, () => []);
		draw();
		if (next.notice) announce(t(NOTICES[next.notice]));
	};

	const ask = (id, name, read) =>
		$(id).addEventListener('change', () => change({ [name]: read($(id)) }));
	ask('enabled', 'enabled', (box) => box.checked);
	ask('opposite', 'opposite_hand', (box) => box.checked);
	ask('one-shots', 'layer_one_shots', (box) => box.checked);
	ask('layer-hand', 'one_shot_hand', (select) => select.value);
	$('order').addEventListener('change', () => {
		if ($('order').value !== OWN_ORDER)
			change({ keys: HomeRowModel.keysOf(state.board, $('order').value) });
	});
	$('chosen').addEventListener('change', () => {
		const { value } = $('chosen');
		if (!isHomeRow(chosen)) return change({ hands: { ...state.settings.hands, [chosen]: value } });
		const { [chosen]: _, ...others } = state.settings.keys;
		change({ keys: value === NOTHING ? others : { ...others, [chosen]: value } });
	});
	$('fingering').addEventListener('click', () =>
		change({ hands: HomeRowModel.handsOfProfile(state.fingering, state.board) })
	);
	$('defaults').addEventListener('click', () => {
		const { enabled, layer_one_shots } = state.settings;
		const { board, platform } = state;
		change({
			...board.defaults,
			enabled,
			layer_one_shots,
			hands: HomeRowModel.boardHands(board),
			keys: HomeRowModel.keysOf(board, board.default_preset[platform])
		});
	});
	$('restart').addEventListener('click', () => send({ action: 'restart' }));

	$('test').addEventListener('focus', () => send({ action: 'test', on: true }));
	$('test').addEventListener('blur', () => send({ action: 'test', on: false }));
	$('test').addEventListener('keydown', (event) => {
		forward(event, DOWN);
		// A shortcut tried here must not act on the page.
		if (event.ctrlKey || event.metaKey || event.altKey) event.preventDefault();
	});
	$('test').addEventListener('keyup', (event) => forward(event, UP));

	const close = () => post({ action: 'cancel', session: state ? state.session : '' });
	$('close').addEventListener('click', close);
	document.addEventListener('keydown', (event) => {
		if (event.key === 'Escape' && !event.defaultPrevented) close();
	});
	document.addEventListener('i18n:applied', () => state && draw());
	post('ready');
}
