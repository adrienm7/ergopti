--- _shared/tests/lua/settings_migration/migrate_admission/permit_part.lua

--- ==============================================================================
--- MODULE: Migration Admission: What A Boot Leaves Behind
--- DESCRIPTION:
--- A read or publication permit lasts exactly as long as the call it serves, a
--- raise of the reader or the publisher stays a failure, and the last schema
--- judgement is reused.
--- ==============================================================================

local function register_leftovers(fx)
	local helpers, Engine, Writer, SourceOpen, TomlCodec = fx.helpers, fx.Engine, fx.Writer, fx.SourceOpen, fx.TomlCodec
	local STAMP, OLD, CURRENT, with_file, with_field = fx.STAMP, fx.OLD, fx.CURRENT, fx.with_file, fx.with_field
	local boot, refused, capture, read_check, ok_source = fx.boot, fx.refused, fx.capture, fx.read_check, fx.ok_source

	helpers.it("grants its own read only once", function()
		with_file(CURRENT, function(path)
			local open, nested = SourceOpen.open, {}
			with_field(SourceOpen, "open", function(target, ...)
				if target == path then nested[#nested + 1] = read_check(path) end
				return open(target, ...)
			end, function() helpers.assert_eq(boot(path).status, "current") end)
			helpers.assert_true(#nested > 0, "the boot read the file")
			for _, check in ipairs(nested) do helpers.assert_eq(check, false) end
		end)
	end)

	helpers.it("keeps no read permit after a read that was refused", function()
		with_file(CURRENT, function(path)
			refused(boot(path, { file_adapter = {}, publish = fx.quiet }),
				"the file could not be read (configuration schema reader admission refused)")
			helpers.assert_eq(read_check(path, fx.real_adapter), false)
		end)
	end)

	helpers.it("keeps no publication permit after a publication that was refused", function()
		with_file(OLD, function(path)
			local original, result = TomlCodec.decode_with_shapes, nil
			local backup = Engine.backup_path(path, 3, STAMP)
			local ok, detail = pcall(function()
				result = boot(path, { read = function(target)
					if target == backup then TomlCodec.decode_with_shapes = function(...) return original(...) end end
					return fx.read_bytes(target), "ok"
				end })
			end)
			TomlCodec.decode_with_shapes = original
			helpers.assert_true(ok, detail)
			refused(result, "publication failed: configuration schema admission refused")
			helpers.assert_eq(capture(path, ok_source(OLD), CURRENT, "publish"), false)
		end)
	end)

end

local function register_raises(fx)
	local helpers, Engine, Writer = fx.helpers, fx.Engine, fx.Writer
	local STAMP, OLD, CURRENT, with_file = fx.STAMP, fx.OLD, fx.CURRENT, fx.with_file
	local boot, refused = fx.boot, fx.refused

	--- Makes the next joined string raise once: the first thing the admission of
	--- a read or of a publication does is to join the path into its key, and no
	--- pcall of the writer covers it.
	local function raise_in_admission(value)
		local concat = table.concat
		table.concat = function()
			table.concat = concat
			error(value, 0)
		end
		return function() table.concat = concat end
	end

	helpers.it("reports a raise of the reader as an unreadable file", function()
		with_file(CURRENT, function(path)
			local restore = function() end
			local logger = { success = fx.quiet, error = fx.quiet,
				start = function() restore = raise_in_admission("disk gone") end }
			local ok, result = pcall(boot, path, { logger = logger })
			restore()
			helpers.assert_true(ok, result)
			refused(result, "the file could not be read (disk gone)")
		end)
	end)

	helpers.it("never takes a raise of the publisher for a publication", function()
		with_file(OLD, function(path)
			local backup, restore = Engine.backup_path(path, 3, STAMP), function() end
			local ok, result = pcall(boot, path, { read = function(target)
				if target == backup then restore = raise_in_admission(true) end
				return fx.read_bytes(target), "ok"
			end })
			restore()
			helpers.assert_true(ok, result)
			refused(result, "publication failed: true")
			helpers.assert_eq(fx.read_bytes(path), OLD)
		end)
	end)

	helpers.it("stops reading once the writer's reader was replaced", function()
		with_file(OLD, function(path)
			local TableUtil = require("core.text.engine.table_util")
			local sorted, reader = TableUtil.sorted_keys, Writer.read_classified
			local companions = { ["other.toml"] = path .. ".other" }
			TableUtil.sorted_keys = function(map, order)
				if map == companions then Writer.read_classified = function(...) return reader(...) end end
				return sorted(map, order)
			end
			local ok, result = pcall(boot, path, { companions = companions })
			TableUtil.sorted_keys, Writer.read_classified = sorted, reader
			helpers.assert_true(ok, result)
			refused(result, "the companion '" .. path .. ".other' could not be read (migration reader changed)")
		end)
	end)
end

local function register_reuse(fx)
	local helpers, TomlCodec, CURRENT = fx.helpers, fx.TomlCodec, fx.CURRENT

	--- How many times body calls the strict decoder.
	local function decodes(body)
		local decoder, count = rawget(TomlCodec, "decode_with_shapes"), 0
		-- A compiled trace would call no hook.
		if jit then jit.off(); jit.flush() end
		debug.sethook(function()
			if debug.getinfo(2, "f").func == decoder then count = count + 1 end
		end, "c")
		local ok, detail = pcall(body)
		debug.sethook()
		if jit then jit.on() end
		if not ok then error(detail, 0) end
		return count
	end

	helpers.it("decodes the same bytes once, however often it judges them", function()
		fx.with_file(CURRENT, function(path)
			helpers.assert_eq(fx.boot(path).status, "current")
			local check, edited = fx.read_check(path), CURRENT .. "other = 2\n"
			local function judge() helpers.assert_eq(check(edited, "ok"), true) end
			helpers.assert_eq({ decodes(judge), decodes(judge) }, { 1, 0 })
		end)
	end)
end

--- A boot that never obtained a writer must still answer an admission check.
local function register_without_writer(fx)
	local helpers, driver, ENGINE, WRITER, with_field = fx.helpers, fx.driver, fx.ENGINE, fx.WRITER, fx.with_field

	helpers.it("refuses a read, without raising, when the boot found no writer", function()
		local fresh
		with_field(package.loaded, ENGINE, nil, function() fresh = require(ENGINE) end)
		local path = "/virtual/no_writer/config.toml"
		local ran, detail = pcall(fresh.run, { path = path, driver = driver })
		helpers.assert_eq(ran, false)
		helpers.assert_true(tostring(detail):find("not issued by the constructor", 1, true) ~= nil, tostring(detail))
		local _, _, read_check = fresh.writer_admission_factory()
		with_field(package.loaded, WRITER, nil, function()
			helpers.assert_eq(read_check(path), false)
		end)
	end)
end

--- Registers the vectors in a driver suite.
--- @param fx table See fixture.lua.
return function(fx)
	fx.helpers.describe("migration admission: what a boot leaves behind", function()
		register_leftovers(fx)
		register_raises(fx)
		register_reuse(fx)
		register_without_writer(fx)
	end)
end
