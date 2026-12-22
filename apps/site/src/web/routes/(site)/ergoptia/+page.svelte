<!-- apps/site/src/web/routes/(site)/ergoptia/+page.svelte -->

<script>
	import Keys from '#lib/components/site/Keys.svelte';
	import { translator } from '#lib/i18n/index.js';
	import { LATEST_RELEASE } from '#lib/navigation.js';

	let { data } = $props();
	const { t, list } = translator();
	const SECTIONS = ['expansion', 'features', 'taphold', 'privacy'];
	const FEATURES = ['hotstrings', 'autocorrect', 'taphold', 'ai', 'gestures', 'metrics'];
	const TAP_HOLDS = ['caps', 'alt'];
</script>

<svelte:head>{@html data.head}</svelte:head>

<nav class="local" aria-label={t('app.subnav.label')}>
	<div class="wrap">
		<strong>{t('products.app')}</strong>
		<ul>
			{#each SECTIONS as id (id)}
				<li><a href="#{id}">{t(`app.subnav.${id}`)}</a></li>
			{/each}
		</ul>
		<a class="button" href="#download">{t('app.subnav.download')}</a>
	</div>
</nav>

<div class="hero wrap">
	<h1>{t('products.app')}</h1>
	<p class="tag">{t('app.hero.tag')}</p>
	<p class="lead">{t('app.hero.lead')}</p>
	<div class="actions">
		<a class="button" href="#download">{t('app.hero.download')}</a>
		<a class="more" href="#expansion">{t('app.hero.more')}</a>
	</div>
</div>

<section class="band alt" id="expansion">
	<div class="wrap">
		<div class="intro">
			<h2>{t('app.expansion.title')}</h2>
			<p class="lead">{t('app.expansion.lead')}</p>
		</div>
		<ul class="expansions">
			{#each data.expansions as { keys, output } (output)}
				<li>
					<Keys {keys} />
					<span class="arrow"
						><span aria-hidden="true">→</span><span class="spoken"
							>{t('app.expansion.becomes')}</span
						></span
					>
					<samp>{output}</samp>
				</li>
			{/each}
		</ul>
		<p class="note">{t('app.expansion.note', { count: data.hotstrings })}</p>
	</div>
</section>

<section class="band" id="features">
	<div class="wrap">
		<h2 class="wide">{t('app.features.title')}</h2>
		<ul class="features">
			{#each FEATURES as id (id)}
				<li>
					<h3>{t(`app.features.${id}.title`)}</h3>
					<p>{t(`app.features.${id}.text`, { count: data.actions })}</p>
				</li>
			{/each}
		</ul>
	</div>
</section>

<section class="band alt" id="taphold">
	<div class="wrap">
		<div class="intro">
			<h2>{t('app.taphold.title')}</h2>
			<p class="lead">{t('app.taphold.lead', { ms: data.threshold })}</p>
		</div>
		<ul class="tapholds">
			{#each TAP_HOLDS as id (id)}
				<li class="card">
					<h3><kbd class="cap big">{t(`app.taphold.${id}`)}</kbd></h3>
					<dl>
						<div>
							<dt>{t('app.taphold.tap')}</dt>
							<dd>{t(`app.taphold.${id}_tap`)}</dd>
						</div>
						<div class="held">
							<dt>{t('app.taphold.hold')}</dt>
							<dd>{t(`app.taphold.${id}_hold`)}</dd>
						</div>
					</dl>
				</li>
			{/each}
		</ul>
		<p class="note">{t('app.taphold.mac')}</p>
	</div>
</section>

<section class="band night" id="privacy">
	<div class="wrap privacy">
		<div>
			<h2>{t('app.privacy.title')}</h2>
			<p class="lead">{t('app.privacy.lead')}</p>
		</div>
		<ul class="none">
			{#each list('app.privacy.none') as item (item)}<li>{item}</li>{/each}
		</ul>
		<div class="online">
			<h3>{t('app.privacy.online_title')}</h3>
			<ul>
				{#each list('app.privacy.online') as item (item)}<li>{item}</li>{/each}
			</ul>
		</div>
	</div>
</section>

<section class="band alt" id="download">
	<div class="wrap">
		<div class="intro">
			<h2>{t('app.download.title')}</h2>
			<p class="lead">{t('app.download.lead')}</p>
		</div>
		<ul class="platforms">
			{#each data.platforms as { id, href, status, gaps } (id)}
				<li class="card">
					<h3>
						{t(`platforms.${id}`)}
						{#if status}<span class="badge">{status}</span>{/if}
					</h3>
					<p>{t(`app.download.${id}.detail`)}</p>
					<a class="button" {href}>{t(`app.download.${id}.action`)}</a>
					<p class="small">{t(`app.download.${id}.note`)}</p>
					{#if status}
						<details>
							<summary>{t('app.download.gaps', { count: gaps.length })}</summary>
							<ul>
								{#each [...new Set(gaps)] as reason (reason)}<li>{reason}</li>{/each}
							</ul>
						</details>
					{/if}
				</li>
			{/each}
		</ul>
		<p class="note"><a class="more" href={LATEST_RELEASE}>{t('app.download.all')}</a></p>
	</div>
</section>

<style>
	@layer page {
		.local {
			background: var(--bg);
			border-block-end: var(--hairline) solid var(--line);
			font-size: var(--text-small);
		}

		.local .wrap {
			align-items: center;
			display: flex;
			flex-wrap: wrap;
			gap: 0 1.25rem;
			padding-block: 0.375rem;
		}

		.local strong {
			font-family: var(--display);
			font-size: 1.375rem;
			letter-spacing: -0.02em;
			margin-inline-end: auto;
		}

		.local ul {
			display: none;
		}

		.local a:not(.button) {
			align-items: center;
			color: var(--muted);
			display: flex;
			min-block-size: var(--target);
			padding-inline: 0.625rem;
			text-decoration: none;
		}

		.local a:not(.button):hover {
			color: var(--ink);
		}

		.local .button {
			min-block-size: var(--target);
			padding-inline: 1.25rem;
		}

		@media (min-width: 52rem) {
			.local ul {
				display: flex;
			}
		}

		/* Sticky only where it leaves the text most of the height: not when zoomed. */
		@media (min-width: 52rem) and (min-height: 38rem) {
			.local {
				inset-block-start: 0;
				position: sticky;
				z-index: 2;
			}
		}

		.hero {
			padding-block: clamp(3.5rem, 2rem + 5vw, 6.5rem) var(--band);
			text-align: center;
		}

		.hero h1 {
			font-size: var(--title-hero);
			letter-spacing: -0.035em;
			line-height: 1;
		}

		.tag {
			color: var(--accent);
			font-family: var(--display);
			font-size: clamp(1.5rem, 1.1rem + 1.8vw, 2.5rem);
			font-weight: 650;
			letter-spacing: -0.02em;
			line-height: 1.2;
			margin-block-start: 0.75rem;
		}

		.hero .lead {
			margin: 1.25rem auto 2rem;
			max-inline-size: 40rem;
		}

		.expansions {
			display: grid;
			gap: 0.75rem;
			margin: var(--gap-large) auto 0;
			max-inline-size: 42rem;
		}

		.expansions li {
			align-items: center;
			background: var(--raised);
			border: var(--hairline) solid var(--line);
			border-radius: var(--radius);
			display: grid;
			gap: 0.5rem clamp(0.625rem, 3vw, 1.25rem);
			grid-template-columns: minmax(0, 1.35fr) auto minmax(0, 1fr);
			padding: 1rem clamp(1rem, 4vw, 1.5rem);
		}

		.expansions samp {
			font-family: inherit;
			font-size: 1.1875rem;
			font-weight: 600;
		}

		.arrow {
			color: var(--accent);
			font-size: 1.25rem;
			position: relative;
		}

		.spoken {
			block-size: 0.0625rem;
			clip-path: inset(50%);
			inline-size: 0.0625rem;
			overflow: hidden;
			position: absolute;
			white-space: nowrap;
		}

		.note {
			color: var(--muted);
			margin: 1.75rem auto 0;
			max-inline-size: 42rem;
			text-align: center;
		}

		.wide {
			font-size: var(--title);
			max-inline-size: 46rem;
		}

		.features {
			display: grid;
			gap: 3rem 3.5rem;
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 18rem), 1fr));
			margin-block-start: var(--gap-large);
		}

		.features h3 {
			font-size: var(--title-small);
		}

		.features p {
			color: var(--muted);
			margin-block-start: 0.625rem;
		}

		.tapholds {
			display: grid;
			gap: var(--gap);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 24rem), 1fr));
			margin-block-start: var(--gap-large);
		}

		.big {
			font-size: 1.1875rem;
			justify-items: start;
			letter-spacing: 0;
			min-block-size: 4rem;
			min-inline-size: 8.5rem;
			padding: 0.875rem 1rem;
			place-items: end start;
		}

		.tapholds dl {
			display: grid;
			gap: 0.75rem;
			margin-block-start: 1.5rem;
		}

		.tapholds dl div {
			align-items: baseline;
			display: grid;
			gap: 0.25rem 1rem;
			grid-template-columns: 4rem 1fr;
		}

		.tapholds dt {
			color: var(--muted);
			font-size: var(--text-small);
		}

		.tapholds dd {
			border-inline-start: 0.1875rem solid var(--edge);
			font-size: 1.1875rem;
			font-weight: 600;
			margin: 0;
			padding-inline-start: 0.875rem;
		}

		.tapholds .held dd {
			border-color: var(--accent);
		}

		.privacy {
			display: grid;
			gap: var(--gap-large);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 24rem), 1fr));
		}

		.privacy h2 {
			font-size: var(--title);
		}

		.privacy .lead {
			margin-block-start: 1rem;
		}

		.none li {
			border-block-end: var(--hairline) solid var(--line);
			font-family: var(--display);
			font-size: clamp(1.5rem, 1.2rem + 1vw, 2.125rem);
			font-weight: 650;
			letter-spacing: -0.02em;
			padding-block: 0.75rem;
		}

		.online {
			grid-column: 1 / -1;
		}

		.online h3 {
			font-size: var(--title-small);
		}

		.online ul {
			color: var(--muted);
			display: grid;
			gap: 0.75rem 3rem;
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 24rem), 1fr));
			margin-block-start: 1rem;
		}

		.platforms {
			display: grid;
			gap: var(--gap);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 18rem), 1fr));
			margin-block-start: var(--gap-large);
		}

		.platforms > li {
			display: flex;
			flex-direction: column;
			gap: 0.875rem;
		}

		.platforms h3 {
			align-items: center;
			display: flex;
			flex-wrap: wrap;
			gap: 0.625rem;
		}

		.small,
		.platforms details {
			color: var(--muted);
			font-size: var(--text-small);
		}

		.platforms summary {
			cursor: pointer;
			padding-block: 0.625rem;
		}

		.platforms details li {
			padding-block: 0.375rem;
		}
	}
</style>
