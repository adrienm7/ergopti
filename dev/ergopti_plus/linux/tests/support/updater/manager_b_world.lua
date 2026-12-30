--- tests/support/updater/manager_b_world.lua

--- ==============================================================================
--- MODULE: AppImage Updater World
--- DESCRIPTION:
--- A fresh updater on an AppImage installation whose replacement flow the test
--- answers, over the held release transport.
--- ==============================================================================

local Transport = require("tests.support.updater.release_transport")

local M = {}

M.IMAGE = "/home/user/Apps/App.AppImage"
M.STAGED = { path = "/home/user/Apps/.stage.part", tag = "v2.0.0", target = { path = M.IMAGE } }
M.RELEASE = { tag = "v2.0.0", download_url = "https://release/app", checksum_url = "https://release/sum" }

--- @param outcome table|nil { held, started }
--- @return table h Held transport with calls, answers and download helpers.
function M.boot(outcome, setup)
	outcome = outcome or {}
	local h = Transport.boot(setup)
	local m = h.manager
	h.calls, h.answers = {}, {}
	m._resolve_installation = function() return { kind = "appimage", launcher = M.IMAGE, appimage = M.IMAGE } end
	m._appimage_flow = {
		refusal = function() return nil end,
		stage = function(release, image, done)
			h.calls[#h.calls + 1] = "stage"
			h.done, h.selected, h.image = done, release, image
			if outcome.held then return outcome.started ~= false end
			done(M.STAGED)
			return true
		end,
		commit = function() h.calls[#h.calls + 1] = "commit"; return true end,
		discard = function() h.calls[#h.calls + 1] = "discard" end,
		cancel = function() h.calls[#h.calls + 1] = "cancel" end,
	}
	function h.callback(...) h.answers[#h.answers + 1] = { n = select("#", ...), ... } end
	function h.download(release) return m.download_release(release or M.RELEASE, h.callback) end
	--- How many times the flow was asked for one step.
	function h.count(step)
		local total = 0
		for _, call in ipairs(h.calls) do if call == step then total = total + 1 end end
		return total
	end
	return h, m
end

--- A release with one field replaced, or dropped when value is nil.
function M.release_with(key, value)
	local release = {}
	for name, held in pairs(M.RELEASE) do release[name] = held end
	release[key] = value
	return release
end

return M
