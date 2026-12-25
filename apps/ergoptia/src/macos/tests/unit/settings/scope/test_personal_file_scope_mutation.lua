--- tests/unit/settings/scope/test_personal_file_scope_mutation.lua

--- ==============================================================================
--- MODULE: Personal File Scope Binding, Each Lost Capability
--- DESCRIPTION:
--- A bound callback answers true only while the registry binding, the
--- configured root, the source cohort and the file are all still the ones it
--- captured. Starting from one admitted binding, every case breaks exactly one
--- of them. The real shared policy and descriptors decide.
--- ==============================================================================

local helpers = require("tests.helpers")
local Files = require("hotstrings.engine.catalogue.personal_files")

local TARGET = "settings.engine.scope.personal_file_scope"
local OWNED = {
	TARGET, "core.fs.adapters.file_system", "settings.engine.paths", "hotstrings.engine.catalogue.personal_hotstrings",
}

--- Builds one admitted cohort of two sources and binds the first.
--- @param body function Receives the context; f.bind() returns a fresh check.
local function with_binding(body)
	helpers.with_fresh_modules(OWNED, function()
		local f = { root = "/cfg/hotstrings/", reads = {}, live = { true, true }, bindings = {} }
		f.attributes = {
			["/cfg/hotstrings/one.toml"] = { mode = "file", dev = 1, ino = 1 },
			["/cfg/hotstrings/sub/two.toml"] = { mode = "file", dev = 1, ino = 2 },
		}
		package.loaded["core.fs.adapters.file_system"] = {
			path_status = function(path)
				local attributes = f.attributes[path]
				return f.status or (attributes and "present" or "absent"), attributes
			end,
			read_with_status = function(path)
				f.reads[#f.reads + 1] = path
				if f.on_read then f.on_read() end
				return f.content, f.read_status
			end,
		}
		package.loaded["settings.engine.paths"] = { get = function(key)
			helpers.assert_eq(key, "PersonalHotstringsDir")
			return f.root
		end }
		package.loaded["hotstrings.engine.catalogue.personal_hotstrings"] = { adoption_current = function(selected)
			f.adoption_asked = selected
			return f.adopted
		end }
		f.content, f.read_status, f.adopted = "bytes", "ok", true
		local one, two = Files.describe({ "one.toml" }), Files.describe({ "sub", "two.toml" })
		f.records = {
			{ name = "personal_one", path = "/cfg/hotstrings/one.toml", personal_source = one },
			{ name = "personal_two", path = "/cfg/hotstrings/sub/two.toml", personal_source = two },
		}
		for _, record in ipairs(f.records) do
			f.bindings[record.name] = { path = record.path, source = { id = record.personal_source.id },
				current = function() return f.live[record.name] ~= false and (f.current_answer or true) end }
		end
		f.ctx = {
			personal_root = "/cfg/hotstrings",
			personal_files = { f.records[1], f.records[2], { name = "bundled", path = "/app/bundled.toml" } },
			keymap = { personal_file_scope_binding = function(name) return f.bindings[name] end },
		}
		f.bind = function() return require(TARGET).bind(f.ctx, f.records[1]) end
		body(f)
	end)
end

local function binding_cases()
	helpers.it("admits the captured binding and reads its own file once", function()
		with_binding(function(f)
			local check = f.bind()
			helpers.assert_eq(f.reads, {}, "binding does no file work")
			helpers.assert_eq(check(), true)
			helpers.assert_eq(f.reads, { "/cfg/hotstrings/one.toml" })
			helpers.assert_nil(f.adoption_asked, "a legacy owner has no adoption record")
			for _, root in ipairs({ "/cfg/hotstrings", "/cfg/hotstrings//" }) do
				f.root = root
				helpers.assert_eq(check(), true)
			end
			f.root = "/cfg/hotstrings/"
			f.ctx.personal_files = nil
			helpers.assert_eq(check(), false, "a cohort without the source admits nothing")
		end)
	end)

	helpers.it("refuses a record that is no complete personal source", function()
		with_binding(function(f)
			local complete = f.records[1]
			local Scope = require(TARGET)
			for _, field in ipairs({ "personal_source", "name", "path" }) do
				local record = { personal_source = complete.personal_source, name = complete.name, path = complete.path }
				helpers.assert_eq(Scope.bind(f.ctx, record)(), true)
				record[field] = 7
				helpers.assert_eq(Scope.bind(f.ctx, record)(), false, field)
			end
			helpers.assert_eq(Scope.bind(f.ctx, nil)(), false)
			helpers.assert_eq(Scope.bind(f.ctx, "record")(), false)
		end)
	end)

	helpers.it("refuses without a live registry binding", function()
		with_binding(function(f)
			local native = f.ctx.keymap
			for _, keymap in ipairs({ false, "keymap", {}, { personal_file_scope_binding = "text" } }) do
				f.ctx.keymap = keymap
				helpers.assert_eq(f.bind()(), false)
			end
			f.ctx.keymap = nil
			helpers.assert_eq(f.bind()(), false)
			f.ctx.keymap = native
			local binding = f.bindings.personal_one
			f.bindings.personal_one = { path = binding.path, source = binding.source }
			helpers.assert_eq(f.bind()(), false)
			f.bindings.personal_one = nil
			helpers.assert_eq(f.bind()(), false)
			f.bindings.personal_one = binding
			f.current_answer = "current"
			helpers.assert_eq(f.bind()(), false)
			helpers.assert_eq(f.reads, {})
		end)
	end)
end

local function identity_cases()
	helpers.it("refuses another configured root", function()
		with_binding(function(f)
			local check = f.bind()
			for _, root in ipairs({ "/other/hotstrings/", 7 }) do
				f.root = root
				helpers.assert_eq(check(), false)
			end
			f.root = "/cfg/hotstrings/"
			for _, root in ipairs({ "/other/hotstrings", false }) do
				f.ctx.personal_root = root
				helpers.assert_eq(check(), false, "the menu was built for another root")
			end
			-- Not even a root that is the same non-text value on both sides.
			f.root, f.ctx.personal_root = 7, 7
			helpers.assert_eq(check(), false)
		end)
	end)

	helpers.it("asks the adoption owner about a canonical source identity", function()
		with_binding(function(f)
			local id = f.records[1].personal_source.id
			f.bindings[id], f.records[1].name = f.bindings.personal_one, id
			local check = f.bind()
			helpers.assert_eq(check(), true)
			helpers.assert_eq(f.adoption_asked, { source = f.records[1].personal_source, owner = id, path = f.records[1].path })
			f.adopted = "adopted"
			helpers.assert_eq(check(), false)
		end)
	end)
end

local function cohort_cases()
	helpers.it("refuses a cohort it cannot identify file by file", function()
		with_binding(function(f)
			local check = f.bind()
			local two = f.attributes["/cfg/hotstrings/sub/two.toml"]
			local function broken(field, value)
				local native = two[field]
				two[field] = value
				helpers.assert_eq(check(), false, field)
				two[field] = native
			end
			broken("mode", "link")
			broken("dev", nil)
			broken("ino", nil)
			broken("ino", 1)
			f.attributes["/cfg/hotstrings/sub/two.toml"] = "attributes"
			helpers.assert_eq(check(), false)
			f.attributes["/cfg/hotstrings/sub/two.toml"] = nil
			helpers.assert_eq(check(), false)
			f.attributes["/cfg/hotstrings/sub/two.toml"] = two
			f.status = "error"
			helpers.assert_eq(check(), false)
			f.status = nil
			f.records[2].path = "/cfg/hotstrings/elsewhere.toml"
			helpers.assert_eq(check(), false)
			f.records[2].path = "/cfg/hotstrings/sub/two.toml"
			local source = f.records[2].personal_source
			f.records[2].personal_source = { id = source.id }
			helpers.assert_eq(check(), false)
			f.records[2].personal_source = source
			two.dev = 2
			two.ino = 1
			helpers.assert_eq(check(), true, "the same inode number on another device is another file")
			two.dev, two.ino = 11, 2
			f.attributes["/cfg/hotstrings/one.toml"].ino = 12
			helpers.assert_eq(check(), true, "1:12 and 11:2 are two files")
			helpers.assert_eq(#f.reads, 2, "only the admitted cohort reaches the file")
		end)
	end)
end

local function ownership_cases()
	helpers.it("refuses a legacy group two sources share", function()
		with_binding(function(f)
			local check = f.bind()
			f.records[2].name = "personal_one"
			helpers.assert_eq(check(), false)
			f.records[2].name = "personal_two"
			helpers.assert_eq(check(), true)
		end)
	end)

	helpers.it("refuses a registry that now answers another source for the owner", function()
		with_binding(function(f)
			local check = f.bind()
			local captured = f.bindings.personal_one
			for _, answer in ipairs({
				"binding", { path = "/other.toml", source = captured.source }, { path = captured.path, source = { id = "other" } },
			}) do
				f.bindings.personal_one = answer
				helpers.assert_eq(check(), false)
			end
			f.bindings.personal_one = nil
			helpers.assert_eq(check(), false)
			f.bindings.personal_one = captured
			helpers.assert_eq(check(), true)
		end)
	end)

	helpers.it("refuses a captured binding of another path or source", function()
		with_binding(function(f)
			local captured = f.bindings.personal_one
			for _, stale in ipairs({ { path = "/other.toml", source = captured.source }, { path = captured.path, source = { id = "other" } } }) do
				stale.current = captured.current
				f.bindings.personal_one = stale
				local check = f.bind()
				-- The registry has moved on; only the captured binding is stale.
				f.bindings.personal_one = captured
				helpers.assert_eq(check(), false)
				helpers.assert_eq(f.reads, {})
			end
		end)
	end)

	helpers.it("refuses an unread file and a binding lost during the read", function()
		with_binding(function(f)
			local check = f.bind()
			f.content = nil
			helpers.assert_eq(check(), false)
			f.content, f.read_status = "bytes", "too_large"
			helpers.assert_eq(check(), false)
			f.read_status = "ok"
			f.on_read = function() f.live.personal_one = false end
			helpers.assert_eq(check(), false)
			f.on_read, f.live.personal_one = nil, nil
			helpers.assert_eq(check(), true)
		end)
	end)
end

helpers.describe("personal file scope admission", function()
	binding_cases()
	identity_cases()
	cohort_cases()
	ownership_cases()
end)
