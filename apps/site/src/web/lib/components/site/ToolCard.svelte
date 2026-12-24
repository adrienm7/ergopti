<!-- apps/site/src/web/lib/components/site/ToolCard.svelte -->

<!-- One tool of a family: what it does, its strengths, its weaknesses, then its facts and sources. -->

<script>
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{tool: object}} */
	let { tool } = $props();
	const { t, link, locale } = pageTranslator();
	const written = (options) => new Intl.DateTimeFormat(locale, { ...options, timeZone: 'UTC' });
	const day = (iso) => written({ dateStyle: 'medium' }).format(new Date(iso));

	/** The last change, to the month its source gives, or the year alone. */
	function changed({ when }) {
		const month = when.includes('-') ? { month: 'long' } : {};
		return t('compare.family.changed', {
			date: written({ year: 'numeric', ...month }).format(new Date(when))
		});
	}

	/** Where it runs, its license, its price, its last change and the day we read them. */
	function facts({ systems, licence, price, activity, read }) {
		return [
			systems.join(', '),
			licence && t(`compare.family.licences.${licence.replaceAll('-', '_')}`),
			price,
			activity && changed(activity),
			read && t('compare.read_on', { date: day(activity?.checked ?? read) })
		]
			.filter(Boolean)
			.join(' · ');
	}
</script>

<li class="card" id={tool.id}>
	<h3>
		{#if tool.url}<a class="title-link" href={tool.url} rel="external">{tool.name}</a>{:else}<a
				class="title-link"
				{...link(tool.route)}>{tool.name}</a
			>{/if}
	</h3>
	{#if tool.ours}<p class="small">{t('compare.family.ours')}</p>{/if}
	<p>{tool.description}</p>
	<h4 class="side">{t('compare.family.strengths')}</h4>
	<ul>
		{#each tool.strengths as line (line)}<li>{line}</li>{/each}
	</ul>
	<h4 class="side">{t('compare.family.weaknesses')}</h4>
	<ul>
		{#each tool.weaknesses as line (line)}<li>{line}</li>{/each}
	</ul>
	{#if tool.move}
		<p><a class="title-link" {...link(tool.move.href)}>{tool.move.title}</a></p>
	{/if}
	{#if tool.sources}
		<details>
			<summary>{t('compare.source')}</summary>
			<ul>
				{#each tool.sources as url (url)}<li><a href={url} rel="external">{url}</a></li>{/each}
			</ul>
		</details>
	{/if}
	<p class="facts">{facts(tool)}</p>
</li>
