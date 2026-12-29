// _shared/ui/keyboard_map/script.js

/**
 * ==============================================================================
 * MODULE: Keyboard Map Page
 * DESCRIPTION:
 * « My keyboard »: the user's keyboard, drawn by keyviz, with what every key
 * does now, and the same in a list that is searched. The host sends one
 * snapshot of its live state (model.js) when the page is ready and each time
 * the window takes the focus again; the page changes no setting itself: a
 * « Change » button asks the host to open that setting's own editor.
 *
 * FEATURES & RATIONALE:
 * 1. The drawing and the list say the same: every key has its whole meaning in
 *    its name, and everything drawn is a line of the list.
 * 2. What the drawn keyboard lacks is never lost: the keys it has no place for
 *    are named under it, and the Esc and F row says how many settings it holds.
 * 3. A closed window costs nothing: the host computes only on a message.
 * ==============================================================================
 */

(function () {
	'use strict';

	const { LEVEL_NAMES, speaker, t } = KeyboardMapWords;
	const { el } = KeyboardMapList;
	// The keyboards offered, the most common first.
	const FORMS = Object.freeze([
		'apple_iso',
		'apple_ansi',
		'iso',
		'ansi',
		'jis',
		'abnt',
		'ergodox',
		'moonlander',
		'split_3x6_3',
		'ortho_4x12',
		'typematrix_2030'
	]);
	const FUNCTION_CODE = /^(?:Escape|F(?:[1-9]|1[0-2]))$/;
	const STORED = 'ergopti-keyboard-map';

	const post = makeHostBridge('keyboard_map_bridge');
	const $ = (id) => document.getElementById(id);
	let map = null;
	// What the board and the list last showed.
	let shown = null;
	const state = {
		view: 'all',
		layer: null,
		modifiers: null,
		kind: null,
		key: null,
		entry: null,
		query: '',
		off: false,
		...stored()
	};

	/** The keyboard and the row chosen last time, where the page may store them. */
	function stored() {
		try {
			const { form, functionRow } = JSON.parse(window.localStorage.getItem(STORED)) || {};
			return { form: FORMS.includes(form) ? form : null, functionRow: functionRow === true };
		} catch {
			// An inline page has no storage: the choice lasts as long as the window.
			return { form: null, functionRow: false };
		}
	}

	function remember() {
		try {
			const { form, functionRow } = state;
			window.localStorage.setItem(STORED, JSON.stringify({ form, functionRow }));
		} catch {
			// As in stored().
		}
	}

	const formShown = () => state.form || KEYVIZ.platformGeometry(map.os);

	// ============================
	// ======= 1/ Controls ========
	// ============================

	/** Radio buttons, drawn as one bar. */
	function choices(name, items) {
		return items.flatMap(([value, text]) => {
			const id = `${name}-${value}`;
			const input = el('input', { type: 'radio', id, name, value });
			input.checked = value === state[name];
			return [input, el('label', { for: id }, text)];
		});
	}

	const fill = (fieldset, name, title, items) =>
		fieldset.replaceChildren(el('legend', {}, title), ...choices(name, items));

	/** The layers and modifiers to choose from, the first one until the reader chooses. */
	function drawNarrowing(reader, say) {
		const levels = Object.keys(LEVEL_NAMES).filter((level) => map.levels[level]);
		const layers = [...reader.layers, ...levels];
		const sets = reader.modifierSets();
		if (!layers.includes(state.layer)) state.layer = layers.length ? layers[0] : null;
		if (!sets.includes(state.modifiers)) state.modifiers = sets.length ? sets[0] : null;
		const box = $('narrow');
		box.hidden = !['layers', 'shortcuts'].includes(state.view);
		if (state.view === 'layers')
			fill(
				box,
				'layer',
				t('keyviz.layer_selector'),
				layers.map((id) => [id, say.layerName(id)])
			);
		if (state.view === 'shortcuts')
			fill(
				box,
				'modifiers',
				t('keyboard_map.with'),
				sets.map((id) => [id, id.split('+').map(say.modifierName).join(' + ')])
			);
	}

	/** The kinds present, each a filter that says how many there are. */
	function drawKinds(reader) {
		const button = (kind, count) =>
			el(
				'button',
				{
					type: 'button',
					class: `km-${kind}`,
					'data-kind': kind,
					'aria-pressed': String(state.kind === kind),
					onclick: () => set({ kind: state.kind === kind ? null : kind, key: null })
				},
				[
					KeyboardMapMarks.mark(kind),
					` ${t(`keyboard_map.kind.${kind}`)} `,
					el('b', {}, String(count))
				]
			);
		$('kinds').hidden = state.view !== 'all';
		$('kinds').replaceChildren(
			...KeyboardMapView.KINDS.flatMap((kind) => {
				const count = reader.countOf(kind);
				return count ? [el('li', {}, button(kind, count))] : [];
			})
		);
	}

	/** What the view shows, in a sentence. */
	function note(reader, say) {
		if (state.view !== 'layers') return t(`keyboard_map.note.${state.view}`);
		if (LEVEL_NAMES[state.layer]) return t('keyboard_map.note.level');
		// With no layer, a held key that opens none must not be named for it.
		const key = state.layer ? reader.holders(state.layer).map(say.keyName).join(', ') : '';
		return key ? t('keyboard_map.note.layer', { key }) : t('keyboard_map.note.layer_unheld');
	}

	/** The keys with a setting that this drawing has no place for. */
	function sayMissing(reader, say, drawn) {
		const used = new Set(reader.listed(state).flatMap((entry) => entry.codes.filter(Boolean)));
		const lost = [...used].filter((code) => !drawn.has(code));
		const row = lost.filter((code) => FUNCTION_CODE.test(code)).length;
		const keys = lost.filter((code) => !FUNCTION_CODE.test(code)).map(say.keyName);
		$('on-row').textContent = row ? t('keyboard_map.on_row', { count: row }) : '';
		$('missing').textContent = keys.length
			? t('keyboard_map.missing', { keys: keys.join(', ') })
			: '';
	}

	// ============================
	// ======= 2/ Drawing =========
	// ============================

	const focusOn = (selector) => {
		const node = document.querySelector(selector);
		if (node) node.focus();
	};

	/** Draws everything again; the control that had the focus keeps it. */
	function render() {
		const { kind, entry } = (document.activeElement && document.activeElement.dataset) || {};
		const reader = KeyboardMapView.reader(map, state);
		const say = speaker(map, reader.holders);
		shown = { map, reader, say, state };
		$('layout').textContent = map.layout;
		$('message').textContent = map.paused ? t('keyboard_map.paused') : '';
		drawNarrowing(reader, say);
		drawKinds(reader);
		$('note').textContent = note(reader, say);
		sayMissing(reader, say, KeyboardMapBoard.draw(shown, $('board'), formShown(), chooseKey));
		const acts = {
			choose: chooseEntry,
			edit: ({ ref }) => post({ action: 'edit', ref }),
			back: () => chooseKey(null)
		};
		const { title, count, nodes } = KeyboardMapList.content({ ...shown, acts });
		$('list-title').textContent = title;
		$('found').textContent = count;
		$('entries').replaceChildren(...nodes);
		sayWhole();
		if (kind) focusOn(`[data-kind="${kind}"]`);
		if (entry) focusOn(`[data-entry="${entry}"]`);
	}

	/** Links the keys of what is pointed at, or of what is chosen once nothing is. */
	const point = (pointed) => KeyboardMapBoard.link(shown, $('board'), formShown(), pointed);

	/** Follows the pointer and the focus over the keys or the lines of the list. */
	function follow(area, find) {
		const at = ({ target }) => point(find(target));
		for (const event of ['pointerover', 'focusin']) area.addEventListener(event, at);
		for (const event of ['pointerleave', 'focusout'])
			area.addEventListener(event, () => point(null));
	}

	/** Says that the keyboard scrolls when the window is too narrow to show it whole. */
	function sayWhole() {
		const root = $('board').querySelector('.keyviz-board');
		$('sideways').hidden = root.scrollWidth <= root.clientWidth;
	}

	function set(changes) {
		Object.assign(state, changes);
		render();
	}

	/** Shows all one key does; the same key again, or null, goes back to the list. */
	function chooseKey(code) {
		$('search').value = '';
		set({ key: state.key === code ? null : code, entry: null, query: '' });
		if (code === null) $('list-title').focus();
	}

	/** Shows an entry on the board: its view, then its layer or its modifiers. */
	function chooseEntry(entry) {
		const again = state.entry === entry.id;
		const view = KeyboardMapView.viewOf(entry);
		if (again) return set({ entry: null });
		document.querySelector(`#view input[value="${view}"]`).checked = true;
		return set({
			entry: entry.id,
			view,
			...(view === 'layers' ? { layer: entry.layer } : {}),
			...(view === 'shortcuts' ? { modifiers: KeyboardMapView.modifiersOf(entry) } : {})
		});
	}

	/** Takes the host's snapshot; one that cannot be read whole is said, never half shown. */
	window.receiveKeyboardMap = (snapshot) => {
		try {
			map = KeyboardMapModel.read(snapshot);
		} catch (error) {
			console.error(error);
			map = null;
			$('map').hidden = true;
			$('message').textContent = t('keyboard_map.refused');
			return;
		}
		$('form').value = formShown();
		$('map').hidden = false;
		render();
	};

	// ============================
	// ======= 3/ Start ===========
	// ============================

	/** What reads the catalogue, which may land after the page (i18n.js). */
	function drawViews() {
		const views = KeyboardMapView.VIEWS.map((id) => [id, t(`keyboard_map.view.${id}`)]);
		fill($('view'), 'view', t('keyboard_map.view.label'), views);
		if (map) render();
	}

	function listen() {
		$('form').addEventListener('change', ({ target }) => {
			set({ form: target.value });
			remember();
		});
		$('function-row').addEventListener('change', ({ target }) => {
			set({ functionRow: target.checked });
			remember();
		});
		follow($('board'), (target) => {
			const key = target.closest('[data-key-id]');
			return key && { entry: null, key: key.dataset.keyId };
		});
		follow($('entries'), (target) => {
			const line = target.closest('li');
			return line && { entry: line.querySelector('[data-entry]').dataset.entry, key: null };
		});
		window.addEventListener('resize', () => map && sayWhole());
		$('off').addEventListener('change', ({ target }) => set({ off: target.checked }));
		$('views').addEventListener('change', ({ target }) => {
			set({ [target.name]: target.value, key: null, entry: null, kind: null });
			focusOn(`input[name="${target.name}"]:checked`);
		});
		$('search').addEventListener('input', ({ target }) => set({ query: target.value }));
		// Settings changed elsewhere while the window was behind are read again.
		window.addEventListener('focus', () => map && post({ action: 'refresh' }));
		document.addEventListener('i18n:applied', drawViews);
		document.addEventListener('keydown', ({ key }) => {
			if (key !== 'Escape') return;
			if (map && (state.query || state.key)) chooseKey(null);
			else post({ action: 'close' });
		});
	}

	for (const id of FORMS)
		$('form').append(el('option', { value: id }, KEYVIZ.getGeometry(id).name));
	$('function-row').checked = state.functionRow;
	drawViews();
	listen();
	post('ready');
})();
