<!-- apps/site/src/web/lib/components/site/PhonePictures.svelte -->

<!-- Real pictures of the phone keyboard, each with its caption. -->

<script>
	import ThemedPictures from '#lib/components/site/ThemedPictures.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{pictures: {scene: string, width: number, height: number}[], wide?: boolean}} */
	let { pictures, wide = false } = $props();
	const { t } = pageTranslator();
	const shown = $derived(
		pictures.map(({ scene, width, height }) => ({
			light: `img/phone/${scene}-light.png`,
			dark: `img/phone/${scene}-dark.png`,
			alt: t(`phone.pictures.${scene}.alt`),
			caption: t(`phone.pictures.${scene}.caption`),
			width,
			height
		}))
	);
</script>

<ThemedPictures pictures={shown} {wide} />
