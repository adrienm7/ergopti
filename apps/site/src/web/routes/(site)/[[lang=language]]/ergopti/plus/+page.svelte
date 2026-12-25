<!-- apps/site/src/web/routes/(site)/[[lang=language]]/ergopti/plus/+page.svelte -->

<script>
	import Board from '#lib/components/site/Board.svelte';
	import EntryFinder from '#lib/components/site/EntryFinder.svelte';
	import FoldedList from '#lib/components/site/FoldedList.svelte';
	import Opening from '#lib/components/site/Opening.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, link } = pageTranslator();
	const movement = ({ typed, written }) => ({ keys: [...typed].join(t('plus.then')), written });
</script>

<svelte:head>{@html data.head}</svelte:head>

<Opening
	title={t('plus.heading')}
	lead={t('plus.lead')}
	parent={{ route: ROUTES.layout, label: t('products.layout') }}
/>

{#each data.groups as { id, drawn, lang, examples }, i (id)}
	<Section
		{id}
		tone={i % 2 ? '' : 'alt'}
		kicker={t(`plus.groups.${id}.kicker`)}
		title={t(`plus.groups.${id}.title`)}
		lead={t(`plus.groups.${id}.lead`)}
	>
		<Board
			svg={drawn.svg}
			label={t('plus.board', movement(drawn))}
			caption={t(id === 'code' ? 'plus.caption_option' : 'plus.caption', movement(drawn))}
		/>
		<table class="examples">
			<caption class="spoken">{t('plus.examples')}</caption>
			<thead>
				<tr>
					<th scope="col">{t('expansion.family.typed')}</th>
					<th scope="col">{t('expansion.family.written')}</th>
				</tr>
			</thead>
			<tbody {lang}>
				{#each examples as { before, typed, after, word } (typed)}
					<tr>
						<td>{before}<mark>{typed}</mark>{after}</td>
						<td>{word}</td>
					</tr>
				{/each}
			</tbody>
		</table>
	</Section>
{/each}

<Section
	id="lists"
	kicker={t('plus.lists.kicker')}
	title={t('plus.lists.title')}
	lead={t('plus.lists.lead')}
>
	<p class="next-page">
		<a class="more" {...link(ROUTES.expansion)}>{t('plus.lists.link')}</a>
	</p>
</Section>

<EntryFinder words="plus.find" />

{#each data.groups as { id, entries } (id)}
	<FoldedList id="list-{id}" label={t(`plus.groups.${id}.kicker`)} count={entries.length}>
		{#snippet head()}
			<th scope="col">{t('expansion.family.typed')}</th>
			<th scope="col">{t('expansion.family.written')}</th>
		{/snippet}
		{#each entries as [typed, written] (typed)}
			<tr>
				<td><code>{typed}</code></td>
				<td>{written}</td>
			</tr>
		{/each}
	</FoldedList>
{/each}

<style>
	@layer page {
		.examples {
			border-collapse: collapse;
			font-size: 1.1875rem;
			margin: 2.5rem auto 0;
			max-inline-size: 100%;
			overflow-wrap: anywhere;
		}

		.examples th {
			color: var(--muted);
			font-size: var(--text-small);
			font-weight: 500;
		}

		.examples :is(th, td) {
			border-block-end: var(--hairline) solid var(--line);
			padding: 0.625rem clamp(0.5rem, 6vw, 2.5rem);
			text-align: start;
		}

		.examples td:last-child {
			font-weight: 600;
		}

		mark {
			background: none;
			color: var(--accent);
			font-weight: 600;
			text-decoration: underline;
			text-underline-offset: 0.25em;
		}
	}
</style>
