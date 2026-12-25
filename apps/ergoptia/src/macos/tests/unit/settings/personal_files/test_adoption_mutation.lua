--- tests/unit/settings/personal_files/test_adoption_mutation.lua

--- ==============================================================================
--- MODULE: Native Adoption Ports, Observation By Observation
--- DESCRIPTION:
--- The adapter's whole job is to classify files for the shared policy. The
--- policy is recorded here so each port is driven directly over scripted
--- observations: which identity it proves and which one it refuses.
--- ==============================================================================

local helpers = require("tests.helpers")

local TARGET = "settings.engine.preferences.personal_file_adoption"
local OWNED = { TARGET, "hotstrings.engine.catalogue.personal_adoption", "core.fs.adapters.file_system" }

--- Runs one case over a recorded policy and a scripted file adapter.
local function with_ports(body)
	local previous_hs = _G.hs
	local ok, err = pcall(helpers.with_fresh_modules, OWNED, function()
		local f = {}
		local core = {}
		for _, name in ipairs({ "stage", "current", "published_current", "advance", "preferences", "capture" }) do
			core[name] = function(...)
				f.asked = table.pack(name, ...)
				return name .. " answer", name .. " detail"
			end
		end
		f.files = {
			path_status = function(path)
				f.path = path
				return table.unpack(table.remove(f.observed, 1), 1, 2)
			end,
			read_with_status = function() return "bytes", "ok" end,
		}
		package.loaded["hotstrings.engine.catalogue.personal_adoption"] = core
		package.loaded["core.fs.adapters.file_system"] = f.files
		f.adoption = require(TARGET)
		f.adoption.stage({}, {}, "/primary")
		f.ports = f.asked[5]
		--- Answers each path_status call in turn.
		function f.observe(...) f.observed = { ... } end
		body(f)
	end)
	_G.hs = previous_hs
	if not ok then error(err, 0) end
end

--- One present entry; overrides replace its fields, `false` removes one.
local function present(overrides)
	local attributes = { mode = "file", dev = 1, ino = 2 }
	for key, value in pairs(overrides or {}) do attributes[key] = value or nil end
	return { "present", attributes }
end

helpers.describe("native adoption policy calls", function()
	helpers.it("projects the flat preferences and hands every call the same ports", function()
		with_ports(function(f)
			local saved = { hotstrings = { "groups" }, section_states = { "modules" }, other = true }
			local choices = { groups = { "groups" }, modules = { "modules" } }
			helpers.assert_eq({ f.adoption.stage("records", saved, "/primary") }, { "stage answer", "stage detail" })
			helpers.assert_eq(f.asked, { n = 5, "stage", "records", choices, "/primary", f.ports })
			helpers.assert_eq({ f.adoption.stage("records", "text", "/primary") }, { nil, "invalid-preferences" })
			helpers.assert_eq({ f.adoption.current("inventory", "selected") }, { "current answer", "current detail" })
			helpers.assert_eq(f.asked, { n = 4, "current", "inventory", "selected", f.ports })
			for _, name in ipairs({ "published_current", "advance" }) do
				helpers.assert_eq({ f.adoption[name]("inventory", "selected", "content") }, { name .. " answer", name .. " detail" })
				helpers.assert_eq(f.asked, { n = 5, name, "inventory", "selected", "content", f.ports })
			end
			helpers.assert_eq({ f.adoption.preferences("record", saved) }, { "preferences answer", "preferences detail" })
			helpers.assert_eq(f.asked, { n = 3, "preferences", "record", choices })
		end)
	end)

	helpers.it("captures bytes through the identity port and the classified reader", function()
		with_ports(function(f)
			helpers.assert_eq({ f.ports.capture("/a.toml") }, { "capture answer", "capture detail" })
			helpers.assert_eq(f.asked, { n = 4, "capture", "/a.toml", f.ports.physical, f.files.read_with_status })
		end)
	end)
end)

helpers.describe("native adoption physical identity", function()
	helpers.it("identifies only a present regular file with both inode halves", function()
		with_ports(function(f)
			f.observe(present())
			helpers.assert_eq(f.ports.physical("/a.toml"), "1:2")
			helpers.assert_eq(f.path, "/a.toml")
			for _, observation in ipairs({
				{ "absent", present()[2] }, { "error", present()[2] }, { "present", "attributes" }, { "present" },
				present({ mode = "link" }), present({ mode = "directory" }), present({ dev = false }), present({ ino = false }),
			}) do
				f.observe(observation)
				helpers.assert_nil(f.ports.physical("/a.toml"))
			end
		end)
	end)
end)

local function primary_observation_cases()
	helpers.it("separates a proven absence from an unavailable primary", function()
		with_ports(function(f)
			f.observe({ "absent" })
			helpers.assert_eq({ f.ports.primary_physical("/p") }, { nil, "absent" })
			for _, observation in ipairs({ { "error" }, { "error", present()[2] }, { "present" }, { "present", "attributes" } }) do
				f.observe(observation, present(), present(), present())
				helpers.assert_eq({ f.ports.primary_physical("/p") }, { nil, "unavailable" })
			end
		end)
	end)

	helpers.it("identifies a regular primary observed the same four times", function()
		with_ports(function(f)
			f.observe(present(), present(), present(), present())
			helpers.assert_eq({ f.ports.primary_physical("/p") }, { "1:2" })
			helpers.assert_eq(f.observed, {}, "before, twice, after")
			for index, changed in pairs({
				[2] = { { ino = 3 }, { dev = 3 }, { mode = "link" } }, [3] = { { ino = 3 }, { dev = 3 }, { mode = "link" } },
				[4] = { { ino = 3 }, { dev = 3 }, { mode = "link" }, { target = "/elsewhere" } },
			}) do
				for _, overrides in ipairs(changed) do
					local seen = { present(), present(), present(), present() }
					seen[index] = present(overrides)
					f.observe(table.unpack(seen))
					helpers.assert_eq({ f.ports.primary_physical("/p") }, { nil, "unavailable" }, "observation " .. index)
				end
			end
			for _, last in ipairs({ { "absent", present()[2] }, { "present", "attributes" } }) do
				f.observe(present(), present(), present(), last)
				helpers.assert_eq({ f.ports.primary_physical("/p") }, { nil, "unavailable" })
			end
		end)
	end)

	helpers.it("refuses an entry whose own inode is not reported, even when unchanged", function()
		with_ports(function(f)
			for _, missing in ipairs({ { dev = false }, { ino = false } }) do
				f.observe(present(missing), present(), present(), present(missing))
				helpers.assert_eq({ f.ports.primary_physical("/p") }, { nil, "unavailable" })
			end
			f.observe(present({ mode = "directory" }), present(), present(), present({ mode = "directory" }))
			helpers.assert_eq({ f.ports.primary_physical("/p") }, { nil, "unavailable" })
		end)
	end)
end

local function linked_primary_cases()
	helpers.it("identifies the regular file a linked primary leads to", function()
		with_ports(function(f)
			local link = { mode = "link", target = "/target" }
			local answers
			_G.hs = { fs = { attributes = function(path)
				helpers.assert_eq(path, "/p")
				local answer = table.remove(answers, 1)
				if answer == "raise" then error("stat raised") end
				-- A dangling link: the native call answers nil.
				if answer == "dangling" then return nil end
				return answer
			end } }
			--- One observation over two followed answers.
			local function follow(first, second)
				f.observe(present(link), present(link))
				answers = { first, second }
				return { f.ports.primary_physical("/p") }
			end
			local target = { mode = "file", dev = 7, ino = 8 }
			helpers.assert_eq(follow(target, target), { "7:8" })
			for _, answer in ipairs({
				"raise", "dangling", "text", { mode = "directory", dev = 7, ino = 8 }, { mode = "file", ino = 8 }, { mode = "file", dev = 7 },
			}) do
				helpers.assert_eq(follow(answer, target), { nil, "unavailable" })
				helpers.assert_eq(follow(target, answer), { nil, "unavailable" })
				helpers.assert_eq(follow(answer, answer), { nil, "unavailable" })
			end
			helpers.assert_eq(follow(target, { mode = "file", dev = 7, ino = 9 }), { nil, "unavailable" })
		end)
	end)

	helpers.it("cannot follow a link without the native attributes call", function()
		with_ports(function(f)
			for _, native in ipairs({ false, {}, { fs = {} }, { fs = { attributes = "text" } } }) do
				_G.hs = native or nil
				f.observe(present({ mode = "link" }), present({ mode = "link" }))
				helpers.assert_eq({ f.ports.primary_physical("/p") }, { nil, "unavailable" })
			end
		end)
	end)
end

helpers.describe("native adoption primary identity", function()
	primary_observation_cases()
	linked_primary_cases()
end)
