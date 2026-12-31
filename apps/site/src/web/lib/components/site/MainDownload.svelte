<!-- apps/site/src/web/lib/components/site/MainDownload.svelte -->

<!--
The download made for the visitor's system. The page holds every answer and the
stylesheet shows one (js/earlyPreferences.js names the system before the first
paint): nothing moves, and without a script the first answer leads to them all.
-->

<script>
	import { pageTranslator } from '#lib/i18n/page.js';
	import { DOWNLOAD_PAGES, ROUTES } from '#lib/navigation.js';

	/**
	 * The address of the file a visitor on Windows takes at once. On the download page, `address`
	 * is its own: no answer leads back to it, and a phone without the app sends it to a computer. `stage` is what
	 * follows the name of Android.
	 * @type {{windows: string, stage: string, address?: string}}
	 */
	let { windows, stage, address } = $props();
	const { t, link } = pageTranslator();
	const ANSWERS = [
		...(address ? [] : [{ id: 'any', attributes: link(ROUTES.download) }]),
		{ id: 'windows', attributes: { href: windows } },
		{ id: 'macos', attributes: link(DOWNLOAD_PAGES.macos) },
		{ id: 'linux', attributes: link(DOWNLOAD_PAGES.linux) },
		{ id: 'arm', attributes: link(DOWNLOAD_PAGES.linux) },
		{ id: 'android', attributes: link(DOWNLOAD_PAGES.android) },
		{ id: 'ios', attributes: link(DOWNLOAD_PAGES.ios) },
		...(address ? [] : [{ id: 'phone', attributes: link(ROUTES.download) }])
	];
	const mail = () =>
		`mailto:?subject=${encodeURIComponent(t('products.app'))}&body=${encodeURIComponent(address)}`;
</script>

{#each ANSWERS as { id, attributes } (id)}
	<a class="button" data-for={id} {...attributes}>{t(`download.main.${id}`, { stage })}</a>
{/each}
{#if address}
	<a class="button" data-for="phone" href={mail()}>{t('download.main.send')}</a>
{/if}
