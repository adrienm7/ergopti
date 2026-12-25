--- tests/unit/ai/engine/ollama/install/test_install_publication_outcomes.lua

--- ==============================================================================
--- MODULE: User-Local Ollama Publication And Cleanup Outcomes
--- DESCRIPTION:
--- Refuses or falsifies one native receipt of the publication or the cleanup over
--- an in-memory file system and checks what is removed or kept.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.install_files_world")

local PARENT = World.PARENT
local TARGET = World.TARGET
local pack = World.pack
local receipt = World.receipt
local prepared = World.prepared
local verified = World.verified
local unpack_tree = World.unpack_tree
local extracted = World.extracted
local publish = World.publish
local UNACKNOWLEDGED = World.UNACKNOWLEDGED
local override = World.override
local exactly = World.exactly

helpers.describe("User-local Ollama publication and cleanup", function()
	helpers.it("(install-files-outcomes) only the moved stage is a publication", function()
		local f = extracted()
		local refused = { n = 2, false, "install_publication_not_owned" }
		helpers.assert_eq(pack(f.owner.admit_publication(receipt())), refused, "nothing moved")
		publish(f)
		for label, result in pairs({ number = 7, ok = { ok = 1, exit_code = 0 }, exit = { ok = true, exit_code = 1 } }) do
			helpers.assert_eq(pack(f.owner.admit_publication(result)), { n = 2, false, "install_publication_refused" }, label)
			helpers.assert_eq(f.owner.published, false, label)
		end
		helpers.assert_eq(pack(f.owner.admit_publication(receipt())), { n = 1, true })
		helpers.assert_eq(f.owner.published, true)
		for field, value in pairs({ dev = 8, ino = 99, uid = 0, type = "link" }) do
			f = extracted()
			publish(f)
			f.nodes[TARGET][field] = value
			helpers.assert_eq(pack(f.owner.admit_publication(receipt())), refused, field)
			helpers.assert_eq(f.owner.published, false, field)
		end
	end)

	helpers.it("(install-files-outcomes) a stage that is present or unreadable was not moved", function()
		for label, damage in pairs({
			present = function(f) f.node(f.paths.stage, "directory") end,
			unreadable = function(f) override(f, "fs_lstat", exactly(f.paths.stage), function() return nil, "x", "EACCES" end) end,
		}) do
			local f = extracted()
			publish(f)
			damage(f)
			helpers.assert_eq(f.owner.observe_publication(), false, label)
			helpers.assert_eq(f.owner.published, false, label)
		end
	end)

	helpers.it("(install-files-outcomes) a moved stage without an admitted extraction is no publication", function()
		local f = verified()
		unpack_tree(f)
		publish(f)
		helpers.assert_eq(f.owner.observe_publication(), false)
		helpers.assert_eq(f.owner.published, false)
	end)

	helpers.it("(install-files-outcomes) the cleanup removes both private folders, contents first", function()
		local f = verified()
		unpack_tree(f)
		local workspace = f.paths.archive:match("^(.*)/")
		local before = #f.calls
		helpers.assert_eq(pack(f.owner.cleanup()), { n = 1, true })
		local removed = {}
		for index = before + 1, #f.calls do removed[#removed + 1] = f.calls[index] end
		local stage = f.paths.stage
		helpers.assert_eq(removed, {
			{ "unlink", f.paths.archive }, { "rmdir", workspace },
			{ "unlink", stage .. "/bin/ollama" }, { "rmdir", stage .. "/bin" },
			{ "rmdir", stage .. "/lib/ollama" }, { "rmdir", stage .. "/lib" }, { "rmdir", stage },
		})
		helpers.assert_true(f.nodes[PARENT] ~= nil, "the parent is the user's durable folder")
		helpers.assert_eq(f.owner.cleanup(), true, "absent folders are clean")
	end)

	helpers.it("(install-files-outcomes) an unreadable private folder is not a clean one", function()
		local f = prepared()
		override(f, "fs_lstat", exactly(f.paths.stage), function() return nil, "x", "EACCES" end)
		helpers.assert_eq(pack(f.owner.cleanup()), { n = 1, false })
	end)

	helpers.it("(install-files-outcomes) an entry that vanished is removed, an unreadable one is not", function()
		for label, case in pairs({ vanished = { "ENOENT", true }, unreadable = { "EACCES", false } }) do
			local f = prepared()
			local gone = f.paths.stage .. "/gone"
			f.node(gone, "file")
			override(f, "fs_lstat", exactly(gone), function() return nil, "x", case[1] end)
			helpers.assert_eq(f.owner.cleanup(), case[2], label)
			helpers.assert_eq(f.nodes[f.paths.stage] == nil, case[2], label)
		end
	end)
end)

helpers.describe("User-local Ollama publication and cleanup: refused removals", function()
	helpers.it("(install-files-outcomes) a refused removal is a debt, never a success", function()
		for _, call in ipairs({ "fs_unlink", "fs_rmdir" }) do
			for label, answer in pairs(UNACKNOWLEDGED) do
				local f = prepared()
				f.node(f.paths.stage .. "/file", "file")
				local original = f.fs[call]
				f.fs[call] = answer
				helpers.assert_eq(pack(f.owner.cleanup()), { n = 1, false }, call .. label)
				f.fs[call] = original
				helpers.assert_eq(f.owner.cleanup(), true, "a later cleanup settles it")
			end
		end
	end)

	helpers.it("(install-files-outcomes) a refused or impossible listing keeps the folder", function()
		local answers = {
			["step raised"] = function() error() end, ["step refused"] = function() return "a", "file", "EIO" end,
			["end with a kind"] = function() return nil, "EIO" end, ["no kind"] = function() return "a" end,
			["name that is no text"] = function() return 7, "file" end, dot = function() return ".", "file" end,
			["dot dot"] = function() return "..", "file" end, slash = function() return "a/b", "file" end,
			["leading slash"] = function() return "/a", "file" end, ["zero byte"] = function() return "a\0b", "file" end,
			["leading zero byte"] = function() return "\0b", "file" end,
		}
		for label, answer in pairs(answers) do
			local f = prepared()
			local steps = 0
			override(f, "fs_scandir", exactly(f.paths.stage), function() return "stage" end)
			override(f, "fs_scandir_next", exactly("stage"), function()
				steps = steps + 1
				if steps == 1 then return answer() end
			end)
			helpers.assert_eq(f.owner.cleanup(), false, label)
			helpers.assert_true(f.nodes[f.paths.stage] ~= nil, label)
		end
		for label, open in pairs({ raised = function() error("stage", 0) end, refused = function() return nil end }) do
			local f = prepared()
			override(f, "fs_scandir", exactly(f.paths.stage), open)
			local step = f.fs.fs_scandir_next
			f.fs.fs_scandir_next = function(iterator) if type(iterator) == "table" then return step(iterator) end end
			helpers.assert_eq(f.owner.cleanup(), false, "open " .. label)
			helpers.assert_true(f.nodes[f.paths.stage] ~= nil, label)
		end
	end)

	helpers.it("(install-files-outcomes) a replaced private folder is left to its new owner", function()
		for field, value in pairs({ dev = 8, ino = 99, uid = 0 }) do
			local f = prepared()
			f.nodes[f.paths.stage][field] = value
			helpers.assert_eq(f.owner.cleanup(), false, field)
			helpers.assert_true(f.nodes[f.paths.stage] ~= nil, field)
		end
	end)
end)
