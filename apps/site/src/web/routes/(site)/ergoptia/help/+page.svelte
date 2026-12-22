<!-- apps/site/src/web/routes/(site)/ergoptia/help/+page.svelte -->

<script>
	import { resolve } from '$app/paths';
	import AppPages from '#lib/components/site/AppPages.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import { translator } from '#lib/i18n/index.js';
	import { REPOSITORY } from '#lib/navigation.js';

	let { data } = $props();
	const { t } = translator();
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle title={t('help.heading')} lead={t('help.lead')} />
<AppPages />

<div class="wrap questions">
	{#each data.questions as { id, question, answer, more } (id)}
		<section {id}>
			<h2>{question}</h2>
			<p>{answer}</p>
			{#if more}<a class="more" href={resolve(more.route)}>{more.label}</a>{/if}
		</section>
	{/each}
	<a class="button" href="{REPOSITORY}/issues/new/choose">{t('help.more')}</a>
</div>

<style>
	@layer page {
		.questions {
			padding-block: 1rem var(--band);
		}

		section {
			border-block-end: var(--hairline) solid var(--line);
			max-inline-size: 42rem;
			padding-block: 1.75rem;
		}

		h2 {
			font-size: var(--title-small);
		}

		p {
			color: var(--muted);
			margin-block-start: 0.625rem;
			max-inline-size: 38rem;
		}

		.button {
			margin-block-start: 2.5rem;
		}
	}
</style>
