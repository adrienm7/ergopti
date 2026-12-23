<!-- apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/text-expansion/variables/+page.svelte -->

<!--
The whole list of variables and filters, computed at build time by the app's
own template engine, and a field where js/variables.js runs that engine on
what the visitor writes. Without a script the field is not shown.
-->

<script>
	import { asset } from '$app/paths';
	import Opening from '#lib/components/site/Opening.svelte';
	import Scroller from '#lib/components/site/Scroller.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import paths from '#manifest/paths.json' with { type: 'json' };
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';
	import { publicRoot } from '#lib/publicRoot.js';

	let { data } = $props();
	const { t } = pageTranslator();

	/** The systems that have an entry, in words. */
	function systems(entry) {
		const some = entry.systems.filter(({ support }) => support !== 'no');
		if (some.length === 0) return t('variables.table.none');
		if (some.length === entry.systems.length && some.every(({ support }) => support === 'yes'))
			return t('variables.table.all');
		return some
			.map(({ id, support }) => {
				const system = t(`platforms.${id}`);
				return support === 'partial' ? t('variables.table.partly', { system }) : system;
			})
			.join(', ');
	}
</script>

<svelte:head>
	{@html data.head}
	<script type="module" src={asset('js/variables.js')}></script>
</svelte:head>

<Opening
	title={t('variables.heading')}
	lead={t('variables.lead', { count: data.count })}
	parent={{ route: ROUTES.expansion, label: t('expansion.name') }}
/>

<Section
	tone="alt live"
	kicker={t('variables.own.kicker')}
	title={t('variables.own.title')}
	lead={t('variables.own.lead')}
>
	<section
		class="template"
		data-owner={asset(publicRoot(paths, 'lab.ui'))}
		data-refusals={JSON.stringify(data.refusals)}
		data-names={JSON.stringify(data.names)}
		data-scripts={JSON.stringify(data.scripts)}
		data-failed={t('variables.own.failed')}
	>
		<label>
			<strong>{t('variables.own.label')}</strong>
			<textarea rows="3" spellcheck="false">{t('variables.own.start')}</textarea>
		</label>
		<p><strong>{t('variables.own.result')}</strong></p>
		<output></output>
	</section>
</Section>

<Section
	kicker={t('variables.list.kicker')}
	title={t('variables.list.title')}
	lead={t('variables.list.lead')}
>
	<p class="note">{t('variables.note')}</p>
	{#each data.families as family (family.id)}
		<h3 id={family.id}>{family.name}</h3>
		<Scroller label={family.name}>
			<table class="matrix">
				<thead>
					<tr>
						{#each ['write', 'gives', 'example', 'systems'] as column (column)}
							<th scope="col">{t(`variables.table.${column}`)}</th>
						{/each}
					</tr>
				</thead>
				<tbody>
					{#each family.entries as entry (entry.syntax)}
						<tr>
							<th scope="row"><code>{entry.syntax}</code></th>
							<td>{entry.text}</td>
							<td>
								<code>{entry.example}</code>
								{#if entry.result !== null}<br />→ <samp>{entry.result}</samp>{/if}
							</td>
							<td>{systems(entry)}</td>
						</tr>
					{/each}
				</tbody>
			</table>
		</Scroller>
	{/each}
</Section>

<style>
	@layer page {
		.template {
			display: grid;
			gap: 0.75rem;
			margin: 2rem auto 0;
			max-inline-size: 38rem;
		}

		.template label {
			display: grid;
			gap: 0.5rem;
		}

		textarea,
		output {
			background: var(--raised);
			border: var(--hairline) solid var(--edge);
			border-radius: var(--radius-small);
			color: var(--ink);
			font: inherit;
			inline-size: 100%;
			padding: 0.75rem 1rem;
		}

		textarea {
			font-family: var(--mono);
			resize: vertical;
		}

		output {
			border-color: var(--line);
			min-block-size: 5.5rem;
			overflow-wrap: anywhere;
			white-space: pre-wrap;
		}

		h3 {
			font-size: var(--title-small);
			margin-block: 3rem 0.5rem;
		}

		.matrix {
			min-inline-size: 44rem;
		}

		.matrix th {
			font-weight: 600;
		}

		.matrix :is(th, td) {
			inline-size: 25%;
			overflow-wrap: anywhere;
		}

		samp {
			font-family: inherit;
			white-space: pre-wrap;
		}
	}
</style>
