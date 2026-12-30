--- core/fs/engine/common_folder.lua

--- ==============================================================================
--- MODULE: Common Folder Name
--- DESCRIPTION:
--- Names the folder that holds the shared tree, in the checkout and in every
--- Linux package, and the places a driver root finds it. The two names differ
--- once the repository's folder is renamed (restructure-final.md section 5):
--- the installed 1.x updaters accept only a tarball whose top level is exactly
--- linux, _shared, bin and install.sh, so every Linux package keeps the old
--- name until updates from 1.x are no longer supported.
---
--- FEATURES & RATIONALE:
--- 1. One place: the entry point, the path resolver, the WebKit host and the
---    hotstring engine all ask candidates(); common_folder.sh beside it holds the
---    same two names for the shell scripts, and a gate keeps them equal.
--- 2. Needs nothing: the entry point loads this file by path, before
---    package.path holds the shared tree.
--- ==============================================================================

-- The folder's name in the repository checkout, and in every Linux package,
-- beside or inside the driver. It cannot live in the shared tree it names.
local NAMES = {
	checkout = "_shared",
	package = "_shared",
}

local M = { CHECKOUT = NAMES.checkout, PACKAGE = NAMES.package }

--- The folders a driver root may find the shared tree in, in probe order: the
--- sibling of a checkout, the sibling of a release tarball, then the child the
--- system packages nest in the driver.
--- @param root string Driver root, without a final separator.
--- @return string[] candidates Paths with no trailing separator.
function M.candidates(root)
	local list = { root .. "/../" .. M.CHECKOUT }
	if M.PACKAGE ~= M.CHECKOUT then list[#list + 1] = root .. "/../" .. M.PACKAGE end
	list[#list + 1] = root .. "/" .. M.PACKAGE
	return list
end

return M
