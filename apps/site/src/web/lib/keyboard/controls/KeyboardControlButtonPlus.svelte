<script>
	import { get } from 'svelte/store';
	import * as stores_infos from '#lib/stores_infos.js';
	import {
		HOTSTRING_LAYERS,
		KEYCAP_LAYER,
		NAV_LAYER,
		keptLayer,
		shownModel
	} from '#lib/keyboard/siteKeyboard.js';

	export let id;

	let plusValue;
	let layerValue;

	stores_infos[id].subscribe((config) => {
		plusValue = config.plus;
		layerValue = config.layer;
	});

	// The layer stays unless the other variant cannot show it: a dead key only
	// one variant has, or the navigation and hotstring layers, Ergopti+'s own.
	function togglePlus() {
		const newPlus = plusValue === 'yes' ? 'no' : 'yes';
		const models = get(stores_infos.layoutModels);
		const newLayer = models
			? keptLayer(
					shownModel(models, { plus: newPlus }),
					newPlus === 'yes' && models.plus !== null,
					layerValue
				)
			: newPlus === 'no' && (layerValue === NAV_LAYER || HOTSTRING_LAYERS.includes(layerValue))
				? KEYCAP_LAYER
				: layerValue;

		stores_infos[id].update((current) => ({
			...current,
			plus: newPlus,
			layer: newLayer
		}));
	}
</script>

<div class="keyboard-control-plus">
	<button onclick={togglePlus}>
		{#if plusValue === 'yes'}
			<strong>Plus</strong>&nbsp;➜ Standard
		{:else}
			Standard ➜&nbsp;<strong style="padding:0; margin:0">Plus</strong>
		{/if}
	</button>
</div>
