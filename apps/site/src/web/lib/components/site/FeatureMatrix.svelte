<!-- apps/site/src/web/lib/components/site/FeatureMatrix.svelte -->

<!--
The features of one category against the systems. Each row is a block (the name, the
sentence, then a line per system) until the columns fit the size of the text, so nothing
scrolls sideways.
-->

<script>
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{id: string, name: string, features: object[], systems: {id: string, name: string}[]}} */
	let { id, name, features, systems } = $props();
	const { t, link, number } = pageTranslator();
</script>

<details class="wrap part" open>
	<summary>
		<h2 {id}>{name}</h2>
		<small>{number(features.length)}</small>
	</summary>
	<section class="matrix-frame" aria-labelledby={id}>
		<table>
			<caption class="spoken">{name}</caption>
			<thead>
				<tr>
					<th scope="col">{t('features.columns.feature')}</th>
					<th scope="col">{t('features.columns.does')}</th>
					{#each systems as system (system.id)}
						<th scope="col">{system.name}</th>
					{/each}
				</tr>
			</thead>
			<tbody>
				{#each features as feature (feature.id)}
					<tr id={feature.id} data-find={feature.find}>
						<th scope="row"><a {...link(feature.route)}>{feature.name}</a></th>
						<td>{feature.summary}</td>
						{#each feature.states as { system, has, word }, i (system)}
							<td class={['state', { has }]} data-system={systems[i].name}>{word}</td>
						{/each}
					</tr>
				{/each}
			</tbody>
		</table>
	</section>
</details>

<style>
	@layer components {
		.part {
			margin-block-end: 1rem;
		}

		summary {
			border-block-start: var(--hairline) solid var(--line);
			cursor: pointer;
			line-height: 1.25;
			min-block-size: var(--target);
			padding-block: 1rem;
			padding-inline-start: 1.125rem;
			text-indent: -1.125rem;
		}

		h2 {
			display: inline;
			font-size: var(--title-small);
			margin-inline-end: 0.5rem;
		}

		small {
			color: var(--muted);
			font-size: var(--text-small);
		}

		table {
			border-collapse: collapse;
			inline-size: 100%;
		}

		table,
		tbody,
		tr,
		tbody th,
		td {
			display: block;
		}

		thead {
			display: none;
		}

		tbody tr {
			border-block-start: var(--hairline) solid var(--line);
			padding-block: 1rem;
		}

		th {
			font-weight: 600;
			text-align: start;
		}

		th a {
			align-content: center;
			display: inline-block;
			min-block-size: var(--target);
			/* In the largest text, a long word breaks instead of leaving the window. */
			overflow-wrap: anywhere;
		}

		td {
			margin-block-start: 0.25rem;
		}

		.state {
			color: var(--muted);
			display: flex;
			flex-wrap: wrap;
			font-size: var(--text-small);
			gap: 0 1rem;
		}

		.state::before {
			color: var(--ink);
			content: attr(data-system);
			font-weight: 400;
			inline-size: 6rem;
		}

		.has {
			color: var(--good);
			font-weight: 600;
		}

		/* The width that counts is the one left for the text, at its size. */
		.matrix-frame {
			container-type: inline-size;
		}

		@container (min-width: 60rem) {
			table {
				display: table;
			}

			thead {
				display: table-header-group;
			}

			tbody {
				display: table-row-group;
			}

			tr {
				display: table-row;
			}

			thead th,
			tbody th,
			td,
			.state {
				display: table-cell;
				padding-block: 0.875rem;
				padding-inline-end: 1rem;
				vertical-align: top;
			}

			thead th {
				color: var(--muted);
				font-size: var(--text-small);
			}

			thead th:first-child {
				inline-size: 15rem;
			}

			thead th:nth-child(n + 3) {
				inline-size: 6.5rem;
			}

			.state::before {
				content: none;
			}
		}
	}
</style>
