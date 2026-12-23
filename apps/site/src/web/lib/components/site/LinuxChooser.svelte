<!-- apps/site/src/web/lib/components/site/LinuxChooser.svelte -->

<!--
How to install the app on Linux: every way, with the distributions it is for.
js/distribution.js offers the one question, « Which distribution? »; its answer
leaves the right way alone on the page. Without a script they are all there.
-->

<script>
	import { asset } from '$app/paths';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { RELEASE_API } from '#lib/navigation.js';

	/** @type {{methods: {id: string, names: string[], href: string|null, command: string|null, answers: string[], distributions: {id: string, name: string}[]}[], style: string, find: string}} */
	let { methods, style, find } = $props();
	const { t, locale } = pageTranslator();
</script>

<svelte:head>
	{@html style}
	<script type="module" src={asset('js/downloads.js')}></script>
	<script type="module" src={asset('js/distribution.js')}></script>
</svelte:head>

<p class="note arm" data-for="arm">{t('download.linux.arm')}</p>

<p class="distribution">
	<label>
		<strong>{t('download.linux.question')}</strong>
		<select autocomplete="off">
			<option value="">{t('download.linux.every')}</option>
			{#each methods.flatMap(({ distributions }) => distributions) as { id, name } (id)}
				<option value={id}>{name}</option>
			{/each}
			<option value={methods.at(-1).answers[0]}>{t('download.linux.other')}</option>
		</select>
	</label>
</p>
<p class="small" role="status" data-shown={t('download.linux.shown', { name: '%' })}></p>
<details class="column unsure">
	<summary>{t('download.linux.unsure')}</summary>
	<p>{t('download.linux.find')}</p>
	<pre><code>{find}</code></pre>
</details>

<section class="methods column" data-release={RELEASE_API} data-locale={locale}>
	{#each methods as method (method.id)}
		<article class="card" data-distributions={method.answers.join(' ')}>
			<h2>
				{method.distributions.map(({ name }) => name).join(', ') || t('download.linux.other_name')}
			</h2>
			<p>{t(`download.linux.methods.${method.id}.text`)}</p>
			{#if method.href}
				<a class="button" href={method.href} data-files={method.names.join(' ')}
					>{t(`download.linux.methods.${method.id}.action`)}</a
				>
			{/if}
			{#if method.command}
				<p>{t(`download.linux.methods.${method.id}.command`)}</p>
				<pre><code>{method.command}</code></pre>
			{/if}
			<p class="small">{t(`download.linux.methods.${method.id}.update`)}</p>
			<p class="small">{t(`download.linux.methods.${method.id}.tested`)}</p>
		</article>
	{/each}
</section>

<style>
	@layer components {
		.distribution {
			display: none;
			margin-block-start: var(--gap);
			text-align: center;
		}

		:global([data-script]) .distribution {
			display: block;
		}

		label {
			display: inline-grid;
			gap: 0.75rem;
			max-inline-size: 100%;
		}

		.arm,
		.unsure {
			margin-block-start: var(--gap);
			text-align: center;
		}

		/* The answer has its line before it comes. */
		[role='status'] {
			margin-block-start: 0.75rem;
			min-block-size: 1.6em;
			text-align: center;
		}

		summary {
			align-content: center;
			cursor: pointer;
			min-block-size: var(--target);
		}

		h2 {
			font-size: var(--title-small);
		}

		.unsure pre {
			display: inline-block;
		}

		.methods {
			display: grid;
			gap: var(--gap);
			grid-template-columns: minmax(0, 1fr);
			margin-block-start: var(--gap);
			overflow-wrap: anywhere;
		}

		.methods > article {
			display: grid;
			gap: 0.875rem;
			grid-template-columns: minmax(0, 1fr);
			inline-size: 100%;
			justify-items: start;
			justify-self: center;
			max-inline-size: 38rem;
		}

		pre {
			background: var(--bg);
			border: var(--hairline) solid var(--line);
			border-radius: var(--radius-small);
			inline-size: 100%;
			overflow-wrap: anywhere;
			padding: 1rem;
			text-align: start;
			user-select: all;
			white-space: pre-wrap;
		}
	}
</style>
