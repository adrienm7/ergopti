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

{#if data.sections.length > 1}
	<nav class="wrap parts" aria-label={t('expansion.family.sections')}>
		<ul>
			{#each data.sections as { id, label, entries } (id)}
				<li><a href="#{id}">{label}</a> <small>{number(entries.length)}</small></li>
			{/each}
		</ul>
	</nav>
{/if}

{#each data.sections as { id, label, entries } (id)}
	<section class="wrap part" {id}>
		<h2>{label}</h2>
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
	</section>
{/each}

<style>
	@layer page {
		.parts li {
			align-items: center;
			color: var(--muted);
			display: flex;
			gap: 0.75rem;
		}

		.parts a {
			align-items: center;
			display: inline-flex;
			min-block-size: var(--target);
		}

		/* A list of a thousand rows is laid out as the reader reaches it. */
		.part {
			contain-intrinsic-size: auto 40rem;
			content-visibility: auto;
			padding-block: 2rem;
		}

		h2 {
			font-size: var(--title-small);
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
