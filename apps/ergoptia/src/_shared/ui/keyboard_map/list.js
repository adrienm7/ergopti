// _shared/ui/keyboard_map/list.js

/**
 * ==============================================================================
 * MODULE: Keyboard Map List
 * DESCRIPTION:
 * The list beside the drawing of « My keyboard »: every entry of the view, the
 * ones a search finds, or everything one key does. It holds all the drawing
 * shows, so it is its equal for a reader who does not see it.
 * ==============================================================================
 */

const KeyboardMapList = (function () {
	'use strict';

	const { t } = KeyboardMapWords;
	// The headings, in the order they are read.
	const FAMILIES = Object.freeze([
		'key',
		'tap_hold',
		'taps',
		'pair',
		'chord',
		'release',
		'sequence',
		'shortcut',
		'script',
		'layer',
		'gesture'
	]);

	// The headings another text of the window already words.
	const HEADINGS = Object.freeze({
		taps: 'keyboard_map.kind.repeat',
		sequence: 'shortcut_sequences.editor.kind.sequence'
	});

	/** The heading of a family. */
	const heading = (family) =>
		HEADINGS[family] ? t(HEADINGS[family]) : t(`keyboard_map.family.${family}`);

	/** An element with its attributes and children; a null child or attribute is left out. */
	function el(tag, attributes, children) {
		const node = document.createElement(tag);
		for (const [name, value] of Object.entries(attributes || {}))
			if (name === 'onclick') node.addEventListener('click', value);
			else if (value !== null) node.setAttribute(name, value);
		const list = children === undefined ? [] : [].concat(children);
		node.append(...list.filter((child) => child !== null));
		return node;
	}

	/** Folds case and accents, so a search matches what it reads like, in Turkish too. */
	const fold = (text) => text.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();

	/** One entry: what it does, how it is asked, and a button to change it. */
	function line(shown, entry, number) {
		const kind = shown.reader.kindOf(entry);
		const off = entry.on
			? null
			: el(
					'em',
					{},
					t(entry.refused ? 'shortcut_sequences.editor.refused' : 'keyboard_map.off.tag')
				);
		const row = el(
			'button',
			{
				type: 'button',
				'aria-pressed': String(shown.state.entry === entry.id),
				'data-entry': entry.id,
				onclick: () => shown.acts.choose(entry)
			},
			[
				number ? el('b', {}, String(number)) : kind ? KeyboardMapMarks.mark(kind) : null,
				el('strong', {}, shown.say.effect(entry)),
				off,
				el('kbd', {}, shown.say.trigger(entry)),
				entry.scope ? el('small', {}, shown.say.scope(entry)) : null
			]
		);
		const label = t('keyboard_map.edit_of', { action: shown.say.effect(entry) });
		const change =
			entry.ref === null
				? null
				: el(
						'button',
						{ type: 'button', 'aria-label': label, onclick: () => shown.acts.edit(entry) },
						t('keyboard_map.edit')
					);
		return el('li', {}, [row, change]);
	}

	/** The entries under the heading of their family, numbered as the links are. */
	function groups(shown, entries) {
		const numbered = shown.state.view === 'combinations' ? shown.reader.numbers() : new Map();
		return FAMILIES.flatMap((family) => {
			const mine = entries.filter((entry) => entry.family === family);
			if (!mine.length) return [];
			const lines = mine.map((entry) => line(shown, entry, numbered.get(entry.id)));
			return [el('h3', {}, heading(family)), el('ul', {}, lines)];
		});
	}

	/** The settings of a conflict, and which one runs. */
	function conflict(shown, found) {
		const effectOf = (id) => shown.say.effect(shown.map.entries.find((entry) => entry.id === id));
		const text = t('keyboard_map.conflict.text', {
			keys: `${shown.say.keyName(found.held)} + ${shown.say.keyName(found.code)}`,
			winner: effectOf(found.winner),
			hidden: found.hidden.map(effectOf).join(', ')
		});
		return el('p', { class: 'km-conflict' }, [
			el('strong', {}, t('keyboard_map.conflict.title')),
			` ${text}`
		]);
	}

	/** What a key types on each level of the layout. */
	function typed(shown, code) {
		const rows = KeyboardMapModel.LEVELS.flatMap((level) => {
			const cell = (shown.map.levels[level] || {})[code];
			if (!cell) return [];
			const text =
				typeof cell === 'string' ? cell.trim() : `${cell.dead} (${t('keyviz.dead_key')})`;
			return [el('dt', {}, shown.say.layerName(level)), el('dd', {}, text || t('key_name.space'))];
		});
		return rows.length ? el('dl', {}, rows) : null;
	}

	/** Everything a key does. */
	const ofKey = (shown, code) => [
		el('button', { type: 'button', id: 'back', onclick: shown.acts.back }, t('keyboard_map.back')),
		typed(shown, code),
		...shown.map.conflicts
			.filter(({ held, code: key }) => [held, key].includes(code))
			.map((found) => conflict(shown, found))
	];

	/** The entries whose words hold the search. */
	const found = (shown, needle) =>
		shown.reader.entries.filter((entry) =>
			fold(
				`${shown.say.effect(entry)} ${shown.say.trigger(entry)} ${entry.apps.join(' ')}`
			).includes(needle)
		);

	/**
	 * The list to show.
	 * @param {{map: object, reader: object, say: object, state: object, acts: object}} shown -
	 *   The model, its reader (view.js), its words (words.js), what the reader chose and what
	 *   the buttons do: `choose` and `edit`, given an entry, and `back`.
	 * @returns {{title: string, count: string, nodes: Element[]}}
	 */
	function content(shown) {
		const needle = fold(shown.state.query.trim());
		if (needle) {
			const entries = found(shown, needle);
			const nodes = entries.length
				? groups(shown, entries)
				: [el('p', {}, t('keyboard_map.search.none'))];
			return {
				title: t('keyboard_map.list'),
				count: t('keyboard_map.search.count', { count: entries.length }),
				nodes
			};
		}
		const code = shown.state.key;
		const entries = code ? shown.reader.of(code) : shown.reader.listed(shown.state);
		const before = code
			? ofKey(shown, code)
			: shown.state.view === 'all'
				? shown.map.conflicts.map((found) => conflict(shown, found))
				: [];
		const nothing = el('p', {}, t(code ? 'keyboard_map.types_only' : 'keyboard_map.empty'));
		return {
			title: code
				? t('keyboard_map.key', { key: shown.say.keyName(code) })
				: t('keyboard_map.list'),
			count: '',
			nodes: [...before, ...(entries.length ? groups(shown, entries) : [nothing])].filter(Boolean)
		};
	}

	return { el, content };
})();
