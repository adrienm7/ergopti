--- common/updater/engine/repository_url.lua

--- ==============================================================================
--- MODULE: Repository URL Policy (Shared Lua)
--- DESCRIPTION:
--- Decides which links the native hosts open on behalf of a page that renders
--- remote release notes: absolute https URLs on this repository's github.com
--- surface, never a longer repository name and never another host.
---
--- FEATURES & RATIONALE:
--- 1. Second line of defence: the shared pages only offer a link that passes
---    `isRepositoryUrl` (common/ui/repository_links.js); the host checks the
---    same rule again before it opens anything, because a page message is data.
--- 2. One predicate for the Versions window and the update-check window's notes
---    pane on macOS and Linux, so the two cannot drift.
--- 3. PURE Lua (LuaJIT and 5.4): no driver imports, no io, no OS calls.
--- ==============================================================================

local Identifiers = require("core.text._generated.identifiers")
local M = {}

local NAME_PATTERN = "^[A-Za-z0-9._-]+$"
-- What may follow the repository root: a path, query or fragment of plain URL
-- characters, with percent-encoding.
local REST_PATTERN = "^[/%?#][A-Za-z0-9._~/%?=&+#%%-]*$"

--- Returns whether a URL belongs to the repository's HTTPS surface.
--- @param value any Candidate URL.
--- @param owner any Repository owner.
--- @param repo any Repository name.
--- @return boolean allowed
function M.is_repository_url(value, owner, repo)
	if type(value) ~= "string" or type(owner) ~= "string" or type(repo) ~= "string" then return false end
	if not owner:match(NAME_PATTERN) or not repo:match(NAME_PATTERN) then return false end
	local root = "https://" .. Identifiers.hosts.github .. "/" .. owner .. "/" .. repo
	if value:sub(1, #root) ~= root then return false end
	local rest = value:sub(#root + 1)
	if rest == "" then return true end
	if not rest:match(REST_PATTERN) then return false end
	local path = rest:match("^[^?#]*")
	path = path:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)
	if path:find("\\", 1, true) or path:find("%c") then return false end
	for segment in (path .. "/"):gmatch("(.-)/") do
		if segment == ".." then return false end
	end
	return true
end

--- The repository page of a document, as the installed version shipped it.
--- @param owner string Repository owner.
--- @param repo string Repository name.
--- @param identity table { kind, version } of the running build.
--- @param document string Path from the repository root.
--- @return string url On the release's own tag, else on the development branch.
function M.document_url(owner, repo, identity, document)
	local revision = "dev"
	if type(identity) == "table" and identity.kind == "release" and type(identity.version) == "string"
		and identity.version ~= "" then
		revision = "v" .. identity.version:gsub("^v", "")
	end
	local url = "https://" .. Identifiers.hosts.github .. "/" .. owner .. "/" .. repo .. "/blob/" .. revision .. "/" .. document
	assert(M.is_repository_url(url, owner, repo), "not a page of this repository: " .. url)
	return url
end

-- The document that lists every host the application contacts.
M.NETWORK_DOCUMENT = require("core.text._generated.repo_paths").ids.docs .. "/network-connections.md"

return M
