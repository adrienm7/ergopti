--- core/lifecycle/engine/dev_source.lua

--- ==============================================================================
--- MODULE: Developer Source Mode (Linux)
--- DESCRIPTION:
--- Answers whether this daemon is a developer run of a repository clone
--- (bash {tools}/dev/run-app/run-linux-dev.sh), and resolves what such a run needs that
--- an installed daemon finds in its install layout: the launcher that starts
--- it again on Reload, and the source trees whose saved .lua edits restart it.
---
--- FEATURES & RATIONALE:
--- 1. Launcher authority: only the developer launcher exports the clone root
---    (Identifiers.dev_source.environment, the variable the macOS developer app
---    uses), so an installed daemon never sees one.
--- 2. Exact match: the root must name the clone this very driver runs from. A
---    root naming another tree is an invalid state and raises, instead of
---    restarting or watching a tree that is not the one running.
--- 3. Same restart path: a checkout has no install-layout wrapper, so the
---    daemon restart relays the developer launcher itself, which starts the
---    same install/launch.sh entry point as the packages.
--- 4. Pure resolution: the environment reader and the driver root are
---    parameters, so every branch is tested without a daemon.
--- ==============================================================================

local DevSourceRoot = require("core.lifecycle.engine.dev_source_root")
local RepoPaths = require("core.text._generated.repo_paths")

local M = {}

--- Environment variable naming the clone root, set only by the developer launcher.
M.ENVIRONMENT = DevSourceRoot.ENVIRONMENT
--- The driver folder inside a clone.
M.DRIVER_SUBPATH = "/" .. RepoPaths.ids["ergoptia.linux"]
--- The shared Lua tree inside a clone, reloaded like the driver's own sources.
M.SHARED_LUA_SUBPATH = "/" .. RepoPaths.ids["ergoptia.shared"]
--- The developer launcher inside a clone, relayed by a Reload.
M.LAUNCHER_SUBPATH = "/" .. RepoPaths.ids["tools"] .. "/dev/run-app/run-linux-dev.sh"

-- Cached root of this process; false once resolved as "not a developer run".
local _resolved = nil





-- ==================================
-- ==================================
-- ======= 1/ Mode Resolution =======
-- ==================================
-- ==================================

--- Resolves the clone root of a developer run.
--- @param getenv function Environment reader.
--- @param driver_root string|nil Absolute folder of the running driver.
--- @return string|nil root Clone root, or nil for an ordinary daemon.
function M.resolve(getenv, driver_root)
	return DevSourceRoot.resolve(getenv, driver_root, M.DRIVER_SUBPATH)
end

--- Returns the clone root of this process, or nil when it is not a developer run.
--- Raises when the launcher's root does not name the running driver.
--- @return string|nil root
function M.root()
	if _resolved == nil then
		_resolved = M.resolve(os.getenv, require("core.fs.engine.paths").driver_root()) or false
	end
	return _resolved or nil
end

--- Reports whether this process is a developer run.
--- @return boolean
function M.is_active()
	return M.root() ~= nil
end





-- ======================================
-- ======================================
-- ======= 2/ Developer Resources =======
-- ======================================
-- ======================================

--- The installation context a Reload relays in a developer run, shaped as
--- updater/engine/installer.resolve() answers for a standalone installation.
--- @param root string|nil Clone root; the running one when nil.
--- @return table|nil context { kind = "standalone", wrapper, launcher }, nil outside a developer run.
function M.restart_context(root)
	root = root or M.root()
	if not root then return nil end
	local launcher = root .. M.LAUNCHER_SUBPATH
	return { kind = "standalone", wrapper = launcher, launcher = launcher }
end

--- The source trees whose saved .lua edits restart a developer run.
--- @param root string|nil Clone root; the running one when nil.
--- @return table|nil dirs Absolute folders, nil outside a developer run.
function M.source_dirs(root)
	root = root or M.root()
	if not root then return nil end
	return { root .. M.DRIVER_SUBPATH, root .. M.SHARED_LUA_SUBPATH }
end

--- Test seam: forgets the cached resolution.
function M._reset_for_test()
	_resolved = nil
end

return M
