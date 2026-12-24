(function(parts){"use strict";function htmlToText(html){return parts.decodeEntities(html.replace(/<(script|style|head)[\s\S]*?<\/\1>/gi,``).replace(/<a\b[^>]*\bhref\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi,(_,href,words)=>{const label=words.replace(/<[^>]+>/g,``).trim();return label&&label!==href?`${label} (${href})`:href}).replace(/<br\s*\/?>/gi,`
`).replace(/<\/(p|div|li|h[1-6]|tr)>/gi,`
`).replace(/<li\b[^>]*>/gi,`• `).replace(/<[^>]+>/g,``),{nbsp:`\xA0`}).replace(/\n{3,}/g,`

`).replace(/^\n+|\n+$/g,``)}Object.assign(parts,{htmlToText})})(HOTSTRING_IMPORT_PARTS);