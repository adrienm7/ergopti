<!-- apps/site/src/web/lib/components/site/Downloads.svelte -->

<!--
The app's file for each system. js/downloads.js adds the size of each file, read
from the release itself, and sends macOS straight to its file.
-->

<script>
	import { asset } from '$app/paths';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { LATEST_RELEASE, RELEASE_API } from '#lib/navigation.js';

	/** @type {{systems: {id: string, app: string, files: string[], status: string|null, gaps: string[]}[]}} */
	let { systems } = $props();
	const { t, locale } = pageTranslator();
</script>

<svelte:head><script type="module" src={asset('js/downloads.js')}></script></svelte:head>

<ul class="platforms" data-release={RELEASE_API} data-locale={locale}>
	{#each systems as { id, app, files, status, gaps } (id)}
		<li class="card">
			<h3>
				{t(`platforms.${id}`)}
				{#if status}<span class="badge">{status}</span>{/if}
			</h3>
			<p>{t(`app.download.${id}.detail`)}</p>
			<a class="button" href={app} data-files={files.join(' ')}>{t(`app.download.${id}.action`)}</a>
			<p class="small">{t(`app.download.${id}.note`)}</p>
			{#if gaps.length}
				<details class="small">
					<summary>{t('app.download.gaps', { count: gaps.length })}</summary>
					<ul>
						{#each [...new Set(gaps)] as reason (reason)}<li>{reason}</li>{/each}
					</ul>
				</details>
			{/if}
		</li>
	{/each}
</ul>
<p class="next-page"><a class="more" href={LATEST_RELEASE}>{t('app.download.all')}</a></p>
