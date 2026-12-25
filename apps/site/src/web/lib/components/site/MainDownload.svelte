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
	 * is its own: no answer leads back to it, and an iPhone sends it to a computer. `status` is the
	 * maturity of the Android app.
	 * @type {{windows: string, status: string, address?: string}}
	 */
	let { windows, status, address } = $props();
	const { t, link } = pageTranslator();
	const ANSWERS = [
		...(address ? [] : [{ id: 'any', attributes: link(ROUTES.download) }]),
		{ id: 'windows', attributes: { href: windows } },
		{ id: 'macos', attributes: link(DOWNLOAD_PAGES.macos) },
		{ id: 'linux', attributes: link(DOWNLOAD_PAGES.linux) },
		{ id: 'arm', attributes: link(DOWNLOAD_PAGES.linux) },
		{ id: 'android', attributes: link(DOWNLOAD_PAGES.android) },
		...(address ? [] : [{ id: 'phone', attributes: link(ROUTES.download) }])
	];
	const mail = () =>
		`mailto:?subject=${encodeURIComponent(t('products.app'))}&body=${encodeURIComponent(address)}`;
</script>

{#each ANSWERS as { id, attributes } (id)}
	<a class="button" data-for={id} {...attributes}>{t(`download.main.${id}`, { status })}</a>
{/each}
{#if address}
	<a class="button" data-for="phone" href={mail()}>{t('download.main.send')}</a>
{/if}
