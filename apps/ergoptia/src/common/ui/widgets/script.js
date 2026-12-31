// common/ui/widgets/script.js

/**
 * ==============================================================================
 * MODULE: Desktop Widgets Page
 * DESCRIPTION:
 * The widgets on the desktop with the settings of each, and the gallery of those that
 * can be added. The host owns them: the page sends one message per change and draws the
 * state the host answers with (widgets/engine/widget_session.lua, and
 * widgets/ui/window.ahk on Windows).
 *
 * FEATURES & RATIONALE:
 * 1. A preview is the drawing the desktop gets, made by the same engine from the same
 *    figures: nothing here counts or draws a widget of its own.
 * 2. Everything the mouse does on the desktop has a control here: the place, the size
 *    and the removal, so the keyboard is enough.
 * 3. A state arrives at each read of the statistics: a card is made once and only its
 *    values change, so a menu that is open or focused stays so.
 * ==============================================================================
 */
'use strict';
{
	const NOTICES = Object.freeze({ added: 'widgets.added', removed: 'widgets.removed' });
	const STATES = Object.freeze({
		off: 'widgets.state.off',
		loading: 'widgets.state.loading',
		unreadable: 'widgets.state.unreadable'
	});
	/** The name of a kind of widget; the metric when it is what tells it apart. */
	const NAMES = Object.freeze({
		speed: 'widgets.metric.speed',
		live: 'widgets.name_live',
		figure: 'widgets.name_figure',
		goal: 'widgets.name_goal',
		streak: 'widgets.run',
		bars: 'widgets.name_bars',
		curve: 'widgets.name_curve',
		calendar: 'widgets.name_calendar',
		hours: 'widgets.hours_title',
		records: 'widgets.records',
		applications: 'widgets.ranking.applications',
		shortcuts: 'widgets.ranking.shortcuts',
		tap_hold: 'widgets.split',
		words: 'widgets.ranking.words',
		best: 'widgets.best',
		accuracy: 'widgets.name_accuracy',
		saved: 'widgets.metric.saved',
		compare: 'widgets.compare',
		weekdays: 'widgets.weekdays',
		dashboard: 'widgets.name_dashboard',
		keys_heat: 'widgets.keyboard',
		hands: 'widgets.hands',
		layout: 'widgets.layout'
	});
	/** The title of each group of the gallery. */
	const THEMES = Object.freeze({
		statistics: 'widgets.theme.statistics',
		keyboard: 'widgets.theme.keyboard',
		time: 'widgets.theme.time'
	});
	const HUES = Object.freeze({
		red: 'hs_config.color_red',
		orange: 'hs_config.color_orange',
		amber: 'widgets.hue_amber',
		yellow: 'hs_config.color_yellow',
		lime: 'hs_config.color_lime',
		green: 'hs_config.color_green',
		teal: 'hs_config.color_turquoise',
		cyan: 'hs_config.color_cyan',
		sky: 'widgets.hue_sky',
		blue: 'hs_config.color_blue',
		indigo: 'hs_config.color_indigo',
		purple: 'hs_config.color_purple',
		fuchsia: 'widgets.hue_fuchsia',
		pink: 'hs_config.color_pink',
		stone: 'widgets.hue_stone'
	});
	/** The arrow of each move, pointing up and turned. */
	const MOVES = Object.freeze({ left: -90, up: 0, down: 180, right: 90 });
	const MINUTES = 60;
	/** The width, in the engine's units, over which a widget takes two columns of the gallery. */
	const WIDE = 2000;
	const DARK = window.matchMedia('(prefers-color-scheme: dark)');
	const CONTRAST = window.matchMedia('(prefers-contrast: more), (forced-colors: active)');

	const post = makeHostBridge('widgets_bridge');
	const $ = (id) => document.getElementById(id);
	let state = null;
	/** The last time the host said where to go: it says it again with every state. */
	let aimed = 0;
	/** The cards by the id of their widget and by the kind they offer, the groups by theme. */
	const cards = { mine: new Map(), gallery: new Map(), themes: new Map() };

	/** A page that never received its session may still close. */
	const send = (action, more = {}) =>
		post({ session: state ? state.session : '', action, ...more });

	/** The active locale's text of a key, its {names} filled in. */
	function t(key, values = {}) {
		const text = (window._i18n_strings || {})[key] || key;
		return text.replace(/\{(\w+)\}/g, (whole, name) => String(values[name] ?? whole));
	}

	function make(name, properties = {}, ...children) {
		const made = Object.assign(document.createElement(name), properties);
		made.append(...children);
		return made;
	}

	const appearance = () => (CONTRAST.matches ? 'contrast' : DARK.matches ? 'dark' : 'light');

	function paint(card, of) {
		const look = appearance();
		window.paintWidget(card.preview, of.drawing, of[look], of.ground[look]);
	}

	const percent = (n) => t('widgets.percent', { n });

	/** A goal as the widget writes it: a time counts in minutes. */
	function goalText(goal, metric) {
		if (metric === 'clean') return percent(goal);
		if (metric !== 'time') return goal.toLocaleString(document.documentElement.lang || undefined);
		if (goal < MINUTES) return t('widgets.minutes', { n: goal });
		const [h, m] = [Math.floor(goal / MINUTES), goal % MINUTES];
		if (m === 0) return t('widgets.whole_hours', { h });
		return t('widgets.hours', { h, m: String(m).padStart(2, '0') });
	}

	/** What each setting offers, for a widget and its kind. */
	const FIELDS = Object.freeze([
		{
			id: 'metric',
			label: 'widgets.field_metric',
			offers: (_, kind) => kind.metrics,
			name: (metric) => t(`widgets.metric.${metric}`)
		},
		{
			id: 'days',
			label: 'widgets.field_days',
			offers: (_, kind) => (kind.has_days ? state.periods : []),
			name: (days) => t(`widgets.period.${days}`)
		},
		{
			id: 'goal',
			label: 'widgets.field_goal',
			offers: ({ goals }, kind) => (kind.has_goal ? goals : []),
			name: (goal, { metric }) => goalText(goal, metric)
		},
		{
			id: 'hue',
			label: 'hs_config.label_color',
			offers: () => state.hues,
			name: (hue) => t(HUES[hue])
		},
		{
			id: 'size',
			label: 'widgets.field_size',
			offers: (_, kind) => kind.sizes,
			name: (size) => size.replace('x', ' × ')
		},
		{
			id: 'scale',
			label: 'widgets.field_scale',
			offers: () => state.scales,
			name: percent
		},
		{
			id: 'opacity',
			label: 'widgets.field_opacity',
			offers: () => state.opacities,
			name: percent
		}
	]);

	/** Writes what a setting offers and the one chosen, touching nothing that is the same. */
	function fill(select, field, widget, kind) {
		const offers = field.offers(widget, kind);
		select.parentElement.hidden = offers.length < 2;
		const texts = offers.map((offer) => field.name(offer, widget));
		const mark = JSON.stringify([offers, texts]);
		if (select.dataset.offers !== mark) {
			select.dataset.offers = mark;
			select.replaceChildren(
				...offers.map((offer, i) => make('option', { value: String(offer), textContent: texts[i] }))
			);
		}
		select.value = String(widget[field.id]);
	}

	function arrow(degrees) {
		const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
		svg.setAttribute('viewBox', '0 0 20 20');
		svg.setAttribute('aria-hidden', 'true');
		const path = document.createElementNS(svg.namespaceURI, 'path');
		path.setAttribute('d', 'M10 17V4M4.5 9.5 10 4l5.5 5.5');
		path.setAttribute('transform', `rotate(${degrees} 10 10)`);
		for (const [key, value] of Object.entries({
			fill: 'none',
			stroke: 'currentColor',
			'stroke-width': '2',
			'stroke-linecap': 'round',
			'stroke-linejoin': 'round'
		}))
			path.setAttribute(key, value);
		svg.append(path);
		return svg;
	}

	/** The card of a widget on the desktop, with a control for each of its settings. */
	function mineCard(widget) {
		const { id } = widget;
		const name = t(NAMES[widget.kind]);
		const title = make('h3', { textContent: name, id: `widget-${id}` });
		const selects = Object.fromEntries(
			FIELDS.map((field) => {
				const select = make('select');
				select.addEventListener('change', () =>
					send('set', { id, field: field.id, value: select.value })
				);
				return [field.id, select];
			})
		);
		const above = make('input', { type: 'checkbox' });
		above.addEventListener('change', () =>
			send('set', { id, field: 'above', value: above.checked ? '1' : '0' })
		);
		const moves = Object.entries(MOVES).map(([way, degrees]) => {
			const button = make('button', { type: 'button', className: 'move' }, arrow(degrees));
			button.setAttribute('aria-label', t(`widgets.move.${way}`));
			button.addEventListener('click', () => send('move', { id, field: way }));
			return button;
		});
		const move = make(
			'menu',
			{ className: 'moves' },
			...moves.map((button) => make('li', {}, button))
		);
		move.setAttribute('aria-label', t('widgets.field_move'));
		const remove = make('button', { type: 'button', textContent: t('button.remove') });
		remove.setAttribute('aria-label', `${t('button.remove')} : ${name}`);
		remove.addEventListener('click', () => send('remove', { id }));
		const preview = make('figure', { className: 'preview' });
		const settings = make(
			'fieldset',
			{ className: 'settings' },
			make('legend', {}, title),
			make(
				'p',
				{ className: 'fields' },
				...FIELDS.map((field) =>
					make('label', { className: 'field' }, t(field.label), selects[field.id])
				)
			),
			make('label', { className: 'switch' }, above, t('widgets.field_above')),
			move,
			remove
		);
		const item = make('li', { className: 'card' }, preview, settings);
		item.setAttribute('aria-labelledby', title.id);
		return { item, preview, selects, above, remove };
	}

	/** The card of a kind the gallery offers. */
	function galleryCard(kind) {
		const name = t(NAMES[kind.id]);
		const add = make('button', {
			type: 'button',
			className: 'primary',
			textContent: t('learned_words.add')
		});
		add.setAttribute('aria-label', `${t('learned_words.add')} : ${name}`);
		add.addEventListener('click', () => send('add', { field: kind.id }));
		const preview = make('figure', { className: 'preview' });
		const words = make('header', {}, make('h4', { textContent: name }));
		if (kind.private)
			for (const key of ['widgets.private_note', 'widgets.sharing_limit'])
				words.append(make('p', { className: 'note', textContent: t(key) }));
		const isWide = kind.drawing.w > WIDE;
		const item = make('li', { className: isWide ? 'card wide' : 'card' }, preview, words, add);
		return { item, preview, add };
	}

	/** A group of the gallery: its title, then its cards. */
	function themeGroup(theme) {
		const title = make('h3', { textContent: t(THEMES[theme]), id: `theme-${theme}` });
		const list = make('ul', { className: 'gallery' });
		const item = make('li', { className: 'theme' }, title, list);
		item.setAttribute('aria-labelledby', title.id);
		return { item, list };
	}

	/** Keeps one card for each entry: those that stay are the same elements. */
	function keep(held, entries, idOf, create) {
		const wanted = new Set(entries.map(idOf));
		for (const [id, card] of held) {
			if (wanted.has(id)) continue;
			card.item.remove();
			held.delete(id);
		}
		for (const entry of entries) if (!held.has(idOf(entry))) held.set(idOf(entry), create(entry));
		return held;
	}

	/** Puts the cards in a list, in order. One that moves loses the focus: only when needed. */
	function place(list, items) {
		const there = [...list.children];
		if (items.some((item, i) => item !== there[i])) list.append(...items);
	}

	/** What the gallery offers, by theme. */
	function drawGallery(isOff) {
		// Without the statistics, what shows something at once comes first.
		const offered = isOff
			? [...state.kinds].sort((a, b) => a.needs_statistics - b.needs_statistics)
			: state.kinds;
		const gallery = keep(cards.gallery, offered, ({ id }) => id, galleryCard);
		const themes = [...new Set(offered.map(({ theme }) => theme))];
		const groups = keep(cards.themes, themes, (theme) => theme, themeGroup);
		for (const theme of themes) {
			const kinds = offered.filter((kind) => kind.theme === theme);
			place(
				groups.get(theme).list,
				kinds.map(({ id }) => gallery.get(id).item)
			);
		}
		place(
			$('gallery'),
			themes.map((theme) => groups.get(theme).item)
		);
		for (const kind of offered) {
			const card = gallery.get(kind.id);
			card.add.disabled = state.is_full;
			paint(card, kind);
		}
	}

	/**
	 * The offer to turn the statistics on: above everything when a widget of the desktop
	 * waits for them, else in the gallery, where they are only a source among others.
	 */
	function drawOffer(isOff, isAwaited) {
		$('enable').hidden = !isOff;
		const next = $(isAwaited ? 'status' : 'gallery');
		if (next.previousElementSibling !== $('enable')) next.before($('enable'));
	}

	function draw() {
		const kinds = new Map(state.kinds.map((kind) => [kind.id, kind]));
		const isAwaited = state.widgets.some(({ kind }) => kinds.get(kind).needs_statistics);
		const isOff = state.state === 'off';
		// A widget without figures has nothing to say about the statistics.
		const problem = isOff && !isAwaited ? undefined : STATES[state.state];
		$('state').textContent = problem ? t(problem) : '';
		$('state').hidden = !problem;
		drawOffer(isOff, isAwaited);
		const nothing = state.widgets.length === 0;
		$('none').hidden = !nothing;
		$('switches').hidden = nothing;
		$('sharing-limit').hidden = nothing;
		for (const id of ['hidden', 'locked', 'discreet']) $(id).checked = state[id];
		$('full').hidden = !state.is_full;
		$('full').textContent = t('widgets.full', { n: state.widgets.length });

		const mine = keep(cards.mine, state.widgets, ({ id }) => id, mineCard);
		place(
			$('mine'),
			state.widgets.map(({ id }) => mine.get(id).item)
		);
		for (const widget of state.widgets) {
			const card = mine.get(widget.id);
			for (const field of FIELDS)
				fill(card.selects[field.id], field, widget, kinds.get(widget.kind));
			card.above.checked = widget.above;
			paint(card, widget);
		}
		drawGallery(isOff);
	}

	/** Brings the gallery, the settings, or those of one widget under the eyes and the focus. */
	function go(target) {
		if (!target) return;
		const card = cards.mine.get(Number(target));
		if (card) {
			card.item.scrollIntoView({ block: 'start' });
			// The size, which every widget offers.
			card.selects.size.focus({ preventScroll: true });
			return;
		}
		const title = $(target === 'gallery' ? 'gallery-title' : 'mine-title');
		title.scrollIntoView({ block: 'start' });
		title.focus({ preventScroll: true });
	}

	/** The host's state: { state: the JSON the engine wrote, aim, target }. */
	window.receiveWidgets = (message) => {
		const next = JSON.parse(message.state);
		if (state && next.session !== state.session) return;
		const wasEnabling = document.activeElement === $('enable-now');
		const removed = [...$('mine').children].findIndex((item) =>
			item.contains(document.activeElement)
		);
		state = next;
		draw();
		// A widget that is gone hands the focus to the one that took its place.
		if (removed >= 0 && !$('mine').contains(document.activeElement)) {
			const left = state.widgets[Math.min(removed, state.widgets.length - 1)];
			(left ? cards.mine.get(left.id).remove : $('close')).focus();
		}
		if (wasEnabling && $('enable').hidden) $('gallery-title').focus();
		const notice = NOTICES[state.notice];
		if (notice) $('status').textContent = t(notice);
		if (message.aim > aimed) {
			aimed = message.aim;
			go(message.target);
		}
	};

	for (const id of ['hidden', 'locked', 'discreet'])
		$(id).addEventListener('change', () =>
			send('all', { field: id, value: $(id).checked ? '1' : '0' })
		);
	for (const look of [DARK, CONTRAST])
		look.addEventListener('change', () => {
			if (state) draw();
		});
	$('enable-now').addEventListener('click', () => send('enable'));
	const close = () => send('cancel');
	$('close').addEventListener('click', close);
	// A double click on a preview: a shortcut of the mouse for the button below it, which
	// every other way uses.
	document.addEventListener('dblclick', ({ target }) => {
		if (!state || state.is_full) return;
		const pressed = [...cards.gallery].find(([, { preview }]) => preview.contains(target));
		if (pressed) send('add', { field: pressed[0] });
	});
	document.addEventListener('keydown', (event) => {
		if (event.key === 'Escape' && !event.isComposing) close();
	});
	// The names of a card are written once: another language makes the cards again.
	document.addEventListener('i18n:applied', () => {
		if (!state) return;
		for (const held of Object.values(cards)) held.clear();
		for (const list of ['mine', 'gallery']) $(list).replaceChildren();
		draw();
	});
	post('ready');
}
