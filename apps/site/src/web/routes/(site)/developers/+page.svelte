<!-- apps/site/src/web/routes/(site)/developers/+page.svelte -->

<script>
	import sample from '../../../content/samples/draw-layout.txt?raw';
	import { resolve } from '$app/paths';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import { translator } from '#lib/i18n/index.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t } = translator();
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle title={t('developers.heading')} lead={t('developers.lead', { count: data.count })} />
<p class="wrap">{t('developers.pending')}</p>

<section class="wrap">
	<figure class="night">
		<figcaption>{t('developers.code_title')}</figcaption>
		<pre><code>{sample}</code></pre>
	</figure>
</section>

{#each data.groups as { id, packages } (id)}
	<section class="wrap group">
		<h2>{t(`developers.groups.${id}`)}</h2>
		<ul class="bento">
			{#each packages as entry (entry.name)}
				<li class="card">
					<h3>
						<a class="title-link" href={resolve(`${ROUTES.developers}/${entry.name}`)}
							>{entry.package_name}</a
						>
					</h3>
					<p>{entry.description}</p>
					<p class="count">
						{entry.items ? t('developers.api', { count: entry.items }) : t('developers.no_api')}
					</p>
				</li>
			{/each}
		</ul>
	</section>
{/each}

<style>
	@layer page {
		figure {
			border: var(--hairline) solid var(--line);
			border-radius: var(--radius);
			margin-block-start: 2rem;
			max-inline-size: 42rem;
			overflow: hidden;
		}

		figcaption {
			border-block-end: var(--hairline) solid var(--line);
			color: var(--muted);
			font-size: var(--text-small);
			padding: 0.75rem 1.5rem;
		}

		pre {
			line-height: 1.7;
			overflow-wrap: anywhere;
			padding: 1.5rem;
			white-space: pre-wrap;
		}

		.group {
			padding-block: 2.5rem 0;
		}

		h2 {
			font-size: var(--title-small);
			margin-block-end: 1rem;
		}

		.bento {
			display: grid;
			gap: var(--gap);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 20rem), 1fr));
		}

		.bento li {
			display: flex;
			flex-direction: column;
			gap: 0.625rem;
			position: relative;
		}

		h3 {
			font-family: var(--mono);
			font-size: 1.125rem;
			font-weight: 600;
			letter-spacing: 0;
			overflow-wrap: anywhere;
		}

		.count {
			font-size: var(--text-small);
			margin-block-start: auto;
		}
	}
</style>
