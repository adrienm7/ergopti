--- tests/unit/hotstrings/engine/common/personal/test_descriptor_admission.lua

--- ==============================================================================
--- MODULE: Personal File Identities (Linux)
--- DESCRIPTION:
--- Which names are a writer's backup copy, which filename components get an
--- identity, and which identities and descriptors are refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Files = require("hotstrings.engine.catalogue.personal_files")

local function hex(text)
	return (text:gsub(".", function(byte) return string.format("%02x", byte:byte()) end))
end

local function refused(components, reason)
	local ok, err = pcall(Files.describe, components)
	helpers.assert_eq(ok, false, "refused: " .. reason)
	helpers.assert_true(tostring(err):find(reason, 1, true) ~= nil, tostring(err))
end

helpers.describe("personal files: the backup copies writers leave (hotstrings-personal)", function()
	helpers.it("recognizes a numbered copy, however short its number", function()
		helpers.assert_eq(Files.is_backup("a.backup-1.toml"), true)
		helpers.assert_eq(Files.is_backup("dir/a.backup-20260101-12.TOML"), true)
	end)

	helpers.it("loads a file whose name only looks like a copy", function()
		for _, name in ipairs({ "a.backu2-3.toml", "a.backup-1x.toml", "a.backup-.toml", ".backup-1.toml",
			".toml", "", "dir/", "a.backup-1.txt" }) do
			helpers.assert_eq(Files.is_backup(name), false, name)
		end
		helpers.assert_eq(Files.is_backup(nil), false)
	end)
end)

helpers.describe("personal files: identities (hotstrings-personal)", function()
	helpers.it("labels a file by its folders and its name", function()
		local descriptor = Files.describe({ "work", "mail.toml" })
		helpers.assert_eq(descriptor.label, "work / mail")
		helpers.assert_eq(descriptor.id, "personal-file:" .. hex("work") .. ":" .. hex("mail.toml"))
	end)

	helpers.it("keeps apart two paths that spell the same letters", function()
		local first = Files.describe({ "ab", "c.toml" })
		local second = Files.describe({ "a", "bc.toml" })
		helpers.assert_eq(second.label, "a / bc")
		helpers.assert_true(first.id ~= second.id, "two files, two identities")
	end)

	helpers.it("refuses what is not a list of filenames", function()
		refused(nil, "invalid personal-file components")
		refused("a.toml", "invalid personal-file components")
		refused({}, "invalid personal-file components")
		refused({ "a", "c", nil, "b.toml" }, "sparse personal-file components")
		refused({ "a.txt" }, "personal source is not a TOML filename")
	end)

	helpers.it("refuses a component that is no filename", function()
		for _, component in ipairs({ "", ".", "..", "a/b", "/b", "a\0b", "\0b", "\255" }) do
			refused({ component, "c.toml" }, "invalid personal-file component")
		end
		refused({ 1, "c.toml" }, "invalid personal-file component")
	end)
end)

helpers.describe("personal files: forged identities (hotstrings-personal)", function()
	local name = hex("a.toml")

	helpers.it("decodes the identity it wrote", function()
		helpers.assert_eq(Files.components("personal-file:" .. name)[1], "a.toml")
	end)

	helpers.it("refuses every other spelling", function()
		for _, id in ipairs({ "personal-file:", "personal-file::" .. name, "personal-file:" .. name .. ":",
			"personal-file:" .. hex("d") .. "::" .. name, "personal-file:" .. name:upper(),
			"personal-file:" .. hex("..") .. ":" .. name, name }) do
			helpers.assert_nil(Files.components(id), id)
		end
		helpers.assert_nil(Files.components(nil))
	end)

	helpers.it("admits a descriptor with its three fields only", function()
		local descriptor = Files.describe({ "a.toml" })
		helpers.assert_eq(Files.is_descriptor(descriptor), true)
		helpers.assert_eq(Files.is_descriptor(nil), false)
		for _, field in ipairs({ "id", "components", "label" }) do
			local partial = Files.describe({ "a.toml" })
			partial[field] = nil
			helpers.assert_eq(Files.is_descriptor(partial), false, "without " .. field)
		end
		descriptor.path = "/elsewhere"
		helpers.assert_eq(Files.is_descriptor(descriptor), false)
	end)

	helpers.it("copies nothing from a borrowed label", function()
		local forged = Files.describe({ "a.toml" })
		forged.label = "another"
		local ok, err = pcall(Files.copy, forged)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("invalid personal-file descriptor", 1, true) ~= nil, tostring(err))
	end)
end)
