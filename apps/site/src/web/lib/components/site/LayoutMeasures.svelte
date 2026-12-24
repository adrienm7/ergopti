<!-- apps/site/src/web/lib/components/site/LayoutMeasures.svelte -->

<!-- What our analyzer measures on a layout, beside the usual one, at the end of its page's text. -->

<script>
	import Scroller from '#lib/components/site/Scroller.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	/** @type {{tables: object[]}} */
	let { tables } = $props();
	const { t, number, locale, link } = pageTranslator();
	const languages = new Intl.DisplayNames(locale, { type: 'language' });
</script>

{#snippet value({ value: figure, digits, best })}
	{@const text = number(figure, { minimumFractionDigits: digits })}
	{#if best}<strong>{text}</strong>{:else}{text}{/if}
{/snippet}

<h2 id="measures">{t('learn.layouts.measures.title')}</h2>
<p>
	{t('learn.layouts.measures.lead')}
	<a {...link(ROUTES.scoring)}>{t('compare.layouts.how')}</a>
</p>
{#each tables as { language, layouts, score, measures } (language)}
	{@const caption = t('learn.layouts.measures.on', { language: languages.of(language) })}
	<Scroller label={caption}>
		<table>
			<caption>{caption}</caption>
			<thead>
				<tr>
					<th scope="col">{t('learn.layouts.measures.name')}</th>
					{#each layouts as layout (layout)}<th scope="col">{layout}</th>{/each}
				</tr>
			</thead>
			<tbody>
				<tr>
					<th scope="row">{t('compare.layouts.score')}</th>
					{#each score as cell, i (i)}<td>{@render value(cell)}</td>{/each}
				</tr>
				{#each measures as { id, name, unit, cells } (id)}
					<tr>
						<th scope="row">{name} ({unit})</th>
						{#each cells as cell, i (i)}<td>{@render value(cell)}</td>{/each}
					</tr>
				{/each}
			</tbody>
		</table>
	</Scroller>
{/each}

<style>
	@layer components {
		caption {
			font-weight: 650;
			padding-block-end: 0.5rem;
			text-align: start;
		}

		td {
			font-variant-numeric: tabular-nums;
		}
	}
</style>
