--- tests/support/layouts/engine/preferences_stage.lua

--- ==============================================================================
--- MODULE: Layout Preferences Stage
--- DESCRIPTION:
--- Loads one of the layout preference modules over a config.toml held in
--- memory: the test sets its bytes, how the read ends and what the writer
--- answers, and reads back each batch written and each entry reported as
--- outdated. The manifest, the codec and the shared resolvers are the real ones.
--- ==============================================================================

local Logged = require("tests.support.layouts.engine.logged_module")

local M = {}

M.PATH = "/cfg/config.toml"

--- A real module with some of its functions replaced.
local function over(name, replaced)
	return setmetatable(replaced, { __index = require(name) })
end

--- Loads a preference module over an in-memory config.toml.
--- @param name string Dotted module name.
--- @param source string|nil The file's bytes; nil when the file does not exist.
--- @return table Preferences
--- @return table stage { bytes, status, detail, answer (what batch_write returns),
---   writes = { { changes, path, source } }, outdated = { { path, detail } }, logged }
function M.load(name, source)
	local stage = { bytes = source, status = source and "ok" or "absent", answer = { true }, writes = {}, outdated = {} }
	local Preferences, logged = Logged.load(name, {
		["settings.engine.paths"] = { config = function(file) return "/cfg/" .. file end },
		["core.text.engine.toml_codec.writer"] = over("core.text.engine.toml_codec.writer", {
			read_classified = function(path)
				stage.read = path
				return stage.bytes, stage.status, stage.detail
			end,
			batch_write = function(path, operations, _, expected)
				if stage.answer == "raise" then error("the disk is gone", 0) end
				local changes = {}
				for _, operation in ipairs(operations) do
					changes[operation.section .. "." .. operation.key] = operation.delete and "(default)" or operation.value
				end
				stage.writes[#stage.writes + 1] = { changes = changes, count = #operations, path = path, source = expected }
				return stage.answer[1], stage.answer[2]
			end,
		}),
		["settings.engine.migration.outdated"] = over("settings.engine.migration.outdated", {
			report = function(segments, detail, sink)
				stage.outdated[#stage.outdated + 1] = { table.concat(segments, "."), detail, sink ~= nil }
			end,
		}),
	})
	stage.logged = logged
	return Preferences, stage
end

return M
