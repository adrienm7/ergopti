<!-- apps/site/src/web/routes/(site)/ergoptia/text-expansion/+page.svelte -->

<script>
	import { resolve } from '$app/paths';
	import AppPages from '#lib/components/site/AppPages.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import { translator } from '#lib/i18n/index.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, list } = translator();
	const HOW = ['correction', 'magic', 'preview'];
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle title={t('expansion.heading')} lead={t('expansion.lead', { count: data.count })} />
<AppPages />

<section class="band wrap">
	<h2>{t('expansion.families.title')}</h2>
	<p class="lead">{t('expansion.families.lead')}</p>
	<ul class="notes">
		{#each data.families as { id, lang, count, examples } (id)}
			<li class="card">
				<h3>{t(`expansion.families.${id}.name`)}</h3>
				<p>{t(`expansion.families.${id}.text`)}</p>
				<ul class="examples" {lang}>
					{#each examples as [typed, written] (typed)}
						<li><kbd>{typed}</kbd> <span aria-hidden="true">→</span> <samp>{written}</samp></li>
					{/each}
				</ul>
				<a
					class="more"
					href={resolve(`${ROUTES.expansion}/${id}`)}
					aria-label="{t('expansion.families.see', { count })}: {t(
						`expansion.families.${id}.name`
					)}">{t('expansion.families.see', { count })}</a
				>
			</li>
		{/each}
	</ul>
</section>

<section class="band alt">
	<div class="wrap">
		<h2>{t('expansion.how.title')}</h2>
		<ul class="features">
			{#each HOW as id (id)}
				<li>
					<h3>{t(`expansion.how.items.${id}.title`)}</h3>
					<p>{t(`expansion.how.items.${id}.text`)}</p>
				</li>
			{/each}
		</ul>
	</div>
</section>

<section class="band wrap own">
	<h2>{t('expansion.own.title')}</h2>
	<p class="lead">{t('expansion.own.lead')}</p>
	<ul>
		{#each list('expansion.own.steps') as step (step)}<li>{step}</li>{/each}
	</ul>
	<p>{t('expansion.own.note')}</p>
	<h2>{t('expansion.dictionary.title')}</h2>
	<p>{t('expansion.dictionary.text')}</p>
</section>

<style>
	@layer page {
		h2 {
			font-size: var(--title);
		}

		.lead {
			margin-block-start: 1rem;
			max-inline-size: 42rem;
		}

		.notes {
			padding-block-end: 0;
		}

		.examples {
			list-style: none;
			padding-inline-start: 0;
		}

		.examples kbd {
			font-family: var(--mono);
			font-weight: 600;
		}

		.examples samp {
			font-family: inherit;
		}

		.own ul {
			display: grid;
			gap: 0.75rem;
			list-style: disc;
			margin-block: 1.5rem;
			padding-inline-start: 1.25rem;
		}

		.own h2 ~ h2 {
			font-size: var(--title-small);
			margin-block: 3rem 0.75rem;
		}

		.own > :is(p, ul) {
			max-inline-size: 38rem;
		}
	}
</style>
