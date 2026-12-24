<!-- apps/site/src/web/routes/(site)/[[lang=language]]/compare/[pair]/+page.svelte -->

<!-- Two layouts side by side: the short answer first, then each use, the figures and the sources. -->

<script>
	import { resolve } from '$app/paths';
	import Board from '#lib/components/site/Board.svelte';
	import CompareNav from '#lib/components/site/CompareNav.svelte';
	import FingerLoads from '#lib/components/site/FingerLoads.svelte';
	import MarkedList from '#lib/components/site/MarkedList.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import PairTable from '#lib/components/site/PairTable.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, date, link, language } = pageTranslator();
	const words = $derived(data.words);
	const names = $derived(data.layouts.map(({ name }) => name));
	const kicker = (section) => t(`compare.pair.kickers.${section}`);
	const inWords = (id) => t(`compare.pair.languages.${id}`);
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle kicker={t('compare.subnav.label')} title={words.heading} lead={words.lead} />
<CompareNav />

<Section kicker={kicker('choose')} title={words.choose.title} lead={words.choose.lead}>
	<ul class="notes">
		{#each data.layouts as { slug, name } (slug)}
			<li class="card">
				<h3>{t('compare.pair.choose', { name })}</h3>
				<MarkedList items={words.choose.items[slug]} good />
			</li>
		{/each}
	</ul>
	<h3 class="part">{t('compare.pair.facts.title')}</h3>
	<PairTable
		caption={t('compare.pair.facts.caption')}
		corner={t('compare.pair.facts.fact')}
		columns={names}
		rows={data.facts}
		worded
	/>
	<p class="column small ours">
		{t(data.layouts.some(({ ours }) => ours) ? 'compare.pair.ours' : 'compare.pair.neither')}
	</p>
</Section>

<Section tone="alt" kicker={kicker('uses')} title={words.uses.title} lead={words.uses.lead}>
	<ul class="uses">
		{#each Object.entries(words.uses.items) as [id, { verdict, text }] (id)}
			<li>
				<h3>{t(`compare.pair.uses.${id}`)}</h3>
				<strong>{verdict}</strong>
				<p>{text}</p>
			</li>
		{/each}
	</ul>
</Section>

<Section kicker={kicker('sides')} title={words.sides.title} lead={words.sides.lead}>
	<ul class="notes">
		{#each data.layouts as { slug, name } (slug)}
			<li class="card">
				<h3>{name}</h3>
				{#each Object.entries(words.sides.items[slug]) as [side, items] (side)}
					<h4 class="side" class:good={side === 'strong'}>{t(`compare.pair.${side}`)}</h4>
					<MarkedList {items} good={side === 'strong'} />
				{/each}
			</li>
		{/each}
	</ul>
</Section>

<Section tone="alt" kicker={kicker('boards')} title={words.boards.title} lead={words.boards.lead}>
	<ul class="boards">
		{#each data.layouts as { slug, name, credit, author, homepage, about, ours, svg } (slug)}
			<li>
				<h3>{name}</h3>
				<Board
					{svg}
					label={t('compare.pair.drawing', { name })}
					caption={t('compare.pair.credit', { credit, author })}
				/>
				{#if ours}
					<a class="more" {...link(ROUTES.layout)}>{t('compare.pair.page', { name })}</a>
				{:else if homepage}
					<a class="more" href={homepage} rel="external">{t('compare.pair.site', { name })}</a>
				{:else}
					<a class="more" href={about} rel="external">{t('compare.pair.about', { name })}</a>
				{/if}
			</li>
		{/each}
	</ul>
	<p class="column">{words.boards.note}</p>
</Section>

<Section kicker={kicker('figures')} title={words.figures.title} lead={words.figures.lead}>
	<p class="near">{t('compare.pair.near', { gap: data.near })}</p>
	<h3 class="part">{t('compare.pair.marks.title')}</h3>
	<ul class="marks">
		{#each data.texts as { language: id, rows } (id)}
			<li>
				<PairTable
					caption="{t('compare.pair.marks.caption')} ({inWords(id)})"
					corner="{t('compare.pair.marks.text')} ({inWords(id)})"
					columns={names}
					rows={rows.map((row) => ({ ...row, name: t(`compare.pair.texts.${row.id}`) }))}
				/>
			</li>
		{/each}
	</ul>
	<h3 class="part">{t('compare.pair.measures.title')}</h3>
	<PairTable
		caption={t('compare.pair.measures.caption')}
		corner={t('compare.pair.measures.measure')}
		columns={data.languages.flatMap((id) =>
			names.map((layout) => t('compare.pair.measures.column', { layout, language: inWords(id) }))
		)}
		rows={data.measures.map((row) => ({ ...row, note: t(`compare.pair.measures.${row.id}`) }))}
	/>
	<FingerLoads {names} {...data.fingers} note={t('compare.pair.fingers')} even />
	<p class="column limits">{t('compare.pair.limits')}</p>
	<ul class="actions">
		<li><a class="button" href={resolve(data.lab)}>{t('compare.pair.lab')}</a></li>
		<li><a class="more" {...link(ROUTES.scoring)}>{t('compare.pair.scoring')}</a></li>
	</ul>
</Section>

<Section tone="alt" kicker={kicker('story')} title={words.story.title}>
	<article class="column prose">
		{#each words.story.text as paragraph (paragraph)}<p>{paragraph}</p>{/each}
	</article>
</Section>

<Section kicker={kicker('questions')} title={words.questions.title}>
	<ul class="column questions">
		{#each words.questions.items as { question, answer } (question)}
			<li>
				<h3>{question}</h3>
				<p>{answer}</p>
			</li>
		{/each}
	</ul>
</Section>

<Section tone="alt" kicker={kicker('sources')} title={words.sources.title}>
	<ul class="column sources">
		{#each data.sources as { title, url, language: written, read } (url)}
			<li>
				<a href={url} rel="external" lang={written === language ? undefined : written}>{title}</a>,
				{t('compare.pair.read_on', { date: date(read) })}
			</li>
		{/each}
	</ul>
	<h3 class="column">{t('compare.pair.texts_used')}</h3>
	<ul class="column sources">
		{#each data.texts as { language: id, rows } (id)}
			{#each rows as row (row.id)}
				<li>
					<a href={row.url} rel="external">{t(`compare.pair.texts.${row.id}`)} ({inWords(id)})</a>, {row.licence}
				</li>
			{/each}
		{/each}
	</ul>
	<p class="next-page">
		<a class="more" {...link(ROUTES.compare)}>{t('compare.pair.all')}</a>
	</p>
</Section>

<style>
	@layer page {
		.side {
			color: var(--bad);
		}

		.side.good {
			color: var(--good);
		}

		.sources {
			display: grid;
			gap: 0.625rem;
			list-style: disc;
			padding-inline-start: 1.125rem;
		}

		/* At most eighty characters a line (WCAG 1.4.8), smaller text included. */
		.column {
			max-inline-size: 38rem;
		}

		.column.ours {
			margin-block-start: 2rem;
			max-inline-size: 33rem;
			text-align: center;
		}

		.uses {
			display: grid;
			gap: 2.5rem var(--gap-large);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 26rem), 1fr));
			margin-block-start: var(--gap-large);
		}

		.uses strong {
			color: var(--accent);
			display: block;
			margin-block: 0.25rem 0.625rem;
		}

		/* One above the other: the same key is at the same place. */
		.boards {
			display: grid;
			gap: var(--gap-large);
			margin: var(--gap-large) auto;
			max-inline-size: 48rem;
		}

		.part {
			margin-block-start: var(--gap-large);
			text-align: center;
		}

		.marks {
			display: grid;
			gap: 0 var(--gap-large);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 26rem), 1fr));
		}

		.boards li {
			min-inline-size: 0;
			text-align: center;
		}

		.boards h3 {
			margin-block-end: 1rem;
		}

		.near {
			color: var(--muted);
			margin-block-start: 1rem;
			text-align: center;
		}

		/* Short lines: justified, they open wide gaps between the words. */
		.uses p,
		.questions p,
		.prose p,
		.sources li,
		.column {
			text-align: start;
		}

		/* As the titles of the hands further down. */
		.side {
			font-size: 1.0625rem;
		}

		/* A frame inside the key, whatever its colour. */
		:global(.same-key .keyviz-cap) {
			stroke: var(--ink);
			stroke-width: 0.1875rem;
		}

		.limits,
		.actions {
			margin-block-start: 2.5rem;
		}

		.actions {
			text-align: center;
		}

		.prose {
			display: grid;
			gap: 1.25rem;
			margin-block-start: 2rem;
		}

		.questions {
			display: grid;
			gap: 2.5rem;
			margin-block-start: 2.5rem;
		}

		.questions h3 {
			font-size: 1.25rem;
			margin-block-end: 0.5rem;
		}

		.marks > li {
			min-inline-size: 0;
		}

		.sources {
			margin-block: 2rem 2.5rem;
			overflow-wrap: anywhere;
		}
	}
</style>
