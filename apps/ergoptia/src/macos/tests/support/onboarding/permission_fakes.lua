--- tests/support/onboarding/permission_fakes.lua

--- ==============================================================================
--- MODULE: Permission Window Fakes
--- DESCRIPTION:
--- The logger, translation and controller pool fakes the permission dialog and
--- the permissions assistant fixtures share.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

--- Installs a logger that records "level message" and checks its tag.
--- @return table logger
function M.logger(tag, push)
	local logger = {}
	for _, level in ipairs({ "debug", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(given, message, ...)
			helpers.assert_eq(given, tag)
			push(level .. " " .. string.format(message, ...))
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	return logger
end

--- Installs translations that answer their key and arguments.
function M.i18n(ctx)
	package.loaded["core.i18n.engine.i18n"] = {
		get = function(key) return "[" .. key .. "]" end,
		format = function(key, ...) return "[" .. key .. "](" .. table.concat({ ... }, ";") .. ")" end,
		get_locale = function() return ctx.locale or "fr" end,
	}
end

--- Installs the controller pool; each step is refused through ctx.refuse.
function M.pool(ctx, push)
	local pool = {}
	function pool.reserve(role)
		push("reserve " .. role)
		if ctx.refuse.reserve then return nil, "no controller" end
		ctx.leases = ctx.leases + 1
		return "lease" .. ctx.leases, { id = "content" .. ctx.leases }
	end
	function pool.bind(lease, handler)
		if ctx.refuse.bind then return false, "bound elsewhere" end
		ctx.raw_post = handler
		ctx.post = function(body) handler({ body = body }) end
		ctx.bound = lease
		return true
	end
	function pool.attach(lease, view)
		push("attach " .. lease)
		ctx.attached = view
		return not ctx.refuse.attach
	end
	function pool.commit(lease)
		push("commit " .. lease)
		return not ctx.refuse.commit
	end
	function pool.release(lease)
		push("release " .. tostring(lease))
		if ctx.on_release then ctx.on_release() end
		if ctx.refuse.release then return false, "unref refused" end
		return true
	end
	package.loaded["core.ui.ui.webview_controller_pool"] = { new = function(factory, given_logger)
		ctx.factory, ctx.pool_logger = factory, given_logger
		return pool
	end }
end

return M
