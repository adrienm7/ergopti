--- tests/unit/hotstrings/engine/common/publication/publication_fakes.lua

--- A disk, a native adapter and a conditional writer the publication recovery
--- tests move by hand.
local Recovery = require("hotstrings.engine.publication_recovery")

local M = {}

--- A native receipt whose release state the test controls.
function M.native(published)
	local native = { published = published, matched = true, settled = true, retries = 0 }
	native.matches_source = function() return native.matched end
	native.is_settled = function() return native.settled end
	native.retry = function()
		native.retries = native.retries + 1
		native.settled = true
		return true
	end
	return native
end

--- A files adapter answering a receipt view from the native's own state.
function M.files()
	return { publication_receipt_view = function(native, _, expected, candidate)
		if native.receipt then return native.receipt end
		return { published = native.published,
			source = native.published and { status = "ok", content = candidate } or expected }
	end }
end

--- An owner over a disk. `world.outcome` is what the next publication answers.
--- @param files table|nil Adapter; defaults to M.files().
function M.world(files)
	local world = { files = files or M.files(), admitted = true, disk = "old", status = "ok",
		published = {}, outcome = { true } }
	world.writer = {
		read_classified = function() return world.disk, world.status end,
		publish_if_unchanged = function(path, candidate, _, expected)
			world.published[#world.published + 1] = { path = path, candidate = candidate, expected = expected }
			if world.outcome.raise then error("native") end
			return world.outcome[1], world.outcome[2], world.outcome[3]
		end,
	}
	world.owner = Recovery.new({ files = world.files, writer = world.writer,
		capture = function() return "epoch" end,
		current = function(capture) return world.admitted and capture == "epoch" end })
	function world.publish(expected, candidate)
		return world.owner.publish("p", candidate or "new", world.files,
			expected or { status = "ok", content = "old" })
	end
	return world
end

return M
