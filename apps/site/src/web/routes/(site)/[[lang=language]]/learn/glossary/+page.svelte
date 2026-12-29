<!-- apps/site/src/web/routes/(site)/[[lang=language]]/learn/glossary/+page.svelte -->

<script>
	import Opening from '#lib/components/site/Opening.svelte';
	import SubjectLinks from '#lib/components/site/SubjectLinks.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, link } = pageTranslator();
</script>

<svelte:head>{@html data.head}</svelte:head>

<Opening
	title={t('learn.glossary')}
	lead={t('learn.glossary_lead')}
	parent={{ route: ROUTES.learn, label: t('learn.name') }}
/>

<SubjectLinks subjects={data.groups} label={t('learn.glossary')} />

{#each data.groups as { id, pages } (id)}
	<section class="shelf wrap" id="category-{id}">
		<h2>{t(`learn.category.${id}`)}</h2>
		<dl>
			{#each pages as term (term.href)}
				<div id={term.href.split('/').at(-1)}>
					<dt><a class="title-link" {...link(term.href)}>{term.title}</a></dt>
					<dd>{term.summary}</dd>
				</div>
			{/each}
		</dl>
	</section>
{/each}

<style>
	@layer page {
		dl {
			display: grid;
			gap: 0 3rem;
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 24rem), 1fr));
		}

		dl div {
			border-block-start: var(--hairline) solid var(--line);
			padding-block: 1.125rem;
		}

		dt {
			font-size: 1.125rem;
			font-weight: 600;
		}

		dt a {
			color: var(--ink);
		}

		dt a:hover {
			color: var(--accent);
		}

		dd {
			color: var(--muted);
			margin: 0.25rem 0 0;
		}
	}
</style>
