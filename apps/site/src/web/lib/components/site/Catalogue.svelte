<!-- apps/site/src/web/lib/components/site/Catalogue.svelte -->

<!--
A comparison read from the sourced catalogue: one table of features, then what
each entry does better than us, with the version read and its sources.
-->

<script>
	import Scroller from '#lib/components/site/Scroller.svelte';
	import { translator } from '#lib/i18n/index.js';

	/** @type {{label: string, features: string[], entries: object[], level?: 2|3}} */
	let { label, features, entries, level = 2 } = $props();
	const { t, locale } = translator();
	const dates = new Intl.DateTimeFormat(locale, { dateStyle: 'medium', timeZone: 'UTC' });
	const day = (iso) => dates.format(new Date(iso));
	const shown = (value) => {
		if (value === true) return t('compare.table.yes');
		if (value === false) return t('compare.table.no');
		return value;
	};
</script>

<section class="wrap">
	{#if features.length}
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
	{/if}

	<ul class="notes">
		{#each entries as entry (entry.id)}
			<li class="card" id={entry.id}>
				<svelte:element this={`h${level}`}>{entry.name}</svelte:element>
				<p class="facts">
					{entry.version
						? entry.released
							? t('compare.released', { version: entry.version, date: day(entry.released) })
							: entry.version
						: t('compare.undated')} · {entry.price ? `${entry.price} · ` : ''}{t(
						'compare.read_on',
						{
							date: day(entry.read)
						}
					)}
				</p>
				{#if entry.note}
					<p>{entry.note.summary}</p>
					<svelte:element this={`h${level + 1}`} class="side">{t('compare.better')}</svelte:element>
					<ul>
						{#each entry.note.better as line (line)}<li>{line}</li>{/each}
					</ul>
					<svelte:element this={`h${level + 1}`} class="side">{t('compare.differ')}</svelte:element>
					<ul>
						{#each entry.note.differ as line (line)}<li>{line}</li>{/each}
					</ul>
				{/if}
				<details>
					<summary>{t('compare.source')}</summary>
					<ul>
						{#each entry.sources as url (url)}<li><a href={url} rel="external">{url}</a></li>{/each}
					</ul>
				</details>
			</li>
		{/each}
	</ul>
</section>
