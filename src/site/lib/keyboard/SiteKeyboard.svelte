<!-- src/site/lib/keyboard/SiteKeyboard.svelte -->

<!--
One keyboard drawing of the site: the layout the header chose, read from its
.keylayout, drawn by @ergopti/keyviz with the options of this drawing's store
(stores_infos.js) through the site's customization (siteKeyboard.js). The
drawing is mounted once, updated on every store change and destroyed with the
component.
-->
<script>
	import '@ergopti/keyviz/keyviz.css';
	import '#lib/keyboard/siteKeyboard.css';
	import { mountKeyviz } from '@ergopti/keyviz';
	import { onMount } from 'svelte';
	import * as stores_infos from '#lib/stores_infos.js';
	import {
		DEAD_LAYER_PREFIX,
		KEYCAP_LAYER,
		NAV_LAYER,
		keyboardOptions,
		loadNavOverlay,
		registerKeyboard,
		unregisterKeyboard
	} from '#lib/keyboard/siteKeyboard.js';

	/** The store of this drawing, by name. */
	export let id;
	/** Only the keys of these hands, for a page about one hand. */
	export let hands = undefined;
	/** Only these keys (geometry ids), for a page about a few keys. */
	export let only = undefined;

	let host;
	let root;

	onMount(() => {
		const config = stores_infos[id];
		if (!config) throw new Error(`No keyboard store named ${id}`);
		let controller = null;
		let models = null;
		let current = null;
		let nav = null;
		let alive = true;

		function draw() {
			if (!models || !current) return;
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
			if (current.layer.startsWith(DEAD_LAYER_PREFIX)) {
				const state = current.layer.slice(DEAD_LAYER_PREFIX.length);
				if (!Object.hasOwn(shown.deadKeys, state)) {
					config.update((value) => ({ ...value, layer: KEYCAP_LAYER }));
					return;
				}
			}
			const extra = { ...(hands ? { hands } : {}), ...(only ? { only } : {}) };
			const { model, geometry, options, colors } = keyboardOptions(models, current, nav, extra);
			root.dataset.colors = colors;
			if (controller)
				controller.update({ model, geometry, options: { ...resetOptions, ...options } });
			else {
				controller = mountKeyviz(host, { model, geometry, options });
				registerKeyboard(id, controller);
			}
		}

		const stopModels = stores_infos.layoutModels.subscribe((value) => {
			models = value ?? null;
			draw();
		});
		const stopConfig = config.subscribe((value) => {
			current = value;
			draw();
		});
		return () => {
			alive = false;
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
