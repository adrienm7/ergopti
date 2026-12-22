<!-- apps/site/src/web/routes/(site)/ergoptia/text-expansion/[family]/+page.svelte -->

<script>
	import { asset } from '$app/paths';
	import EntryFinder from '#lib/components/site/EntryFinder.svelte';
	import Opening from '#lib/components/site/Opening.svelte';
	import { translator } from '#lib/i18n/index.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, number } = translator();
</script>

<svelte:head>
	{@html data.head}
	<script type="module" src={asset('js/find.js')}></script>
</svelte:head>

<Opening
	title={data.name}
	lead={t('expansion.family.lead', {
		text: t(`expansion.families.${data.id}.text`),
		count: data.count
	})}
	parent={{ route: ROUTES.expansion, label: t('expansion.name') }}
/>

<EntryFinder lang={data.lang} />

<!-- Folded, a list of a thousand rows costs no layout; a family of one part shows it at once. -->
{#each data.sections as { id, label, entries } (id)}
	<details class="wrap part" open={data.sections.length === 1}>
		<summary>
			<h2 {id}>{label}</h2>
			<small>{number(entries.length)}</small>
		</summary>
		<table class="matrix entries">
			<caption class="spoken">{label}</caption>
			<thead>
				<tr>
					<th scope="col">{t('expansion.family.typed')}</th>
					<th scope="col">{t('expansion.family.written')}</th>
				</tr>
			</thead>
			<tbody lang={data.lang}>
				{#each entries as [typed, written] (typed)}
					<tr>
						<td><code>{typed}</code></td>
						<td>{written}</td>
					</tr>
				{/each}
			</tbody>
		</table>
	</details>
{/each}

<style>
	@layer page {
		.part:last-of-type {
			margin-block-end: var(--band);
		}

		summary {
			border-block-start: var(--hairline) solid var(--line);
			cursor: pointer;
			min-block-size: var(--target);
			padding-block: 1rem;
		}

		h2 {
			display: inline;
			font-size: var(--title-small);
		}

		small {
			color: var(--muted);
			font-size: var(--text-small);
			margin-inline-start: 0.5rem;
		}
	}
</style>
