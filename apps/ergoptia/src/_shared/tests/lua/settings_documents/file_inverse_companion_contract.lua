--- _shared/tests/lua/settings_documents/file_inverse_companion_contract.lua

--- ==============================================================================
--- MODULE: File Inverse Companion Contract
--- DESCRIPTION:
--- One save can write a shared file before its own: undoing it puts both back.
--- The shared file keeps what other settings saved to it in the meantime. The
--- genuine writer runs here over two files in memory.
--- ==============================================================================

local helpers

local OWN, SHARED = "/cfg/tap_hold.toml", "/cfg/config.toml"
local OWN_BEFORE, OWN_AFTER = "[keys]\na = 1\n", "[keys]\na = 2\n"
local BEFORE, AFTER = "# mine\n[delays]\nshort = 1\n", "# mine\n[delays]\nshort = 9\nlong = 9\n"
local ROWS = {
	{ section = "delays", key = "long", delete = true },
	{ section = "delays", key = "short", value = 1 },
}

--- Two files in memory; `refused[path]` counts the writes still to refuse.
local function memory(contents)
	local files = { contents = contents, refused = {}, writes = {} }
	function files.read_with_status(path)
		if files.unreadable == path then return nil, "error", "busy" end
		return files.contents[path], files.contents[path] and "ok" or "absent"
	end
	function files.write_if_unchanged(path, content, expected)
		if (files.refused[path] or 0) > 0 then
			files.refused[path] = files.refused[path] - 1
			return false, "locked"
		end
		if files.contents[path] ~= expected.content then return false, "changed" end
		files.contents[path], files.writes[#files.writes + 1] = content, path
		return true
	end
	function files.remove_if_unchanged(path, expected)
		if files.contents[path] ~= expected.content then return false, "changed" end
		files.contents[path] = nil
		return true
	end
	return files
end

--- The receipt of a save that wrote the shared file, then its own.
--- @param source table|nil Classified source of the shared file.
--- @return table receipt
--- @return table restorations What the shared file's owner was told, in order.
local function receipt(source)
	local restorations = {}
	return {
		path = OWN, source = { status = "ok", content = OWN_BEFORE }, candidate = OWN_AFTER, verify_absence = true,
		companion = {
			path = SHARED, source = source or { status = "ok", content = BEFORE }, candidate = AFTER,
			verify_absence = true, inverse_rows = ROWS,
			on_restored = function(previous, restored) restorations[#restorations + 1] = { previous, restored } end,
		},
	}, restorations
end

local function restore(file, files)
	return require("settings.engine.migration.file_inverse").restore(file, files)
end

local function exact_cases()
	helpers.it("puts both files back byte for byte and tells the shared file's owner", function()
		local files = memory({ [OWN] = OWN_AFTER, [SHARED] = AFTER })
		local file, restorations = receipt()
		helpers.assert_eq(restore(file, files), true)
		helpers.assert_eq(files.contents, { [OWN] = OWN_BEFORE, [SHARED] = BEFORE })
		helpers.assert_eq(restorations,
			{ { { status = "ok", content = AFTER }, { status = "ok", content = BEFORE } } })
	end)

	helpers.it("removes the shared file the save created", function()
		local files = memory({ [OWN] = OWN_AFTER, [SHARED] = AFTER })
		helpers.assert_eq(restore(receipt({ status = "absent" }), files), true)
		helpers.assert_eq(files.contents, { [OWN] = OWN_BEFORE })
	end)

	helpers.it("puts the shared file back when the save's own file was never written", function()
		local files = memory({ [OWN] = "[keys]\na = 3\n", [SHARED] = AFTER })
		local file = receipt()
		file.restored = true
		helpers.assert_eq(restore(file, files), true)
		helpers.assert_eq(files.contents, { [OWN] = "[keys]\na = 3\n", [SHARED] = BEFORE })
	end)

	helpers.it("needs no owner to tell", function()
		local files = memory({ [OWN] = OWN_AFTER, [SHARED] = AFTER })
		local file = receipt()
		file.companion.on_restored = nil
		helpers.assert_eq(restore(file, files), true)
		helpers.assert_eq(files.contents[SHARED], BEFORE)
	end)
end

local function retry_cases()
	helpers.it("touches nothing else while the shared file refuses, then finishes", function()
		local files = memory({ [OWN] = OWN_AFTER, [SHARED] = AFTER })
		files.refused[SHARED] = 1
		local file, restorations = receipt()
		helpers.assert_eq(restore(file, files), false)
		helpers.assert_eq(files.contents, { [OWN] = OWN_AFTER, [SHARED] = AFTER })
		helpers.assert_eq(restorations, {})
		helpers.assert_eq(restore(file, files), true)
		helpers.assert_eq(files.contents, { [OWN] = OWN_BEFORE, [SHARED] = BEFORE })
	end)

	helpers.it("restores the shared file once when its own file needs a retry", function()
		local files = memory({ [OWN] = OWN_AFTER, [SHARED] = AFTER })
		files.refused[OWN] = 1
		local file, restorations = receipt()
		helpers.assert_eq(restore(file, files), false)
		helpers.assert_eq(files.contents, { [OWN] = OWN_AFTER, [SHARED] = BEFORE })
		helpers.assert_eq(restore(file, files), true)
		helpers.assert_eq(files.writes, { SHARED, OWN })
		helpers.assert_eq(#restorations, 1)
	end)

	helpers.it("waits while the shared file cannot be read", function()
		local files = memory({ [OWN] = OWN_AFTER, [SHARED] = AFTER })
		files.unreadable = SHARED
		local asked, read = 0, files.read_with_status
		function files.read_with_status(path)
			if path == SHARED then asked = asked + 1 end
			return read(path)
		end
		helpers.assert_eq(restore(receipt(), files), false)
		helpers.assert_eq(files.writes, {})
		helpers.assert_eq(asked, 1, "one attempt asks a locked file once")
	end)
end

local function raised_writer_cases()
	helpers.it("asks the file itself after a writer that raised", function()
		for _, case in ipairs({
			{ held = OWN_AFTER, restored = true, left = OWN_BEFORE },
			{ held = OWN_BEFORE, restored = true, left = OWN_BEFORE },
			{ held = "[keys]\na = 3\n", restored = false, left = "[keys]\na = 3\n" },
		}) do
			local files = memory({ [OWN] = case.held })
			local file = receipt()
			file.companion, file.effect_unproven = nil, true
			helpers.assert_eq(restore(file, files), case.restored, case.held)
			helpers.assert_eq(files.contents[OWN], case.left)
		end
	end)

	helpers.it("accepts that a file it would have created is not there", function()
		local files = memory({})
		local file = receipt()
		file.companion, file.effect_unproven, file.source = nil, true, { status = "absent" }
		helpers.assert_eq(restore(file, files), true)
		helpers.assert_eq(files.contents, {})
	end)

	helpers.it("waits while that file cannot be read", function()
		local files = memory({ [OWN] = OWN_BEFORE })
		files.unreadable = OWN
		local file = receipt()
		file.companion, file.effect_unproven = nil, true
		helpers.assert_eq(restore(file, files), false)
		files.unreadable = nil
		helpers.assert_eq(restore(file, files), true)
	end)
end

local function edited_meanwhile_cases()
	helpers.it("puts only the save's rows back in a file edited since", function()
		local edited = AFTER .. "\n[gestures]\nenabled = false\n"
		for _, source in ipairs({ { status = "ok", content = BEFORE }, { status = "absent" } }) do
			local files = memory({ [OWN] = OWN_AFTER, [SHARED] = edited })
			local file, restorations = receipt(source)
			helpers.assert_eq(restore(file, files), true)
			local document = require("core.text.engine.toml_codec").decode(files.contents[SHARED])
			helpers.assert_eq(document, { delays = { short = 1 }, gestures = { enabled = false } })
			helpers.assert_contains(files.contents[SHARED], "# mine")
			helpers.assert_eq(restorations, { { { status = "ok", content = edited },
				{ status = "ok", content = files.contents[SHARED] } } })
		end
	end)

	helpers.it("does not bring back a shared file removed since", function()
		local files = memory({ [OWN] = OWN_AFTER })
		helpers.assert_eq(restore(receipt(), files), true)
		helpers.assert_eq(files.contents, { [OWN] = OWN_BEFORE })
	end)

	helpers.it("refuses to rewrite a shared file that no longer parses", function()
		local files = memory({ [OWN] = OWN_AFTER, [SHARED] = "[delays\nshort = 9\n" })
		helpers.assert_eq(restore(receipt(), files), false)
		helpers.assert_eq(files.writes, {})
	end)

	helpers.it("still removes the shared file it created once a broken edit is taken back", function()
		local files = memory({ [OWN] = OWN_AFTER, [SHARED] = "[delays\nshort = 9\n" })
		local file = receipt({ status = "absent" })
		helpers.assert_eq(restore(file, files), false)
		files.contents[SHARED] = AFTER
		helpers.assert_eq(restore(file, files), true)
		helpers.assert_eq(files.contents, { [OWN] = OWN_BEFORE })
	end)
end

return function(shared_helpers)
	helpers = shared_helpers
	helpers.describe("file inverse with a companion: exact restoration", exact_cases)
	helpers.describe("file inverse with a companion: retries", retry_cases)
	helpers.describe("file inverse: a writer that raised", raised_writer_cases)
	helpers.describe("file inverse with a companion: a file edited since", edited_meanwhile_cases)
end
