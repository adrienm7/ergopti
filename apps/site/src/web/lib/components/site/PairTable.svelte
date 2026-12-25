<!-- apps/site/src/web/lib/components/site/PairTable.svelte -->

<!-- Values of two layouts, row by row: the better one is in bold and green, with a tick
     against a cross where the other lacks it. -->

<script>
	import Scroller from './Scroller.svelte';
	import Verdict from './Verdict.svelte';

	/**
	 * @type {{caption: string, corner: string, columns: string[], worded?: boolean,
	 *   rows: {id: string, name: string, note?: string, cells: {slug: string, value: string, best: boolean, good?: boolean}[]}[]}}
	 */
	let { caption, corner, columns, rows, worded = false } = $props();
</script>

<Scroller label={caption}>
	<table class="matrix" class:worded>
		<thead>
			<tr>
				<th scope="col">{corner}</th>
				{#each columns as column (column)}<th class:layout-name={!worded} scope="col">{column}</th
					>{/each}
			</tr>
		</thead>
		<tbody>
			{#each rows as { id, name, note, cells } (id)}
				<tr>
					<th scope="row">
						{name}
						{#if note}<small>{note}</small>{/if}
					</th>
					{#each cells as { slug, value, best, good } (slug)}
						<td class:amount={!worded}
							>{#if good !== undefined}<Verdict {good} />
							{/if}{#if best}<strong>{value}</strong>{:else}{value}{/if}</td
						>
					{/each}
				</tr>
			{/each}
		</tbody>
	</table>
</Scroller>

<style>
	@layer components {
		/* Over figures, and as narrow as a layout's name: a phone shows both layouts at once. */
		.layout-name {
			text-align: end;
		}

		th.layout-name {
			padding-inline: 1rem 0;
		}

		small {
			color: var(--muted);
			display: block;
			font-weight: 400;
			min-inline-size: 8.5rem;
		}

		td strong {
			color: var(--good);
		}

		td {
			white-space: nowrap;
		}

		td :global(svg) {
			margin-inline-end: 0.375rem;
		}

		/* Cells of words fold, so that a phone shows both layouts at once. */
		.worded td {
			white-space: normal;
		}
	}
</style>
