<!-- apps/site/src/web/lib/islands/playground/Playground.svelte -->

<!--
The live part of the playground: a field that types as the app would, and the
page's own drawing of the layout, which follows the keys. It is loaded when the
visitor starts it; its words come from the page.
-->

<script>
	import { buildViewModel, getGeometry, layerStateOptions, renderSvg } from '@ergopti/keyviz';
	import { CATALOGUE } from '@ergopti/layouts';
	import { OPS, applyOps, fromKeyboardEvent } from '@ergopti/emulator';
	import { onMount, untrack } from 'svelte';
	import { SITE_GEOMETRY } from '#lib/keyboard/siteGeometry.js';
	import { FEATURES, browserKeeps, createPlayground, loadAbbreviations } from './engine.js';

	/** @type {{words: object, board: HTMLElement, layout: string, language: string}} */
	let { words, board, layout, language } = $props();

	const TICK_MS = 20;
	/** How long a key touched stays down: a tap is shorter than an eye sees. */
	const DOWN_MS = 120;
	const LAYERS = ['base', 'shift', 'option', 'shift_option'];
	const layoutFiles = import.meta.glob('#layouts-registry/*/*.keylayout', {
		query: '?raw',
		import: 'default'
	});
	const catalogueFiles = import.meta.glob(['#hotstrings-catalogue/*.json', '!**/labels.json'], {
		import: 'default'
	});
	/** Load the one file of a glob whose path ends as asked. */
	const load = (files, end) => {
		const path = Object.keys(files).find((name) => name.endsWith(`/${end}`));
		if (!path) throw new Error(`playground: no file ${end}`);
		return files[path]();
	};

	// The layouts drawn on the board the page already shows.
	const LAYOUTS = CATALOGUE.filter(({ geometry }) => geometry !== 'ansi');

	let chosen = $state(untrack(() => layout));
	let features = $state(Object.fromEntries(FEATURES.map((id) => [id, true])));
	let text = $state.raw({ value: '', start: 0, end: 0 });
	let keys = $state(0);
	let written = $state(0);
	let said = $state('');
	let field;
	let emulator;
	let model;
	let catalogue;
	let drawings = new Map();
	let shown = null;
	let build = 0;
	let latest = 0;
	// The keys the emulator saw go down, which it must see come up.
	const pressed = new Set();
	// The drawn key each of them lowered, on the layer shown then.
	const lowered = new Map();
	// The modifiers a finger latched on the drawing, for its next key.
	const latched = { shift: false, option: false };
	// The board is a Mac's: both its Option keys open the layer a PC has under AltGr.
	const LATCHES = {
		ShiftLeft: 'shift',
		ShiftRight: 'shift',
		AltLeft: 'option',
		AltRight: 'option'
	};

	/** Read the catalogue once, the first time the abbreviations are on. */
	function abbreviations() {
		catalogue ??= loadAbbreviations(language, (file) => load(catalogueFiles, file));
		return catalogue;
	}

	/** Assemble the emulator for the current choices; a later choice drops an earlier answer. */
	async function assemble() {
		const turn = ++build;
		const entry = CATALOGUE.find(({ id }) => id === chosen);
		const on = new Set(FEATURES.filter((id) => features[id]));
		const [file, hotstrings] = await Promise.all([
			load(layoutFiles, entry.file),
			on.has('hotstrings') ? abbreviations() : undefined
		]);
		if (turn !== build) return;
		({ emulator, model } = createPlayground({ entry, text: file, features: on, hotstrings }));
		redraw();
	}

	/** Draw one layer of the layout, in a box of its own that is shown or hidden. */
	function drawing(layer) {
		const box = document.createElement('div');
		box.innerHTML = renderSvg(
			// Its state, not only its layer: the modifiers that open it are drawn held.
			buildViewModel(
				model,
				getGeometry(SITE_GEOMETRY),
				layerStateOptions({ layer, deadKey: null })
			),
			{
				keyRole: 'img'
			}
		)
			.replace(/ (?:tabindex|role|aria-[a-z]+)="[^"]*"/g, '')
			.replace('<svg ', '<svg aria-hidden="true" focusable="false" ');
		box.className = 'layer';
		return box;
	}

	/** Show one layer on the page's board; the four are drawn once per layout, so a key only toggles them. */
	function draw(layer) {
		if (shown === layer) return;
		drawings.get(shown)?.classList.remove('is-shown');
		drawings.get(layer).classList.add('is-shown');
		shown = layer;
	}

	/** Replace the board's drawings by the current layout's. */
	function redraw() {
		drawings = new Map(LAYERS.map((layer) => [layer, drawing(layer)]));
		shown = null;
		draw('base');
		board.classList.add('layers');
		board.replaceChildren(...drawings.values());
	}

	/** Say what a text field cannot do: a shortcut or an action of the system. */
	function say(op) {
		if (op.op === OPS.SHORTCUT)
			said = `${words.shortcut} ${[...op.mods, op.char ?? op.code].join(' + ')}`;
		else if (op.op === OPS.ACTION) said = `${words.action} ${op.action.replaceAll('_', ' ')}`;
		else if (op.op === OPS.LAYER) said = op.active ? words.layer : '';
		else if (op.op === OPS.CAPS_WORD) said = op.active ? words.capsword : '';
	}

	function apply(ops) {
		if (!ops.length) return;
		const before = text.value.length;
		const { state, rest } = applyOps(
			{ ...text, start: field.selectionStart, end: field.selectionEnd },
			ops
		);
		rest.forEach(say);
		text = state;
		written += Math.max(0, state.value.length - before);
		field.value = state.value;
		field.setSelectionRange(state.start, state.end);
	}

	const layerOf = (shift, altgr) =>
		altgr ? (shift ? 'shift_option' : 'option') : shift ? 'shift' : 'base';
	const drawFor = (event) => draw(layerOf(event.shiftKey, event.getModifierState('AltGraph')));
	// An event is stamped before it is handled, so a tick may already be past it: time never goes back.
	const stamp = (at) => (latest = Math.max(latest, at));
	/** The key of a code on the layer shown. */
	const keyOf = (code) => drawings.get(shown).querySelector(`[data-code="${CSS.escape(code)}"]`);

	function down(event) {
		if (!emulator || browserKeeps(event)) return;
		event.preventDefault();
		if (!event.repeat) keys += 1;
		pressed.add(event.code);
		drawFor(event);
		apply(emulator.keydown({ ...fromKeyboardEvent(event), at: stamp(event.timeStamp) }));
		lowered.get(event.code)?.classList.remove('is-down');
		const key = keyOf(event.code);
		key?.classList.add('is-down');
		lowered.set(event.code, key);
	}

	function up(event) {
		if (!pressed.delete(event.code)) return;
		event.preventDefault();
		apply(emulator.keyup({ code: event.code, at: stamp(event.timeStamp) }));
		drawFor(event);
		lowered.get(event.code)?.classList.remove('is-down');
		lowered.delete(event.code);
	}

	/** A phone's keyboard, a paste or the reader's own edit: the text is the field's. */
	function edited() {
		text = { value: field.value, start: field.selectionStart, end: field.selectionEnd };
		emulator?.reset();
	}

	/** A key of the drawing, touched: for a visitor without a physical keyboard. */
	function touched(event) {
		const code = event.target.closest('[data-code]')?.dataset.code;
		if (!code || !emulator) return;
		event.preventDefault();
		const latch = LATCHES[code];
		if (latch) {
			latched[latch] = !latched[latch];
			draw(layerOf(latched.shift, latched.option));
			return;
		}
		const key = { code, key: '', repeat: false, caps: false, ctrl: false, alt: false, win: false };
		keys += 1;
		apply(emulator.keydown({ ...key, ...latched, at: stamp(performance.now()) }));
		apply(emulator.keyup({ code, at: stamp(performance.now()) }));
		latched.shift = latched.option = false;
		draw('base');
		const lowered = keyOf(code);
		lowered.classList.add('is-down');
		setTimeout(() => lowered.classList.remove('is-down'), DOWN_MS);
	}

	function clear() {
		text = { value: '', start: 0, end: 0 };
		field.value = '';
		keys = written = 0;
		said = '';
		emulator?.reset();
		field.focus();
	}

	onMount(() => {
		assemble().catch(fail);
		field.focus();
		board.addEventListener('pointerdown', touched);
		const timer = setInterval(
			() => emulator && apply(emulator.tick(stamp(performance.now()))),
			TICK_MS
		);
		return () => {
			clearInterval(timer);
			board.removeEventListener('pointerdown', touched);
		};
	});

	function fail(error) {
		said = words.failed;
		throw error;
	}
	const choose = () => assemble().catch(fail);
</script>

<fieldset class="controls" aria-label={words.options}>
	<label>
		{words.layout}
		<select bind:value={chosen} onchange={choose}>
			{#each LAYOUTS as { id, name } (id)}<option value={id}>{name}</option>{/each}
		</select>
	</label>
	{#each FEATURES as id (id)}
		<label
			><input type="checkbox" bind:checked={features[id]} onchange={choose} /> {words[id]}</label
		>
	{/each}
</fieldset>
<label class="field">
	{words.field}
	<textarea
		bind:this={field}
		rows="4"
		spellcheck="false"
		autocomplete="off"
		autocapitalize="off"
		aria-describedby="playground-leave"
		onkeydown={down}
		onkeyup={up}
		oninput={edited}
	></textarea>
</label>
<p id="playground-leave">{words.leave}</p>
<p class="figures">
	<strong>{keys}</strong>
	{words.keys} <strong>{written}</strong>
	{words.written}
	<button type="button" onclick={clear}>{words.clear}</button>
</p>
<p role="status">{said}</p>
