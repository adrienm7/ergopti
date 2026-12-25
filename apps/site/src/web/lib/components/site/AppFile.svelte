<!-- apps/site/src/web/lib/components/site/AppFile.svelte -->

<!--
The button of the app's file on one system. js/downloads.js adds its size, and for a
file that not every release carries, whether it is there: until it has answered,
the button leads to the list of the published files, which is right in both cases.
-->

<script>
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{id: string, href: string, files: string[], optional?: boolean}} */
	let { id, href, files, optional = false } = $props();
	const { t } = pageTranslator();
	const say = (what) => t(`app.download.${id}.${what}`);
</script>

{#if optional}
	<a
		class="button"
		{href}
		data-files={files.join(' ')}
		data-found={say('action')}
		data-missing={say('missing')}>{say('unknown')}</a
	>
{:else}
	<a class="button" {href} data-files={files.join(' ')}>{say('action')}</a>
{/if}
