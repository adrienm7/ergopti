<!-- apps/site/src/web/lib/keyboard/SiteKeyboard.svelte -->

<!--
One keyboard drawing of the site: the layout the header chose, read from its
.keylayout, drawn by @ergopti/keyviz with the options of this drawing's store
(stores_infos.js) through the site's customization (siteKeyboard.js). The
drawing is mounted once, updated on every store change and destroyed with the
component. The store owns the layer the board shows: a click on the board
changes the store, which redraws the board and the controls alike. The board
has the classic look of Ergopti's first site; the high contrast setting of the
accessibility menu (data-a11y-contrast on the root) draws it in keyviz's
contrast look instead, and the drawing follows that setting as it changes.
-->
<script>
	import '@ergopti/keyviz/keyviz.css';
	import '#lib/keyboard/siteKeyboard.css';
	import { mountKeyviz } from '@ergopti/keyviz';
	import { onMount } from 'svelte';
	import * as stores_infos from '#lib/stores_infos.js';
	import {
		KEYCAP_LAYER,
		NAV_LAYER,
		characterName,
		keyboardLabels,
		keyboardLook,
		keyboardOptions,
		loadKeyboardLocale,
		loadNavOverlay,
		registerKeyboard,
		storeLayer,
		storeLayerState,
		unregisterKeyboard
	} from '#lib/keyboard/siteKeyboard.js';

	/** The store of this drawing, by name. */
	export let id;
	/** Only the keys of these hands, for a page about one hand. */
	export let hands = undefined;
	/** Only these keys (geometry ids), for a page about a few keys. */
	export let only = undefined;
	/** The board's own layer and keyboard selectors, for a drawing without the site's controls. */
	export let selectors = false;
	/** The SVG and PNG download buttons above the board, shown unless a page turns them off. */
	export let downloads = true;

	let host;
	let root;

	onMount(() => {
		const config = stores_infos[id];
		if (!config) throw new Error(`No keyboard store named ${id}`);
		let controller = null;
		let models = null;
		let current = null;
		let nav = null;
		let labels = null;
		let alive = true;

		// The board asks for a layer state (a click on a modifier or a dead key,
		// Escape, its selector); the store holds it, so the site's controls follow.
		const onLayerState = (next) =>
			config.update((value) => ({ ...value, layer: storeLayer(next) }));
		const onGeometry = (type) => config.update((value) => ({ ...value, type }));

		function draw() {
			if (!models || !current || !labels) return;
			if (current.layer === NAV_LAYER && !nav) {
				loadNavOverlay()
					.then((overlay) => {
						nav = overlay;
						if (alive) draw();
					})
					.catch((error) => {
						console.error('[SiteKeyboard] The navigation layer did not load:', error);
					});
				return;
			}
			// A dead key of the previous layout is not one of this layout's: the
			// drawing goes back to its keycap view.
			const shown = current.plus === 'yes' && models.plus ? models.plus : models.standard;
			const { deadKey } = storeLayerState(current.layer);
			if (deadKey !== null && !Object.hasOwn(shown.deadKeys, deadKey)) {
				config.update((value) => ({ ...value, layer: KEYCAP_LAYER }));
				return;
			}
			const extra = { ...(hands ? { hands } : {}), ...(only ? { only } : {}) };
			const { model, geometry, options, colors, layerState, overlays, colorLegend } =
				keyboardOptions(models, current, nav, labels, extra);
			root.dataset.colors = colors;
			const look = keyboardLook(document.documentElement);
			const drawing = { model, geometry, layerState, overlays, colorLegend, look };
			if (controller) controller.update({ ...drawing, options: { ...resetOptions, ...options } });
			else {
				controller = mountKeyviz(host, {
					...drawing,
					options,
					onLayerState,
					onGeometry,
					characterName,
					exports: downloads,
					controls: selectors ? { layers: true, geometries: ['iso', 'ergodox'] } : {}
				});
				registerKeyboard(id, controller);
			}
		}

		loadKeyboardLocale()
			.then((locale) => {
				labels = keyboardLabels(locale);
				if (alive) draw();
			})
			.catch((error) => {
				console.error('[SiteKeyboard] The keyboard words did not load:', error);
			});
		const stopModels = stores_infos.layoutModels.subscribe((value) => {
			models = value ?? null;
			draw();
		});
		const stopConfig = config.subscribe((value) => {
			current = value;
			draw();
		});
		// The accessibility menu changes the root's data-a11y-contrast at once.
		const contrastWatch = new MutationObserver(draw);
		contrastWatch.observe(document.documentElement, {
			attributes: true,
			attributeFilter: ['data-a11y-contrast']
		});
		return () => {
			alive = false;
			contrastWatch.disconnect();
			stopModels();
			stopConfig();
			if (controller) {
				unregisterKeyboard(id);
				controller.destroy();
			}
		};
	});

	// Options one view sets and the next must not inherit (controller.update merges).
	const resetOptions = {
		slots: undefined,
		single: undefined,
		keycap: undefined,
		deadKey: null,
		overlay: undefined,
		remap: undefined
	};
</script>

<div class="site-keyboard" id={'keyboard_' + id} data-theme="dark" bind:this={root}>
	<div bind:this={host}></div>
</div>
