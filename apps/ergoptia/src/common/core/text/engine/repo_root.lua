--- common/core/text/engine/repo_root.lua

--- ==============================================================================
--- MODULE: Repository Root From a Driver Tree
--- DESCRIPTION:
--- Spells the way from a driver folder, or from the shared folder beside it, up
--- to the repository root and down to a tracked file.
---
--- FEATURES & RATIONALE:
--- 1. No counted hops: a hand-written run of parent folders breaks the day the
---    trees move one level deeper. The count comes from the generated path table.
--- 2. One count for every tree: the shared folder and the three drivers are
---    siblings, which relative paths between them rely on. A layout that breaks
---    this rule is refused here, when the module loads.
--- 3. Relative on purpose: a checkout, the macOS bundle and the Windows bundle
---    mirror the repository under different roots, so no absolute root is known.
--- ==============================================================================

local M = {}

local NativePath = require("core.fs.engine.native_path")
local ids = require("core.text._generated.repo_paths").ids

local parent = assert(ids["ergoptia.shared"]:match("^(.+)/[^/]+$"), "the shared tree has no parent folder")
for _, tree in ipairs({ "ergoptia.windows", "ergoptia.macos", "ergoptia.linux" }) do
	assert(ids[tree]:match("^(.+)/[^/]+$") == parent, tree .. " is not beside the shared tree")
end

-- The way up from a tree to the repository root, without slashes at its ends.
M.UP = ids["ergoptia.shared"]:gsub("[^/]+", "..")

--- A repository path as seen from a driver folder or the shared folder.
--- @param relative string Repository-relative path, read from a setting.
--- @return string path Relative path, without a leading slash.
function M.from_tree(relative)
	assert(type(relative) == "string" and relative ~= "", "a repository-relative path is required")
	return M.UP .. "/" .. relative
end

--- A manifest entry as seen from a driver folder or the shared folder.
--- @param id string Path id of manifest/paths.json, such as "layouts.registry".
--- @param below string|nil Path below that entry, such as "index.json".
--- @return string path Relative path, without a leading slash.
function M.id_from_tree(id, below)
	local base = M.from_tree(assert(ids[id], "unknown manifest path id: " .. tostring(id)))
	return below and base .. "/" .. below or base
end

--- The repository root above an absolute folder the manifest names.
--- @param folder string Absolute folder, with or without a trailing separator.
--- @param id string Path id of that folder, such as "ergoptia.macos".
--- @return string root Absolute path, without a trailing slash.
function M.above(folder, id)
	local suffix = "/" .. assert(ids[id], "unknown manifest path id: " .. tostring(id))
	local plain = NativePath.without_trailing_separators(folder)
	assert(plain:sub(-#suffix) == suffix, folder .. " is not " .. id)
	return plain:sub(1, #plain - #suffix)
end

return M
