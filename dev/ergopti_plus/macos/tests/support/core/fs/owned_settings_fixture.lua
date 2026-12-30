--- tests/support/core/fs/owned_settings_fixture.lua

--- ==============================================================================
--- MODULE: Owned Settings Fixture
--- DESCRIPTION:
--- One fresh storage adapter over hs.settings doubles with the documented native
--- returns, and the capture and publish steps the owned-settings tests share.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULE = "core.fs.adapters.storage"
local LOGGER = "core.logger.engine.logger"
local WRITER = "core.text.engine.toml_codec.writer"

--- Runs one fresh adapter over the documented native returns.
--- `state.on[name](key, value)` runs after the native effect and may replace its
--- answer; `state.effects` lists every native write.
--- @param initial table Logical key -> value.
--- @param body function Receives the adapter, the state and the physical store.
function M.with_storage(initial, body)
	local saved_hs = rawget(_G, "hs")
	local ok, err = xpcall(function()
		helpers.with_fresh_modules({ MODULE, LOGGER, WRITER }, function()
			local values, state = {}, { on = {}, effects = {}, backups = {}, errors = 0, reads = 0 }
			for key, value in pairs(initial) do values["ergopti." .. key] = value end
			local function answer(name, native, ...)
				local on = state.on[name]
				if on then
					local replaced = table.pack(on(...))
					if replaced.n > 0 then return table.unpack(replaced, 1, replaced.n) end
				end
				return native
			end
			state.settings = {
				get = function(key)
					state.reads = state.reads + 1
					if state.on.get then state.on.get(key) end
					return values[key]
				end,
				set = function(key, value)
					values[key] = value
					state.effects[#state.effects + 1] = "set " .. key
					return answer("set", nil, key, value)
				end,
				clear = function(key)
					local existed = values[key] ~= nil
					values[key] = nil
					state.effects[#state.effects + 1] = "clear " .. key
					return answer("clear", existed, key)
				end,
				getKeys = function() return {} end,
			}
			_G.hs = { settings = state.settings }
			local logger = helpers.make_logger_stub()
			logger.error = function() state.errors = state.errors + 1 end
			package.loaded[LOGGER] = logger
			state.files = {
				read_with_status = function(path)
					if state.backups[path] == nil then return nil, "absent" end
					return state.backups[path], "ok"
				end,
				write_if_unchanged = function(path, bytes, expected)
					assert(expected.status == "absent", "a backup never replaces a file")
					if state.backups[path] ~= nil then return false, "taken" end
					state.backups[path] = bytes
					if state.on.backup then return state.on.backup(path) end
					return true
				end,
			}
			function state.take()
				local effects = state.effects
				state.effects = {}
				return effects
			end
			body(require(MODULE), state, values)
		end)
	end, debug.traceback)
	_G.hs = saved_hs
	if not ok then error(err, 0) end
end

function M.present(value) return { present = true, value = value } end
M.ABSENT = { present = false }

--- Acquires the keys and captures them.
function M.captured(storage, keys)
	local owner = {}
	assert(storage.acquire_owned(owner, keys))
	local receipt, cells = storage.capture_owned(owner)
	assert(receipt, "the capture must be admitted")
	return owner, receipt, cells
end

function M.refuses(actual, label) helpers.assert_eq(actual, false, label) end

--- Publishes the given updates and returns the owner and its receipt.
function M.published(storage, state, keys, updates)
	local owner, receipt = M.captured(storage, keys)
	helpers.assert_eq(storage.publish_owned(owner, receipt, updates, "/b", state.files), true)
	state.take()
	return owner, receipt
end

return M
