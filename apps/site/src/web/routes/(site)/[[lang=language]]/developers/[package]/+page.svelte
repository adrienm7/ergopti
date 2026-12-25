<!-- apps/site/src/web/routes/(site)/[[lang=language]]/developers/[package]/+page.svelte -->

<script>
	import '#lib/design/reading.css';
	import LiveBoard from '#lib/components/site/LiveBoard.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	/** The language of the code's own comments and of the commits. */
	const CODE_LANGUAGE = 'en';
	const { t, link, language } = pageTranslator();
</script>

<svelte:head>{@html data.head}</svelte:head>

<article class="wrap reference" data-pagefind-filter="section:docs">
	<header>
		<p class="crumb"><a {...link(ROUTES.developers)}>{t('nav.developers')}</a></p>
		<h1>{data.name}</h1>
		<p class="lead">{data.description}</p>
		<p>
			{t('developers.package.install')} ·
			<a class="title-link" href={data.source}>{t('developers.package.source')}</a>
		</p>
	</header>

	{#if data.board}<LiveBoard {...data.board} />{/if}

	{#each data.sections as { heading, html } (heading)}
		<section>
			<h2>{heading}</h2>
			<div class="prose readme">{@html html}</div>
		</section>
	{/each}

	{#if data.items.length}
		<section>
			<h2>{t('developers.package.reference')}</h2>
			{#if language !== CODE_LANGUAGE}<p>{t('developers.package.from_code')}</p>{/if}
			{#each data.items as item, i (i)}
				<details name={item.name}>
					<summary><code>{item.signature ?? item.name}</code></summary>
					{#if item.description}<p lang={CODE_LANGUAGE}>{item.description}</p>{/if}
					{#if item.params?.length}
						<h3>{t('developers.package.params')}</h3>
						<dl>
							{#each item.params as param, j (j)}
								<dt>
									<code>{param.name}</code>
									{param.type ?? ''}{param.optional ? ` (${t('developers.package.optional')})` : ''}
								</dt>
								<dd lang={CODE_LANGUAGE}>{param.description ?? ''}</dd>
							{/each}
						</dl>
					{/if}
					{#if item.returns}
						<h3>{t('developers.package.returns')}</h3>
						<p lang={CODE_LANGUAGE}>
							<code>{item.returns.type ?? ''}</code>
							{item.returns.description ?? ''}
						</p>
					{/if}
					{#if item.throws?.length}
						<h3>{t('developers.package.throws')}</h3>
						<ul lang={CODE_LANGUAGE}>
							{#each item.throws as line, j (j)}<li>{line}</li>{/each}
						</ul>
					{/if}
					<p><a class="title-link" href={item.source}>{t('developers.package.source')}</a></p>
				</details>
			{/each}
		</section>
	{/if}

	{#if data.changes.length}
		<section>
			<h2>{t('developers.package.changelog')}</h2>
			{#if language !== CODE_LANGUAGE}<p>{t('developers.package.from_commits')}</p>{/if}
			{#each data.changes as { version, lines } (version)}
				<h3>{version}</h3>
				<ul class="changes" lang={CODE_LANGUAGE}>
					{#each lines as html, i (i)}<li>{@html html}</li>{/each}
				</ul>
			{/each}
		</section>
	{/if}
</article>

<style>
	@layer page {
		.reference {
			display: grid;
			gap: 3rem;
			/* A long line of code wraps in its box, it does not widen the page. */
			grid-template-columns: minmax(0, 1fr);
			padding-block: clamp(2.5rem, 1.5rem + 3vw, 4rem) var(--band);
		}

		/* One column of text, in the middle of a screen wider than it; the board is wider. */
		.reference > :global(:not(.live-board)) {
			inline-size: min(100%, 35.5rem);
			justify-self: center;
		}

		h1 {
			font-family: var(--mono);
			font-size: clamp(1.75rem, 1.2rem + 2.4vw, 3rem);
			letter-spacing: -0.03em;
			overflow-wrap: anywhere;
		}

		.lead {
			margin-block: 1rem;
		}

		h2 {
			font-size: 1.75rem;
			margin-block-end: 1rem;
		}

		h3 {
			font-size: 1.0625rem;
			letter-spacing: 0;
			margin-block: 1rem 0.375rem;
		}

		details {
			border-block-start: var(--hairline) solid var(--line);
		}

		summary {
			cursor: pointer;
			overflow-wrap: anywhere;
			padding-block: 0.75rem;
		}

		details[open] {
			padding-block-end: 1.25rem;
		}

		dd {
			color: var(--muted);
			margin: 0 0 0.5rem;
		}

		.changes {
			display: grid;
			gap: 0.625rem;
			list-style: disc;
			overflow-wrap: anywhere;
			padding-inline-start: 1.25rem;
		}
	}
</style>
