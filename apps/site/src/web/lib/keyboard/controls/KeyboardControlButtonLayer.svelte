<script>
	import * as stores_infos from '#lib/stores_infos.js';
	import { keyboardLabels } from '#lib/keyboard/keyboardLabels.js';
	import { layerChoices, loadKeyboardLocale } from '#lib/keyboard/siteKeyboard.js';
	import { onDestroy, onMount } from 'svelte';

	export let id;

	let layerValue;
	let availableLayers = [];
	let config;
	let models;
	let labels;

	// The choices come from the shown layout: its layers, its dead keys and,
	// with the plus variant, the navigation layer.
	function refresh() {
		if (!config || !models || !labels) return;
		const plus = config.plus === 'yes';
		const model = plus && models.plus ? models.plus : models.standard;
		layerValue = config.layer;
		availableLayers = layerChoices(model, plus, labels, config.layer);
	}

	const stopConfig = stores_infos[id].subscribe((current) => {
		config = current;
		refresh();
	});
	const stopModels = stores_infos.layoutModels.subscribe((value) => {
		models = value;
		refresh();
	});
	// The words load in the browser: the catalogue is a public file, not a module.
	onMount(() => {
		loadKeyboardLocale()
			.then((locale) => {
				labels = keyboardLabels(locale);
				refresh();
			})
			.catch((error) => {
				console.error('[KeyboardControlButtonLayer] The keyboard words did not load:', error);
			});
	});
	onDestroy(() => {
		stopConfig();
		stopModels();
	});

	function changeLayer(newLayer) {
		stores_infos[id].update((current) => ({
			...current,
			layer: newLayer
		}));
	}
</script>

<!-- The list shows its label, the start of its name: a name read by screen
     readers only left speech and sighted users without one (WCAG 3.3.2, 2.5.3). -->
<label class="keyboard-control-layer-label" for={'keyboard-layer-' + id}>Couche</label>
<div class="keyboard-control-layer">
	<select
		id={'keyboard-layer-' + id}
		bind:value={layerValue}
		onchange={() => changeLayer(layerValue)}
		aria-label="Couche affichée sur le clavier"
	>
		{#each availableLayers as [label, value]}
			<option {value}>{label}</option>
		{/each}
	</select>
</div>
