--- common/tests/lua/clipboard_history_waits_contract.lua

--- ==============================================================================
--- MODULE: Clipboard History Waits (macOS and Linux)
--- DESCRIPTION:
--- What happens while the history waits for its key, its file or a picture: a copy
--- made meanwhile, a long file read in slices, a picture that is not written.
--- ==============================================================================

local M = {}

-- Past what one slice of the file decrypts, once encrypted.
local LONG = 100000

--- Registers the checks in a driver's test.
--- @param helpers table The driver's describe/it/assertion functions.
--- @param host table { world() -> the ports of a machine, started(world, settings) -> a
---   service, opened(world) -> an open page }, those of the contract of the history.
function M.register(helpers, host)
	local world, started, opened = host.world, host.started, host.opened
	helpers.describe("clipboard history: what changes while the service waits", function()
		helpers.it("keeps what the user made of a copy that is copied again before the file is read", function()
			local w = world()
			local service = started(w)
			service:copied("again", {}, { sensitive = true })
			service:patch(service.history.clips[1].id, { pinned = true, name = "mine", group = "work" })
			service:stop()
			w.answer = "locked"
			local later = started(w)
			later:copied("again", {})
			w.answer = nil
			later:unlock()
			local clips = later.history.clips
			helpers.assert_eq(#clips, 1, "one copy, not two")
			helpers.assert_eq({ clips[1].pinned, clips[1].name, clips[1].group }, { true, "mine", "work" })
		end)

		helpers.it("knows the same picture again by its digest", function()
			local w = world()
			local service = started(w)
			service:copied("a text", {})
			service:copied_picture({ mime = "image/png", data = "PNG" }, {})
			service:stop()
			w.answer = "locked"
			local later = started(w)
			later:copied_picture({ mime = "image/png", data = "PNG" }, {})
			w.answer = nil
			later:unlock()
			helpers.assert_eq(#later.history.clips, 2)
		end)

		helpers.it("reads a long file in slices, all of it", function()
			local w = world()
			local service = started(w, { longest = LONG })
			for index = 1, 3 do service:copied(string.rep(tostring(index), LONG), {}) end
			service:stop()
			local later = started(w, { longest = LONG })
			helpers.assert_eq(later.loaded, false, "the keyboard is read between two slices")
			w.pass(5000)
			helpers.assert_eq(later.loaded, true)
			helpers.assert_eq(#later.history.clips, 3)
		end)

		helpers.it("keeps in memory a picture that cannot be written, and no file of one forgotten meanwhile", function()
			local w = world()
			local service = started(w)
			local finish
			service.ports.pictures.seal = function(id, bytes, _, done) finish = function(ok) w.disk[id] = bytes done(ok) end end
			service:copied_picture({ mime = "image/png", data = "PNG" }, {})
			local id = service.history.clips[1].id
			finish(false)
			helpers.assert_eq(service.bytes[id], "PNG")
			service:copied_picture({ mime = "image/png", data = "other" }, {})
			id = service.history.clips[1].id
			service:forget()
			finish(true)
			helpers.assert_nil(w.disk[id])
		end)

		helpers.it("needs nobody to tell of a change", function()
			local w = world()
			w.ports.on_change = nil
			local service = started(w)
			helpers.assert_eq(service:copied("alone", {}), true)
			helpers.assert_eq(service:usage().count, 1)
		end)

		helpers.it("closes a page that never had its first state, and no other page", function()
			local host = opened(world())
			local _, close = host.session:handle({ action = "cancel", session = "another" })
			helpers.assert_eq(close, false)
			_, close = host.session:handle({ action = "cancel", session = "" })
			helpers.assert_eq(close, true)
		end)
	end)
end

return M
