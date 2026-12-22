<!-- apps/site/src/web/routes/(site)/ergoptia/text-expansion/[family]/+page.svelte -->

<script>
	import Opening from '#lib/components/site/Opening.svelte';
	import { translator } from '#lib/i18n/index.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, number } = translator();
</script>

<svelte:head>{@html data.head}</svelte:head>

<Opening
	title={data.name}
	lead={t('expansion.family.lead', {
		text: t(`expansion.families.${data.id}.text`),
		count: data.count
	})}
	parent={{ route: ROUTES.expansion, label: t('expansion.name') }}
/>

<!-- Folded, a list of a thousand rows costs no layout; a family of one part shows it at once. -->
<div class="wrap parts">
	{#each data.sections as { id, label, entries } (id)}
		<details class="part" open={data.sections.length === 1}>
			<summary>
				<h2 {id}>{label}</h2>
				<small>{number(entries.length)}</small>
			</summary>
			<table class="matrix">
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
</div>

<style>
	@layer page {
		.parts {
			padding-block-end: var(--band);
		}

		.part {
			border-block-start: var(--hairline) solid var(--line);
		}

		summary {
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

		.matrix {
			max-inline-size: 44rem;
			table-layout: fixed;
		}

		.matrix td {
			overflow-wrap: anywhere;
			padding-block: 0.375rem;
			white-space: pre-wrap;
		}
	}
</style>
