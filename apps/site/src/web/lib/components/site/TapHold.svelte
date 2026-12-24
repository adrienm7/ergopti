<!-- apps/site/src/web/lib/components/site/TapHold.svelte -->

<!--
The two default tap-hold keys. js/taphold.js makes each a key to press: it
answers with what a tap or a hold does, after the app's own delay.
-->

<script>
	import { asset } from '$app/paths';
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{threshold: number}} */
	let { threshold } = $props();
	const { t } = pageTranslator();
	const KEYS = ['caps', 'alt'];
	const ROLES = ['tap', 'hold'];
</script>

<svelte:head><script type="module" src={asset('js/taphold.js')}></script></svelte:head>

<ul class="tapholds" data-threshold={threshold}>
	{#each KEYS as id (id)}
		<li class="card">
			<h3><kbd class="cap big">{t(`app.taphold.${id}`)}</kbd></h3>
			<dl>
				{#each ROLES as role (role)}
					<div data-role={role}>
						<dt>{t(`app.taphold.${role}`)}</dt>
						<dd>{t(`app.taphold.${id}_${role}`)}</dd>
					</div>
				{/each}
			</dl>
		</li>
	{/each}
</ul>
<p class="live note" role="status"></p>

<style>
	@layer page {
		.tapholds {
			display: grid;
			gap: var(--gap);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 24rem), 1fr));
			margin-block-start: var(--gap-large);
		}

		.big {
			font-size: 1.1875rem;
			min-block-size: 4rem;
			min-inline-size: min(8.5rem, 100%);
			padding: 0.875rem 1rem;
			place-items: end start;
		}

		.tapholds :global(button) {
			background: none;
			border: 0;
			border-radius: var(--radius-small);
			cursor: pointer;
			padding: 0;
			touch-action: manipulation;
			user-select: none;
		}

		.big:active {
			background: var(--tint);
			translate: 0 0.125rem;
		}

		dl {
			display: grid;
			gap: 0.75rem;
			margin-block-start: 1.5rem;
		}

		dl div {
			align-items: baseline;
			display: grid;
			gap: 0.25rem 1rem;
			grid-template-columns: 4rem 1fr;
		}

		dt {
			color: var(--muted);
			font-size: var(--text-small);
		}

		dd {
			border-inline-start: 0.1875rem solid var(--edge);
			font-size: 1.1875rem;
			font-weight: 600;
			margin: 0;
			padding-inline-start: 0.875rem;
		}

		[data-active] dd {
			background: var(--tint);
			border-color: var(--accent);
			color: var(--accent);
		}

		.live {
			min-block-size: 1.5em;
		}
	}
</style>
