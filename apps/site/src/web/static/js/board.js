// apps/site/src/web/static/js/board.js

/**
 * ==============================================================================
 * MODULE: Keyboard Keys And Layers
 * DESCRIPTION:
 * Makes the keys of a drawn keyboard ones to press, where its page asks for it: a
 * figure that explains one layer stays a picture. Every key goes down under a finger.
 * Shift, AltGr, Caps Lock and the dead keys stay down and change the drawing for the
 * layer they open; the same key again goes back. The list and the buttons under a
 * drawing, where the page has them, show the same layer.
 *
 * FEATURES & RATIONALE:
 * 1. Each layer is a drawing of its own, made with the page and fetched when it is
 *    asked for. It says where each of its keys leads: no rule of a layout is here.
 * 2. Until a layer is chosen the stylesheet decides, by the width of the screen;
 *    the list only says which one it shows.
 * 3. The caption is a status: a screen reader hears once what the drawing became.
 * 4. A drawing that does not come leaves the last one, and the caption says so.
 * 5. The keys that change the layer are buttons with a pressed state behind one tab
 *    stop, the arrows moving between them. Where the page shows its own buttons,
 *    larger than the keys of a phone, those are the ones a keyboard reaches.
 * ==============================================================================
 */

/** How long a key stays down at least: a tap is shorter than an eye sees. */
const DOWN_MS = 120;
const KEY = '.keyviz-key';
/** The marks keyviz leaves on a key that is held, and on the dead key being shown. */
const HELD = ['keyviz-pressed', 'keyviz-dead-open'];
/** Where each arrow goes among the keys that change the layer. */
const STEPS = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 };

/** What a key does besides typing: the modifier it is, or the dead key it starts. */
const actionOf = ({ dataset }) => dataset.modifier ?? dataset.deadState;
/** What a drawing says of itself: its layer, its dead key and where its keys lead. */
const stateOf = (box) => JSON.parse(box?.querySelector('svg')?.dataset.board ?? 'null');
const fill = (text, name) => text.replace('{name}', () => name);

/** Every key of a figure goes down under a finger, and up again. */
function lower(figure) {
	figure.addEventListener('pointerdown', ({ target }) => {
		const key = target.closest(KEY);
		if (!key) return;
		const since = performance.now();
		const up = () => {
			for (const end of ['pointerup', 'pointercancel']) removeEventListener(end, up);
			setTimeout(() => key.classList.remove('is-down'), DOWN_MS - (performance.now() - since));
		};
		key.classList.add('is-down');
		for (const end of ['pointerup', 'pointercancel']) addEventListener(end, up);
	});
}

/** The keyboard of one figure whose keys change its layer. */
class Keyboard {
	constructor(figure) {
		const { source, label, failed, words } = figure.dataset;
		Object.assign(this, { figure, source, label, failed });
		this.words = JSON.parse(words);
		this.list = figure.querySelector('select');
		this.buttons = [...figure.querySelectorAll('[data-press]')];
		this.drawings = [...figure.querySelectorAll('[data-layer]')];
		[this.chosen, this.caption] = figure.querySelectorAll('.chosen');
		this.fetched = new Map();
		/** The layer asked for last, undefined while it is the stylesheet's. */
		this.shown = undefined;
		this.turn = 0;
		this.pending = Promise.resolve();
	}

	/** The drawing the stylesheet shows. */
	get first() {
		return this.drawings.find((drawing) => drawing.offsetParent !== null) ?? this.drawings[0];
	}

	/** The drawing on the screen. */
	get box() {
		return this.shown === undefined ? this.start : this.chosen;
	}

	connect() {
		const { figure, list } = this;
		this.start = this.first;
		this.arrange();
		addEventListener('resize', () => {
			if (this.shown === undefined) this.start = this.first;
			this.arrange();
		});
		list?.addEventListener('change', () => (this.pending = this.show(list.value)));
		for (const button of this.buttons)
			button.addEventListener('click', () => this.press(button.dataset.press));
		// On the figure: it holds the buttons that do the same for a keyboard on a phone.
		figure.addEventListener('click', ({ target }) => this.pressKey(target.closest(KEY)));
		figure.addEventListener('keydown', (event) => this.keydown(event));
		for (const near of ['pointerenter', 'focusin'])
			figure.addEventListener(near, () => this.prepare(), { once: true });
	}

	/** Bring the layers one press away, so that the first press shows at once. */
	prepare() {
		for (const id of Object.values(this.moves)) if (id) this.layer(id).catch(() => {});
	}

	/** Where the keys of the drawing lead; one the list alone gives has those of the first. */
	get moves() {
		return (stateOf(this.box) ?? stateOf(this.start)).moves;
	}

	/** The drawing of a layer. One that did not come is asked again the next time. */
	layer(id) {
		if (!this.fetched.has(id)) {
			const drawing = fetch(`${this.source}/${id}.svg`).then((answer) => {
				if (!answer.ok) throw new Error(`${answer.url}: ${answer.status}`);
				return answer.text();
			});
			drawing.catch(() => this.fetched.delete(id));
			this.fetched.set(id, drawing);
		}
		return this.fetched.get(id);
	}

	pressKey(key) {
		if (key && actionOf(key)) this.press(actionOf(key));
	}

	/** One press after another: each starts from the layer the one before it showed. */
	press(action) {
		this.pending = this.pending.then(() => {
			const id = this.moves[action];
			return id === undefined ? undefined : this.show(id);
		});
		return this.pending;
	}

	/** Show a layer, or with no name the drawing the page started with. */
	async show(id) {
		const turn = ++this.turn;
		try {
			const svg = id && (await this.layer(id));
			// Another layer was chosen meanwhile: its drawing is the one to show.
			if (turn !== this.turn) return;
			const focused = this.keys().indexOf(document.activeElement);
			if (svg) this.chosen.innerHTML = svg;
			this.shown = id || undefined;
			this.chosen.hidden = !id;
			this.figure.toggleAttribute('data-drawn', Boolean(id));
			this.arrange();
			this.keys()[focused]?.focus();
			this.say(this.described().caption);
		} catch (error) {
			if (turn !== this.turn) return;
			console.error('[board] The layer did not come:', error);
			this.sync();
			this.say(this.failed);
		}
	}

	/** Every key drawn, in the order all the drawings of a layout have. */
	keys() {
		return [...this.box.querySelectorAll(KEY)];
	}

	/** The name and the caption of the layer shown. */
	described() {
		const option = this.option(this.shown ?? this.start.dataset.layer);
		if (option) return { name: option.text, caption: option.dataset.caption };
		const { layer, dead, sign } = stateOf(this.box);
		const { layers, names, dead: named, after } = this.words;
		if (dead === null) return layers[layer];
		const name = names[dead] ?? sign;
		const held = layer === 'base' ? '' : ` + ${layers[layer].name}`;
		return { name: fill(named, name) + held, caption: fill(after[layer], name) };
	}

	/** The list's own entry for a layer, if it has one. */
	option(id) {
		return [...(this.list?.options ?? [])].find(({ value }) => value === id);
	}

	/** Put a caption in place of those of the two widths. */
	say(text) {
		this.figure.dataset.chosen = '';
		this.caption.hidden = false;
		this.caption.textContent = text;
	}

	/** Make the list and the buttons say what the drawing shows. */
	sync() {
		const id = this.shown ?? this.start.dataset.layer;
		if (this.list) {
			// A layer the list has no line for is told by the line it starts with.
			const near = [...this.list.options].filter(({ value }) => `${id}-`.startsWith(`${value}-`));
			this.list.value = near.sort((a, b) => b.value.length - a.value.length)[0]?.value ?? '';
		}
		const held = new Set(
			this.keys()
				.filter(({ classList }) => HELD.some((mark) => classList.contains(mark)))
				.map(actionOf)
		);
		for (const button of this.buttons)
			button.setAttribute('aria-pressed', held.has(button.dataset.press));
	}

	/** Make the drawing the control it is on this screen. */
	arrange() {
		this.sync();
		const { box, words } = this;
		const { name } = this.described();
		box.setAttribute('aria-label', `${this.label}. ${name}`);
		// Under buttons of the page's own the drawing stays a picture, its keys to touch.
		const drawn = !this.buttons.some(({ offsetParent }) => offsetParent !== null);
		box.setAttribute('role', drawn ? 'toolbar' : 'img');
		const svg = box.querySelector('svg');
		if (drawn) svg.removeAttribute('aria-hidden');
		else svg.setAttribute('aria-hidden', 'true');
		const { moves } = this;
		let stop = 0;
		for (const key of this.keys()) {
			const action = actionOf(key);
			if (!drawn || moves[action] === undefined) {
				key.setAttribute('aria-hidden', 'true');
				key.removeAttribute('tabindex');
				continue;
			}
			key.removeAttribute('aria-hidden');
			key.setAttribute('role', 'button');
			key.setAttribute('tabindex', stop);
			stop = -1;
			key.setAttribute('aria-label', this.nameOf(key, words));
			key.setAttribute(
				'aria-pressed',
				HELD.some((mark) => key.classList.contains(mark))
			);
		}
	}

	/** The name of a key that changes the layer. */
	nameOf(key, { layers, dead, names }) {
		const { modifier, deadState } = key.dataset;
		if (modifier) return layers[modifier].name;
		return fill(dead, names[deadState] ?? key.querySelector('.keyviz-legend').textContent);
	}

	/** Enter and Space press the key; the arrows go to the next one. */
	keydown(event) {
		const { key: name, target } = event;
		const key = target.closest?.(KEY);
		if (!key) return;
		if (name === 'Enter' || name === ' ') {
			// Held down, it presses once.
			if (!event.repeat) this.pressKey(key);
		} else if (STEPS[name]) this.move(key, STEPS[name]);
		else return;
		event.preventDefault();
	}

	/** Move the one tab stop to the next key that changes the layer, round the ends. */
	move(from, step) {
		const stops = this.keys().filter((key) => key.hasAttribute('tabindex'));
		const to = stops[(stops.indexOf(from) + step + stops.length) % stops.length];
		from.setAttribute('tabindex', '-1');
		to.setAttribute('tabindex', '0');
		to.focus();
	}
}

for (const figure of document.querySelectorAll('.board[data-source]')) {
	lower(figure);
	new Keyboard(figure).connect();
}
