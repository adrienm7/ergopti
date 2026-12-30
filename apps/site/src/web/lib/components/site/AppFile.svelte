<!-- apps/site/src/web/lib/components/site/AppFile.svelte -->

<!--
The button of the app's file on one system. js/downloads.js adds its size, and for a
file that not every release carries, where it is: in the stable release, else, on the development site alone, in the
newest prerelease. A phone's file has a second form, with the words of every language: its
link takes its place unseen, and shows once a release has it. Until it has answered, the button leads to the list of the releases,
which is right in every case. `stage` is the release stage of the app on the system.
-->

<script>
	import { page } from '$app/state';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { NEWEST_RELEASES_API } from '#lib/navigation.js';

	/** @type {{id: string, href: string, files: string[], optional?: boolean, stage?: string|null}} */
	let { id, href, files, optional = false, stage = null } = $props();
	const { t } = pageTranslator();
	/** `original` is the address of the site on a copy of it, such as the development site. */
	const releases = page.data.original ? NEWEST_RELEASES_API : undefined;
	/** The file with every language is named as the usual one, « -offline » before its extension. */
	const offline = $derived(files[0].replace(/\.\w+$/, '-offline$&'));
	const say = (what) => t(`app.download.${id}.${what}`, { stage: stage ? ` (${stage})` : '' });
</script>

{#if optional}
	<a
		class="button"
		{href}
		data-files={files.join(' ')}
		data-releases={releases}
		data-found={say('action')}
		data-missing={say('missing')}>{say('unknown')}</a
	>
	<a class="more" {href} data-pending data-files={offline} data-releases={releases}
		>{t('app.download.offline')}</a
	>
{:else}
	<a class="button" {href} data-files={files.join(' ')}>{say('action')}</a>
{/if}
