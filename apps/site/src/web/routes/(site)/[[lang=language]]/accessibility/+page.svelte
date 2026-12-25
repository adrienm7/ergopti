<!-- apps/site/src/web/routes/(site)/[[lang=language]]/accessibility/+page.svelte -->

<script>
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { REPOSITORY } from '#lib/navigation.js';

	let { data } = $props();
	const { t, list } = pageTranslator();
	const SECTIONS = ['status', 'site', 'checks', 'gaps'];
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle title={t('accessibility.heading')} lead={t('accessibility.lead')} />

<div class="wrap statement">
	{#each SECTIONS as id (id)}
		<section>
			<h2>{t(`accessibility.${id}.title`)}</h2>
			{#each list(`accessibility.${id}.text`) as line (line)}<p>{line}</p>{/each}
		</section>
	{/each}
	<section>
		<h2>{t('accessibility.report')}</h2>
		<p>{t('accessibility.report_text')}</p>
		<a class="button" href="{REPOSITORY}/issues/new/choose">{t('accessibility.report_link')}</a>
	</section>
</div>

<style>
	@layer page {
		.statement {
			display: grid;
			gap: 2.5rem;
			grid-template-columns: minmax(0, auto);
			justify-content: center;
			padding-block-end: var(--band);
		}

		section {
			display: grid;
			gap: 0.75rem;
			grid-template-columns: minmax(0, 1fr);
			justify-items: start;
			max-inline-size: 38rem;
		}

		/* A word longer than the column breaks instead of widening it. */
		p {
			max-inline-size: 100%;
		}

		h2 {
			font-size: var(--title-small);
		}
	}
</style>
