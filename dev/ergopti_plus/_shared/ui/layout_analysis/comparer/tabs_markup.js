window.LAYOUT_ANALYSIS_TABS=(function(){"use strict";const TABS=[{id:`ranking`,hue:`blue`,view:`overview`,name:`layout_analysis.group.ranking`},{id:`layout`,hue:`yellow`,view:`details`,name:`layout_analysis.group.layout`},{id:`duel`,hue:`violet`,view:`duel`,name:`layout_analysis.group.duel`},{id:`measures`,hue:`red`,view:`fingers`,name:`layout_analysis.group.measures`},{id:`optimize`,hue:`teal`,view:`prepare`,name:`layout_editor.studio.tab.optimize`}];return function tabs(prefix,own){const item=({id,hue,view,name})=>{const here=own===null?id!==`optimize`:id===own;const leads=here?`data-view="${view}" data-tab-of="${id}"`:`data-go="${view}"`;return`<li class="subject-${hue}">
				<button type="button" id="${prefix}-group-${id}" ${leads} data-i18n="${name}"></button>
			</li>`};return`<nav class="page-tabs" aria-labelledby="${prefix}-title">
		<ul id="${prefix}-tabs">
			${TABS.map(item).join(`
			`)}
		</ul>
	</nav>`}})();