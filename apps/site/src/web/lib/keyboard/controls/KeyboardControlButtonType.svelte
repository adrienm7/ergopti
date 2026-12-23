<script>
	import { SITE_GEOMETRY } from '#lib/keyboard/siteGeometry.js';
	import * as stores_infos from '#lib/stores_infos.js';

	export let id;

	let typeValue;

	stores_infos[id].subscribe((config) => {
		typeValue = config.type;
	});

	function toggleType() {
		const newType = typeValue === SITE_GEOMETRY ? 'ergodox' : SITE_GEOMETRY;

		stores_infos[id].update((current) => ({
			...current,
			type: newType
		}));
	}
</script>

<div class="keyboard-control-type">
	<button onclick={toggleType}>
		{#if typeValue === 'ergodox'}
			<span class="ergodox-text-gradient">Ergodox</span> ➜&nbsp;ISO
		{:else}
			ISO&nbsp;➜ <span class="ergodox-text-gradient">Ergodox</span>
		{/if}
	</button>
</div>
