<!-- apps/site/src/web/lib/components/site/Catalogue.svelte -->

<!--
Entries of the sourced catalogue: what each does better than us, then, on
request, how we differ, with the version read and its sources.
-->

<script>
	import { pageTranslator } from '#lib/i18n/page.js';
	import MarkedList from './MarkedList.svelte';

	/** @type {{entries: object[]}} */
	let { entries } = $props();
	// Those we have something to say about come first.
	const ordered = [...entries].sort((a, b) => Boolean(b.note) - Boolean(a.note));
	const { t, locale } = pageTranslator();
	const dates = new Intl.DateTimeFormat(locale, { dateStyle: 'medium', timeZone: 'UTC' });
	const day = (iso) => dates.format(new Date(iso));

	/** The version read, its date, its price and the day we read it. */
	function facts({ version, released, price, read }) {
		const dated = released ? t('compare.released', { version, date: day(released) }) : version;
		return [
			version ? dated : t('compare.undated'),
			price,
			t('compare.read_on', { date: day(read) })
		]
			.filter(Boolean)
			.join(' · ');
	}
</script>

<ul class="notes">
	{#each ordered as entry (entry.id)}
		<li class="card" id={entry.id}>
			<h3>{entry.name}</h3>
			{#if entry.note}
				{#if entry.note.summary}<p>{entry.note.summary}</p>{/if}
				{#if entry.note.better.length}
					<h4 class="side good">{t('compare.better')}</h4>
					<MarkedList items={entry.note.better} good />
				{/if}
			{/if}
			<details>
				<summary>{t(entry.note ? 'compare.details' : 'compare.source')}</summary>
				{#if entry.note}
					{#if entry.note.differ.length}
						<h4 class="side">{t('compare.differ')}</h4>
						<ul>
							{#each entry.note.differ as line (line)}<li>{line}</li>{/each}
						</ul>
					{/if}
					<h4 class="side">{t('compare.source')}</h4>
				{/if}
				{#if entry.answers.length > 0}
					<ul>
						{#each entry.answers as { id, support, source } (id)}
							<li>
								<a href={source} rel="external"
									>{t('compare.answer', {
										feature: t(`compare.features.${id}`),
										answer: t(`compare.table.${support}`)
									})}</a
								>
							</li>
						{/each}
					</ul>
				{/if}
				<ul>
					{#each entry.sources as url (url)}<li><a href={url} rel="external">{url}</a></li>{/each}
				</ul>
			</details>
			<p class="facts">{facts(entry)}</p>
		</li>
	{/each}
</ul>
