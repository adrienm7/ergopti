<!-- apps/site/src/web/routes/(site)/[[lang=language]]/developers/+page.svelte -->

<script>
	import sample from '../../../../content/samples/draw-layout.txt?raw';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { REPOSITORY, ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, link } = pageTranslator();
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle
	kicker={t('nav.developers')}
	title={t('developers.heading')}
	lead={t('developers.lead', { count: data.count })}
/>

<Section
	tone="alt"
	kicker={t('developers.start.kicker')}
	title={t('developers.start.title')}
	lead={t('developers.start.lead')}
>
	<figure class="night column">
		<figcaption>{t('developers.code_title')}</figcaption>
		<pre><code>{sample}</code></pre>
	</figure>
	<p class="next-page"><a class="more" href={REPOSITORY}>{t('community.github.source')}</a></p>
</Section>

{#each data.groups as { id, packages }, i (id)}
	<Section
		tone={i % 2 ? 'alt' : ''}
		kicker={t(`developers.groups.${id}.kicker`)}
		title={t(`developers.groups.${id}.title`)}
	>
		<ul class="bento">
			{#each packages as entry (entry.name)}
				<li class="card">
					<h3>
						<a class="title-link" {...link(`${ROUTES.developers}/${entry.name}`)}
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
	</Section>
{/each}

<style>
	@layer page {
		figure {
			border: var(--hairline) solid var(--line);
			border-radius: var(--radius);
			margin-block-start: var(--gap-large);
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

		.bento {
			display: grid;
			gap: var(--gap);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 20rem), 1fr));
			margin-block-start: var(--gap-large);
		}

		/* Four cards stand two by two: three abreast would leave one alone. */
		.bento:where(:has(> :nth-child(4):last-child)) {
			grid-template-columns: repeat(auto-fit, minmax(min(100%, max(20rem, 40%)), 1fr));
		}

		.bento li {
			display: flex;
			flex-direction: column;
			gap: 0.625rem;
			position: relative;
		}

		/* A group of one package gives its card the whole width: its lines stay short. */
		.bento p {
			max-inline-size: 34rem;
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
