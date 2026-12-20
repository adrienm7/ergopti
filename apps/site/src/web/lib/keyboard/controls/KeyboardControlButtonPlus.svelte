<script>
	import * as stores_infos from '#lib/stores_infos.js';
	import { KEYCAP_LAYER, NAV_LAYER } from '#lib/keyboard/siteKeyboard.js';

	export let id;

	let plusValue;
	let layerValue;

	stores_infos[id].subscribe((config) => {
		plusValue = config.plus;
		layerValue = config.layer;
	});

	function togglePlus() {
		let newPlus;
		let newLayer = layerValue;

		if (plusValue === 'yes') {
			newPlus = 'no';

			// The navigation layer is Ergopti+'s own.
			if (layerValue === NAV_LAYER) {
				newLayer = KEYCAP_LAYER;
			}
		} else {
			newPlus = 'yes';
		}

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
