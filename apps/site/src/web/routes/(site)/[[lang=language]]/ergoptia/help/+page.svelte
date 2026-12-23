<!-- apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/help/+page.svelte -->

<!-- An address that names a question reaches its answer, which opens it. -->

<script>
	import AppPages from '#lib/components/site/AppPages.svelte';
	import Community from '#lib/components/site/Community.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';

	let { data } = $props();
	const { t, link } = pageTranslator();
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle kicker={t('products.app')} title={t('help.heading')} lead={t('help.lead')} />
<AppPages />

<div class="wrap questions">
	{#each data.questions as { id, question, answer, more }, i (id)}
		<details class="fold column" open={i === 0}>
			<summary><h2>{question}</h2></summary>
			<div {id}>
				<p>{answer}</p>
				{#if more}<a class="more" {...link(more.route)}>{more.label}</a>{/if}
			</div>
		</details>
	{/each}
</div>

<Community />

<style>
	@layer page {
		.questions {
			padding-block: 2.5rem var(--band);
		}

		h2 {
			font-size: 1.25rem;
		}

		.fold > div {
			color: var(--muted);
			max-inline-size: 38rem;
			padding-block-end: 1.25rem;
		}
	}
</style>
