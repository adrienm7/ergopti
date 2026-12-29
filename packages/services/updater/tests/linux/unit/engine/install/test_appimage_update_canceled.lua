--- tests/unit/updater/engine/install/test_appimage_update_canceled.lua

--- ==============================================================================
--- MODULE: AppImage Self-Update Canceled Inside A Step
--- DESCRIPTION:
--- A cancellation that lands while a collaborator is being asked stops there:
--- nothing more is requested, hashed or delivered, and the user's file stays.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fake = require("tests.support.updater.appimage_fake")

local IMAGE, CHECKSUM_URL = Fake.IMAGE, Fake.CHECKSUM_URL
local NEW_IMAGE, OLD_IMAGE, sha = Fake.NEW_IMAGE, Fake.OLD_IMAGE, Fake.sha

--- Stages over a fake after change(state, updater) broke one collaborator.
local function broken(change)
	local updater, state = Fake.build()
	change(state, updater)
	return Fake.stage(updater, state), state, updater
end

--- Makes one port of a collaborator cancel the staging, once, before it answers.
local function canceling(port, name)
	return function(state, updater)
		local real, spent = state[port][name], false
		state[port][name] = function(...)
			if not spent then
				spent = true
				updater.cancel()
			end
			return real(...)
		end
	end
end

helpers.describe("AppImage update canceled from inside a step", function()
	helpers.it("(appimage-canceled) reads no checksum that arrives after the cancellation", function()
		local late, parsed = nil, 0
		local result, _, updater = broken(function(state)
			state.http.get = function(_, _, _, callback) late = callback; return true end
			state.deps.parse_checksum = function() parsed = parsed + 1; return nil, "unused" end
		end)
		updater.cancel()
		late({ ok = true, status = 200, body = sha(NEW_IMAGE) })
		helpers.assert_eq({ parsed, result.called }, { 0 })
	end)

	helpers.it("(appimage-canceled) asks for nothing more once canceled while the checksum is read", function()
		local result, state = broken(function(state, updater)
			local parse = state.deps.parse_checksum
			state.deps.parse_checksum = function(body) updater.cancel(); return parse(body) end
		end)
		helpers.assert_nil(result.called)
		local asked = {}
		for _, call in ipairs(state.calls) do if call:find("^get ") or call:find("^download ") then asked[#asked + 1] = call end end
		helpers.assert_eq(asked, { "get " .. CHECKSUM_URL })
	end)

	helpers.it("(appimage-canceled) hashes nothing once canceled while the progress stops", function()
		local hashed = 0
		local updater, state = Fake.build()
		local result = {}
		canceling("timer", "cancel")(state, updater)
		state.fs.unlink = function() return nil, "EACCES: permission denied", "EACCES" end
		state.digest.sha256 = function() hashed = hashed + 1; return true end
		updater.stage(state.release, IMAGE, function() result.called = true end, function() end)
		helpers.assert_eq({ hashed, result.called }, { 0 })
	end)

	helpers.it("(appimage-canceled) delivers nothing once canceled while the file is flushed", function()
		local result, state = broken(canceling("fs", "fsync"))
		helpers.assert_nil(result.called)
		helpers.assert_eq(state.open, {})
		helpers.assert_eq(state.files[IMAGE].content, OLD_IMAGE)
	end)
end)

helpers.describe("AppImage update canceled as its download fails", function()
	helpers.it("(appimage-canceled) tells nothing when the download fails while the progress stops", function()
		local updater, state = Fake.build()
		local answer, called, stop = nil, 0, state.timer.cancel
		state.http.download = function(_, _, _, _, callback) answer = callback; return true end
		state.timer.cancel = function(handle)
			local late = answer
			answer = nil
			if late then late({ ok = false, error = "canceled" }) end
			return stop(handle)
		end
		updater.stage(state.release, IMAGE, function() called = called + 1 end, function() end)
		helpers.assert_true(updater.cancel())
		helpers.assert_eq(called, 0)
		helpers.assert_eq(state.timer.cancelled, { 1 })
	end)
end)
