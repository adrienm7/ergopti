<!-- apps/site/src/web/routes/lab/+page.svelte -->

<!--
==============================================================================
MODULE: Ergopti Lab — Éditer
DESCRIPTION:
The editor tab of Ergopti Lab, an app-like workspace: it frames the shared
editor page served as-is from static/ergopti_plus/_shared/ui/layout_editor/,
the same code Ergopti+ mounts in its layout editor window, so the site and
the app can never diverge. The shell (tab bar, full-bleed frame) is
+layout.svelte. Files open with the browser's file picker and save as
downloads; nothing leaves the visitor's computer.
==============================================================================
-->

<script>
	import { asset } from '$app/paths';
	import SiteFrame from '#lib/components/SiteFrame.svelte';

	const editorSrc = asset('ergopti_plus/_shared/ui/layout_editor/index.html') + '?lang=fr';
</script>

<svelte:head>
	<title>Ergopti Lab</title>
	<meta
		name="description"
		content="Ergopti Lab : créer ou modifier sa disposition de clavier, l’enregistrer en TOML Ergopti et l’exporter"
	/>
</svelte:head>

<h1 class="studio-title">Ergopti Lab</h1>
<SiteFrame class="studio-frame" title="Ergopti Lab — Éditer" src={editorSrc} />
