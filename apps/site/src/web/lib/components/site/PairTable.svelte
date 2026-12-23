<!-- apps/site/src/web/lib/components/site/PairTable.svelte -->

<!-- Values of two layouts, row by row: the better one is in bold. -->

<script>
	import Scroller from './Scroller.svelte';

	/**
	 * @type {{caption: string, corner: string, columns: string[],
	 *   rows: {id: string, name: string, note?: string, cells: {slug: string, value: string, best: boolean}[]}[]}}
	 */
	let { caption, corner, columns, rows } = $props();
</script>

<Scroller label={caption}>
	<table class="matrix">
		<thead>
			<tr>
				<th scope="col">{corner}</th>
				{#each columns as column (column)}<th scope="col">{column}</th>{/each}
			</tr>
		</thead>
		<tbody>
			{#each rows as { id, name, note, cells } (id)}
				<tr>
					<th scope="row">
						{name}
						{#if note}<small>{note}</small>{/if}
					</th>
					{#each cells as { slug, value, best } (slug)}
						<td
							>{#if best}<strong>{value}</strong>{:else}{value}{/if}</td
						>
					{/each}
				</tr>
			{/each}
		</tbody>
	</table>
</Scroller>

<style>
	@layer components {
		small {
			color: var(--muted);
			display: block;
			font-weight: 400;
			min-inline-size: 8.5rem;
		}

		td {
			font-variant-numeric: tabular-nums;
			white-space: nowrap;
		}
	}
</style>
