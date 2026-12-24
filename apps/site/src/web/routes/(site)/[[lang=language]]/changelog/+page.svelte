<!-- apps/site/src/web/routes/(site)/[[lang=language]]/changelog/+page.svelte -->

<script>
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';

	let { data } = $props();
	const { t, locale } = pageTranslator();
	const dates = new Intl.DateTimeFormat(locale, { dateStyle: 'long', timeZone: 'UTC' });
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle title={t('changelog.heading')} lead={t('changelog.lead')} />

<ol class="wrap releases">
	{#each data.releases as release (release.version)}
		<li id={release.anchor}>
			<h2>
				<a class="title-link" href="#{release.anchor}"
					>{t('changelog.release', { version: release.version })}</a
				>
			</h2>
			<time datetime={release.day}>{dates.format(new Date(release.day))}</time>
			<p>
				<a class="title-link" href={release.href}
					>{t('changelog.notes', { version: release.version })}</a
				>
				{#if release.prereleases}· {t('changelog.prereleases', { count: release.prereleases })}{/if}
			</p>
		</li>
	{/each}
</ol>

<style>
	@layer page {
		.releases {
			padding-block-end: var(--band);
		}

		li {
			align-items: baseline;
			border-block-start: var(--hairline) solid var(--line);
			display: grid;
			gap: 0.25rem 2rem;
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 14rem), 1fr));
			margin-inline: auto;
			max-inline-size: 48rem;
			padding-block: 1.25rem;
		}

		li:target {
			background: var(--tint);
		}

		h2 a {
			color: var(--ink);
			text-decoration: none;
		}

		h2 a:hover {
			text-decoration: underline;
		}

		time {
			color: var(--muted);
		}
	}
</style>
