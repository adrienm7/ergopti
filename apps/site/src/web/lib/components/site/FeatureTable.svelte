<!-- apps/site/src/web/lib/components/site/FeatureTable.svelte -->

<!-- What each entry of the sourced catalogue has, as one table. -->

<script>
	import Scroller from '#lib/components/site/Scroller.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{label: string, features: string[], entries: object[]}} */
	let { label, features, entries } = $props();
	const { t } = pageTranslator();
	const shown = (value) => {
		if (value === true) return t('compare.table.yes');
		if (value === false) return t('compare.table.no');
		return value;
	};
</script>

<Scroller {label}>
	<table class="matrix">
		<thead>
			<tr>
				<th scope="col">{t('compare.table.name')}</th>
				<th scope="col">{t('compare.table.systems')}</th>
				{#each features as id (id)}<th scope="col">{t(`compare.features.${id}`)}</th>{/each}
			</tr>
		</thead>
		<tbody>
			{#each entries as entry (entry.id)}
				<tr>
					<th scope="row"><a class="title-link" href="#{entry.id}">{entry.name}</a></th>
					<td>{entry.systems.join(', ')}</td>
					{#each features as id (id)}
						<td class:yes={entry.features[id] === true}>
							{#if entry.features[id] === null}
								<abbr title={t('compare.table.unknown')}>–</abbr>
							{:else}{shown(entry.features[id])}{/if}
						</td>
					{/each}
				</tr>
			{/each}
		</tbody>
	</table>
</Scroller>
