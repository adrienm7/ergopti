<!-- apps/site/src/web/lib/components/site/ToolFamily.svelte -->

<!--
A family of tools: which one for which use, who has what, then the strengths
and the weaknesses of each, ours included.
-->

<script>
	import CompareNav from '#lib/components/site/CompareNav.svelte';
	import FeatureTable from '#lib/components/site/FeatureTable.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import ToolCard from '#lib/components/site/ToolCard.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{id: string, features: string[], tools: object[], more: {href: string, words: string}[]}} */
	let { id, features, tools, more } = $props();
	const { t, link } = pageTranslator();
	const ours = $derived(tools.find((tool) => tool.ours));
	const others = $derived(tools.filter((tool) => !tool.ours));
</script>

<PageTitle
	kicker={t('compare.subnav.label')}
	title={t(`compare.${id}.heading`)}
	lead={t(`compare.${id}.lead`)}
/>
<CompareNav />

<Section
	kicker={t('compare.family.choose.kicker')}
	title={t('compare.family.choose.title')}
	lead={t('compare.family.choose.lead')}
>
	<ul class="choices">
		{#each tools as tool (tool.id)}
			<li>
				<a class="title-link" href="#{tool.id}">{tool.name}</a>
				<p>{tool.best}</p>
			</li>
		{/each}
	</ul>
</Section>

<Section
	tone="alt"
	kicker={t('compare.table.kicker')}
	title={t('compare.table.title')}
	lead={t('compare.family.table_lead')}
>
	<FeatureTable label={t(`compare.subnav.${id}`)} {features} {ours} entries={others} />
</Section>

<Section
	kicker={t('compare.family.each.kicker')}
	title={t('compare.family.each.title')}
	lead={t('compare.family.each.lead')}
>
	<ul class="notes">
		{#each tools as tool (tool.id)}<ToolCard {tool} />{/each}
	</ul>
	<ul class="links">
		{#each more as { href, words } (href)}
			<li><a class="more" {...link(href)}>{words}</a></li>
		{/each}
	</ul>
</Section>

<style>
	@layer components {
		.choices {
			display: grid;
			gap: 0.25rem var(--gap-large);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 26rem), 1fr));
			margin-block-start: var(--gap);
		}

		.choices li {
			border-block-start: var(--hairline) solid var(--line);
			padding-block: 0.5rem 0.75rem;
		}

		.choices a {
			font-weight: 650;
		}

		.choices p {
			/* A line or two in a narrow column: justified, its words would drift apart. */
			text-align: start;
		}

		.links {
			display: grid;
			gap: 0.5rem;
			margin-block-start: var(--gap-large);
		}
	}
</style>
