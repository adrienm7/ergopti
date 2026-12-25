--- _shared/tests/lua/settings_migration/migrate_admission/run_part.lua

--- ==============================================================================
--- MODULE: Migration Run: On The Driver's Own Files
--- DESCRIPTION:
--- The backup, publication and refusals of a boot that migrates a real file.
--- ==============================================================================

local function register_publication(fx)
	local helpers, Engine, Writer, STAMP, OLD = fx.helpers, fx.Engine, fx.Writer, fx.STAMP, fx.OLD
	local CURRENT, read_bytes, write_bytes, with_file, quiet = fx.CURRENT, fx.read_bytes, fx.write_bytes, fx.with_file, fx.quiet
	local boot, refused, read_check = fx.boot, fx.refused, fx.read_check

	helpers.it("backs up and publishes on disk, then admits the result", function()
		with_file(OLD, function(path)
			local result = boot(path)
			helpers.assert_eq(result, { status = "migrated", read_only = false, from = 2, to = 3, content = CURRENT, previous = OLD,
				backup = Engine.backup_path(path, 3, STAMP), companions = {} })
			helpers.assert_eq(read_bytes(path), CURRENT)
			helpers.assert_eq(read_bytes(result.backup), OLD)
			helpers.assert_eq(Writer.read_classified(path), CURRENT)
		end)
	end)

	helpers.it("grants no later access when a seam answered the first read", function()
		with_file(OLD, function(path)
			local result = boot(path, { read = function(target) return read_bytes(target), "ok" end })
			helpers.assert_eq(result.status, "migrated")
			helpers.assert_eq(read_bytes(path), CURRENT)
			helpers.assert_eq(read_check(path), false)
			local content, status = Writer.read_classified(path)
			helpers.assert_nil(content)
			helpers.assert_eq(status, "error")
		end)
		for _, seam in ipairs({ "create_backup", "publish" }) do
			with_file(CURRENT, function(path)
				helpers.assert_eq(boot(path, { [seam] = quiet }).status, "current")
				helpers.assert_eq(read_check(path), false, seam)
			end)
		end
	end)

	helpers.it("stops before the backup when the file moved on", function()
		with_file(CURRENT, function(path)
			refused(boot(path, { read = function() return OLD, "ok" end }), "source changed before migration backup")
			helpers.assert_eq(read_bytes(path), CURRENT)
			helpers.assert_nil(read_bytes(Engine.backup_path(path, 3, STAMP)))
		end)
		with_file(nil, function(path)
			refused(boot(path, { read = function() return OLD, "ok" end }), "source changed before migration backup")
		end)
	end)

	helpers.it("never overwrites an earlier backup or a later edit", function()
		with_file(OLD, function(path)
			local backup = Engine.backup_path(path, 3, STAMP)
			write_bytes(backup, "earlier")
			refused(boot(path), "the backup '" .. backup .. "' could not be created: source changed before publication: ok")
			helpers.assert_eq(read_bytes(backup), "earlier")
			helpers.assert_eq(read_bytes(path), OLD)
		end)
		with_file(OLD, function(path)
			refused(boot(path, { create_backup = function(target, content)
				write_bytes(target, content)
				write_bytes(path, OLD .. "k = 1\n")
				return true
			end }), "publication failed: source changed before publication: ok")
			helpers.assert_eq(read_bytes(path), OLD .. "k = 1\n")
		end)
	end)
end

local function register_permit(fx)
	local helpers, Engine, TomlCodec, SourceOpen, STAMP = fx.helpers, fx.Engine, fx.TomlCodec, fx.SourceOpen, fx.STAMP
	local OLD, CURRENT, read_bytes, with_file, with_field = fx.OLD, fx.CURRENT, fx.read_bytes, fx.with_file, fx.with_field
	local boot, boot_renaming, refused, capture, ok_source = fx.boot, fx.boot_renaming, fx.refused, fx.capture, fx.ok_source

	helpers.it("spends its publication permit once", function()
		with_file(OLD, function(path)
			local second
			local result = boot_renaming(path, function(rename, from, to)
				second = { capture(path, ok_source(OLD), CURRENT, "publish") }
				return rename(from, to)
			end)
			helpers.assert_eq(result.status, "migrated")
			helpers.assert_eq(second, { false })
		end)
	end)

	helpers.it("withdraws the permit when its owner changes before the file is replaced", function()
		with_file(OLD, function(path)
			local original, open, result = TomlCodec.decode_with_shapes, SourceOpen.open, nil
			with_field(SourceOpen, "open", function(target, ...)
				-- The first read of the file once its backup exists is the publisher's own.
				if target == path and read_bytes(Engine.backup_path(path, 3, STAMP)) then
					TomlCodec.decode_with_shapes = function(...) return original(...) end
				end
				return open(target, ...)
			end, function() result = boot(path) end)
			TomlCodec.decode_with_shapes = original
			refused(result, "publication failed: publication admission refused")
			helpers.assert_eq(read_bytes(path), OLD)
		end)
	end)
end

local function register_publication_checks(fx)
	local helpers, driver, OLD, CURRENT, NEWER = fx.helpers, fx.driver, fx.OLD, fx.CURRENT, fx.NEWER
	local read_bytes, write_bytes, with_file, with_field, quiet = fx.read_bytes, fx.write_bytes, fx.with_file, fx.with_field, fx.quiet
	local boot, boot_renaming, refused, read_check = fx.boot, fx.boot_renaming, fx.refused, fx.read_check

	helpers.it("checks what the publication left on the disk", function()
		with_file(OLD, function(path)
			refused(boot_renaming(path, function(rename, from, to)
				local renamed = rename(from, to)
				write_bytes(path, CURRENT .. "k = 1\n")
				return renamed
			end), "native migration did not publish its exact candidate")
		end)
		with_file(OLD, function(path)
			refused(boot_renaming(path, function(rename, from, to)
				local renamed = rename(from, to)
				os.remove(path)
				return renamed
			end), "native migration did not publish its exact candidate")
		end)
		with_file(OLD, function(path)
			refused(boot_renaming(path, function() return false, "locked" end), "publication failed: rename failed: locked")
			helpers.assert_eq(read_bytes(path), OLD)
		end)
	end)

	-- Only Linux names its stages through an owner that can refuse by raising.
	if driver == "linux" then helpers.it("reports a raise of the publisher as a failed publication", function()
		with_file(OLD, function(path)
			local StageOwner = require("core.lifecycle.engine.stage_owner")
			local stage_path, result = StageOwner.stage_path, nil
			with_field(StageOwner, "stage_path", function(target)
				if target == path then error("no stage", 0) end
				return stage_path(target)
			end, function() result = boot(path) end)
			refused(result, "publication failed: no stage")
		end)
	end) end

	helpers.it("checks the file once more before it admits it", function()
		for _, source in ipairs({ CURRENT, OLD }) do
			with_file(source, function(path)
				local logger = { start = quiet, error = quiet, success = function() write_bytes(path, NEWER) end }
				refused(boot(path, { logger = logger }), "fresh native source is not current before runtime admission")
				helpers.assert_eq(read_check(path), false)
			end)
		end
	end)
end

local function register_owner_and_options(fx)
	local helpers, driver, Engine, TomlCodec, SourceOpen = fx.helpers, fx.driver, fx.Engine, fx.TomlCodec, fx.SourceOpen
	local STAMP, OLD, CURRENT, registry_of, read_bytes = fx.STAMP, fx.OLD, fx.CURRENT, fx.registry_of, fx.read_bytes
	local with_file, with_field, quiet, boot, refused = fx.with_file, fx.with_field, fx.quiet, fx.boot, fx.refused

	helpers.it("stops when its owner changes at any stage of the boot", function()
		local original = TomlCodec.decode_with_shapes
		local function change() TomlCodec.decode_with_shapes = function(...) return original(...) end end
		local function stopped(changes, detail)
			with_file(CURRENT, function(path)
				local ok, result = pcall(boot, path, changes(path))
				TomlCodec.decode_with_shapes = original
				helpers.assert_eq(ok, true)
				refused(result, detail)
			end)
		end
		stopped(function() return { logger = { start = change, success = quiet, error = quiet } } end,
			"config admission owner changed before registry read")
		stopped(function() return { logger = { start = quiet, success = change, error = quiet } } end,
			"config admission owner changed during boot")
		with_file(CURRENT, function(path)
			local result
			local open = SourceOpen.open
			with_field(SourceOpen, "open", function(target, ...)
				if target == path then change() end
				return open(target, ...)
			end, function() result = boot(path) end)
			TomlCodec.decode_with_shapes = original
			refused(result, "the file could not be read (config admission owner changed during read)")
		end)
		with_file(CURRENT, function(path)
			local options = { path = path, driver = driver, logger = { start = quiet, success = quiet, error = quiet },
				registry_loader = function() change(); return registry_of() end }
			local ok, result = pcall(Engine.run, options)
			TomlCodec.decode_with_shapes = original
			helpers.assert_eq(ok, true)
			refused(result, "config admission owner changed during boot")
		end)
	end)

	helpers.it("keeps the options it was called with", function()
		with_file(OLD, function(path)
			local options = { path = path, driver = driver, registry = registry_of(), stamp = STAMP }
			options.logger = { success = quiet, error = quiet, start = function()
				options.path, options.stamp, options.publish = "/virtual/other.toml", "other", quiet
			end }
			helpers.assert_eq(Engine.run(options).status, "migrated")
			helpers.assert_eq(read_bytes(path), CURRENT)
			helpers.assert_eq(read_bytes(Engine.backup_path(path, 3, STAMP)), OLD)
		end)
	end)
end

--- Registers the vectors in a driver suite.
--- @param fx table See fixture.lua.
return function(fx)
	fx.helpers.describe("migration run: on the driver's own files", function()
		register_publication(fx)
		register_permit(fx)
		register_publication_checks(fx)
		register_owner_and_options(fx)
	end)
end
