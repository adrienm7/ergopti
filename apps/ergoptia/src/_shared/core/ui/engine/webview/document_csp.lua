--- _shared/core/ui/engine/webview/document_csp.lua

--- ==============================================================================
--- MODULE: Generated Webview Document CSP (Shared)
--- DESCRIPTION:
--- Publishes the one Content Security Policy of a webview document that a
--- native driver built by inlining the shared UI's local scripts and styles.
---
--- FEATURES & RATIONALE:
--- 1. Exactly one policy: a shared page may carry a browser-host CSP written
---    for external same-origin assets ("script-src 'self'"). Once the driver
---    has inlined those assets, keeping that policy blocks every inline
---    script, so the page never runs and stays in its initial state (the
---    changelog kept spinning forever). The source policy is removed and this
---    module's policy is the only one published.
--- 2. No remote execution or connection: scripts are inline only, network
---    access is limited to the local files the page reads (locale JSON).
--- 3. Pictures of the web only where a page is made of them: it says so on its
---    <html> tag (data-remote-pictures), and gets nothing else of the network.
--- 4. Nonce mode: a page that renders remote content authorizes exactly the
---    scripts the driver generated, through a per-document nonce.
---
--- This module is PURE Lua — no driver imports, no io/network, no OS calls.
--- Each driver generates the nonce with its own secure random source.
--- ==============================================================================

local M = {}

local META_PATTERN = '<meta%s+[^>]-http%-equiv%s*=%s*["\']Content%-Security%-Policy["\'][^>]*>%s*'
local META_OPENING = "<meta"
local SCRIPT_OPENING = "<script"
local SCRIPT_PATTERN = "<script[^>]*>"
local REMOTE_PICTURES_PATTERN = "<html[^>]-%sdata%-remote%-pictures[%s>]"
local NONCE_PATTERN = "^[%w+/=_-]+$"





-- ===================================
-- ===================================
-- ======= 1/ Policy =================
-- ===================================
-- ===================================

--- Builds the policy text for one script source list.
--- @param script_sources string CSP source expression for script-src.
--- @param remote_pictures boolean|nil True lets the page show pictures over HTTPS.
--- @return string
function M.policy(script_sources, remote_pictures)
	return "default-src 'none'; base-uri 'none'; connect-src 'self' file:; "
		.. "font-src 'self' data:; form-action 'none'; frame-src 'none'; "
		.. "img-src 'self' data: blob: file:" .. (remote_pictures and " https:" or "") .. "; media-src 'none'; object-src 'none'; "
		.. "script-src " .. script_sources .. "; style-src 'unsafe-inline'; worker-src 'none'"
end





-- ===================================
-- ===================================
-- ======= 2/ Document Rewrite =======
-- ===================================
-- ===================================

--- Rewrites every tag that opens with a literal text. A page holds over a
--- megabyte of inlined assets for a few such tags: gsub copies it character by
--- character, twice, where a plain search jumps from one tag to the next.
--- @param html string
--- @param opening string Literal start of the tag.
--- @param pattern string Pattern of the whole tag, starting with that literal.
--- @param replacement function Tag text -> text put in its place.
--- @return string
local function rewrite_tags(html, opening, pattern, replacement)
	local anchored = "^(" .. pattern .. ")()"
	local parts, copied, from = {}, 1, 1
	while true do
		local at = html:find(opening, from, true)
		if not at then break end
		local tag, after = html:match(anchored, at)
		if tag then
			parts[#parts + 1] = html:sub(copied, at - 1)
			parts[#parts + 1] = replacement(tag)
			copied, from = after, after
		else
			from = at + #opening
		end
	end
	if copied == 1 then return html end
	parts[#parts + 1] = html:sub(copied)
	return table.concat(parts)
end

--- Replaces every source policy of a generated document with the single
--- driver policy, injected first in <head> so it covers every script.
--- @param html string Generated document with inlined assets.
--- @param nonce string|nil Per-document nonce; nil authorizes inline scripts.
--- @return string|nil html Rewritten document.
--- @return string|nil error Exact reason when the document cannot be secured.
function M.apply(html, nonce)
	if type(html) ~= "string" then return nil, "document is not a string" end
	if not html:find("<head[^>]*>") then return nil, "document has no <head> element" end
	local script_sources = "'unsafe-inline'"
	local rewritten = rewrite_tags(html, META_OPENING, META_PATTERN, function() return "" end)
	if nonce ~= nil then
		if type(nonce) ~= "string" or not nonce:match(NONCE_PATTERN) then
			return nil, "nonce is not a CSP base64 value"
		end
		rewritten = rewrite_tags(rewritten, SCRIPT_OPENING, SCRIPT_PATTERN, function(tag)
			return SCRIPT_OPENING .. ' nonce="' .. nonce .. '"' .. tag:sub(#SCRIPT_OPENING + 1)
		end)
		script_sources = "'nonce-" .. nonce .. "'"
	end
	local meta = '<meta http-equiv="Content-Security-Policy" content="' .. M.policy(script_sources, html:find(REMOTE_PICTURES_PATTERN) ~= nil)
		.. '" />'
	rewritten = rewritten:gsub("(<head[^>]*>)", function(tag)
		return tag .. meta
	end, 1)
	return rewritten, nil
end

return M
