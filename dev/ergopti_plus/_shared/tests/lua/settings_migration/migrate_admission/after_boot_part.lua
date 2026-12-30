--- _shared/tests/lua/settings_migration/migrate_admission/after_boot_part.lua

--- ==============================================================================
--- MODULE: Migration Admission: After A Boot
--- DESCRIPTION:
--- What an admitted file may read and publish, and what withdraws the admission.
--- ==============================================================================

local function register_schema_admission(fx)
	local helpers, Engine, real_adapter, OLD, CURRENT = fx.helpers, fx.Engine, fx.real_adapter, fx.OLD, fx.CURRENT
	local NEWER, UNSTAMPED, registry_of, with_file, boot = fx.NEWER, fx.UNSTAMPED, fx.registry_of, fx.with_file, fx.boot
	local capture, read_check, ok_source, native_owner = fx.capture, fx.read_check, fx.ok_source, fx.native_owner

	helpers.it("says nothing about a file it never booted", function()
		helpers.assert_nil(read_check("/virtual/never.toml"))
		helpers.assert_nil((capture("/virtual/never.toml", ok_source(CURRENT), CURRENT, "publish")))
	end)

	helpers.it("reads only what is at this build's schema", function()
		with_file(CURRENT, function(path)
			helpers.assert_eq(boot(path).status, "current")
			for _, adapter in ipairs({ false, real_adapter }) do
				local check = read_check(path, adapter or nil)
				helpers.assert_eq(check(CURRENT, "ok"), true)
				helpers.assert_eq(check(nil, "absent"), true)
				for _, content in ipairs({ NEWER, OLD, UNSTAMPED, "[a\n", "", "_meta = 3\n", "[[_meta]]\nschema_version = 3\n",
					"[_meta]\nschema_version = \"3\"\n" }) do helpers.assert_eq(check(content, "ok"), false, content) end
				helpers.assert_eq(check(CURRENT, "error"), false)
				helpers.assert_eq(check(nil, "ok"), false)
			end
		end)
	end)

	helpers.it("publishes from one current image to another", function()
		with_file(CURRENT, function(path)
			boot(path)
			local next_image = CURRENT .. "k = 1\n"
			local admitted, snapshot = capture(path, ok_source(CURRENT), next_image, "publish")
			helpers.assert_eq(admitted(), true)
			helpers.assert_eq(snapshot, ok_source(CURRENT))
			helpers.assert_eq(capture(path, ok_source(CURRENT), nil, "remove")(), true)
			helpers.assert_eq(capture(path, { status = "absent" }, CURRENT, "publish")(), true)
			for _, case in ipairs({ { ok_source(OLD), CURRENT }, { ok_source(CURRENT), OLD }, { ok_source(CURRENT), UNSTAMPED },
				{ { status = "absent" }, UNSTAMPED }, { { status = "error" }, CURRENT }, { {}, CURRENT }, { ok_source(OLD) } }) do
				helpers.assert_eq((capture(path, case[1], case[2], "publish")), false)
			end
			helpers.assert_eq((capture(path, ok_source(CURRENT), next_image, "publish", native_owner())), false)
			-- A later boot retires what an earlier one admitted.
			local check = read_check(path)
			boot(path)
			helpers.assert_eq(admitted(), false)
			helpers.assert_eq(check(CURRENT, "ok"), false)
		end)
	end)

	helpers.it("lets an existing file stay unstamped once older steps are gone, never a new one", function()
		with_file(UNSTAMPED, function(path)
			helpers.assert_eq(boot(path, { registry = registry_of(true) }).status, "current")
			helpers.assert_eq(read_check(path)(UNSTAMPED, "ok"), true)
			helpers.assert_eq(read_check(path)("[_meta]\nkept = 1\n", "ok"), true)
			helpers.assert_eq(read_check(path)("_meta = 5\n", "ok"), false)
			helpers.assert_eq(read_check(path)("_meta = [5]\n", "ok"), false)
			helpers.assert_eq(capture(path, ok_source(UNSTAMPED), UNSTAMPED .. "k = 1\n", "publish")(), true)
			helpers.assert_eq((capture(path, { status = "absent" }, UNSTAMPED, "publish")), false)
			helpers.assert_eq(capture(path, { status = "absent" }, CURRENT, "publish")(), true)
			-- The same bytes under a chain that still starts at the unstamped version.
			with_file(UNSTAMPED, function(other)
				helpers.assert_eq(boot(other).status, "migrated")
			end)
		end)
	end)

	helpers.it("judges the same bytes again for another schema", function()
		with_file(UNSTAMPED, function(path)
			boot(path, { registry = registry_of(true) })
			helpers.assert_eq(read_check(path)(UNSTAMPED, "ok"), true)
			with_file(UNSTAMPED, function(other) helpers.assert_eq(boot(other).status, "migrated") end)
		end)
		with_file(OLD, function(path)
			local older = assert(Engine.validate_registry({ registry = { current_version = 2, unstamped_version = 2 } }))
			helpers.assert_eq(boot(path, { registry = older }).status, "current")
			helpers.assert_eq(boot(path).status, "migrated")
		end)
	end)
end

local function register_path_and_owner(fx)
	local helpers, Engine, Writer, TomlCodec, ADAPTER = fx.helpers, fx.Engine, fx.Writer, fx.TomlCodec, fx.ADAPTER
	local WRITER, ENGINE, CURRENT, NEWER, METHODS = fx.WRITER, fx.ENGINE, fx.CURRENT, fx.NEWER, fx.METHODS
	local with_file, with_field, quiet, boot, capture = fx.with_file, fx.with_field, fx.quiet, fx.boot, fx.capture
	local read_check, ok_source, native_owner = fx.read_check, fx.ok_source, fx.native_owner

	helpers.it("knows the file by its path alone, and refuses dotted spellings of it", function()
		with_file(CURRENT, function(path)
			boot(path)
			local folder, name = path:match("^(.*/)([^/]+)$")
			helpers.assert_eq(type(read_check(folder .. "/" .. name)), "function")
			for _, spelling in ipairs({ folder .. "./" .. name, folder .. "x/../" .. name, folder .. "x/y/../../" .. name, "/x/.." .. path }) do
				helpers.assert_eq(read_check(spelling), false, spelling)
				helpers.assert_eq((capture(spelling, ok_source(CURRENT), CURRENT, "publish")), false, spelling)
			end
			for _, spelling in ipairs({ path:sub(2), folder:sub(1, -2) .. name, "/.." .. path, folder .. "../" .. name, path .. "/x", "/x/../.." .. path,
				"/../.." .. path, "/../../x" .. path }) do
				helpers.assert_nil(read_check(spelling), spelling)
			end
		end)
		-- Leading « .. » segments stay: each one names another folder.
		with_file(CURRENT, function(path)
			boot(path)
			helpers.assert_nil(read_check("/../x/.." .. path))
		end)
	end)

	helpers.it("stops for good when a method, a module or the writer changed", function()
		local owner = native_owner()
		with_field(package.loaded, ADAPTER, owner, function()
			with_file(CURRENT, function(path)
				helpers.assert_eq(boot(path).status, "current")
				local admitted = capture(path, ok_source(CURRENT), CURRENT, "publish")
				local check = read_check(path)
				local function live(expected, label)
					helpers.assert_eq(admitted(), expected, label)
					helpers.assert_eq(check(CURRENT, "ok"), expected, label)
					if expected then
						helpers.assert_eq(type(read_check(path)), "function", label)
					else
						helpers.assert_eq(read_check(path), false, label)
						helpers.assert_eq((capture(path, ok_source(CURRENT), CURRENT, "publish")), false, label)
					end
				end
				live(true, "at first")
				local replaced = { { package.loaded, ADAPTER, native_owner() }, { TomlCodec, "decode_with_shapes", quiet },
					{ package.loaded, ENGINE, {} }, { package.loaded, WRITER, {} }, { Engine, "writer_admission_factory", quiet },
					{ Writer, "read_classified", quiet }, { Writer, "publish_if_unchanged", quiet },
					{ Writer, "preparation_admission", quiet }, { owner, "configuration_ports", quiet } }
				for _, name in ipairs(METHODS) do replaced[#replaced + 1] = { owner, name, quiet } end
				for _, change in ipairs(replaced) do
					with_field(change[1], change[2], change[3], function() live(false, change[2]) end)
					live(true, change[2] .. " put back")
				end
			end)
		end)
	end)

	helpers.it("does not follow a writer loaded again after the boot", function()
		with_file(CURRENT, function(path)
			boot(path)
			with_field(package.loaded, WRITER, nil, function()
				helpers.assert_nil(Engine.read_only_reason(path))
				helpers.assert_true(package.loaded[WRITER] ~= nil and package.loaded[WRITER] ~= Writer, "a second writer is loaded")
				helpers.assert_eq(read_check(path), false)
			end)
			helpers.assert_eq(type(read_check(path)), "function")
		end)
		-- A path the present writer may write has no read-only cause.
		with_file(NEWER, function(path)
			boot(path)
			helpers.assert_eq(Engine.read_only_status(path), "newer")
			with_field(package.loaded, WRITER, nil, function() helpers.assert_nil(Engine.read_only_status(path)) end)
			helpers.assert_eq(Engine.read_only_status(path), "newer")
		end)
	end)
end

local function register_refused_images(fx)
	local helpers, TomlCodec, CURRENT, NEWER, with_file = fx.helpers, fx.TomlCodec, fx.CURRENT, fx.NEWER, fx.with_file
	local with_field, quiet, boot, capture, read_check = fx.with_field, fx.quiet, fx.boot, fx.capture, fx.read_check
	local ok_source = fx.ok_source

	helpers.it("reads back only the refused image of a file at another version", function()
		for _, source in ipairs({ NEWER, "[_meta]\nschema_version = true\n" }) do
			with_file(source, function(path)
				helpers.assert_eq(boot(path).read_only, true)
				local check = read_check(path)
				helpers.assert_eq(check(source, "ok"), true)
				helpers.assert_eq(check(source, "error"), false)
				helpers.assert_eq(check(CURRENT, "ok"), false)
				helpers.assert_eq((capture(path, ok_source(source), source, "publish")), false)
				with_field(TomlCodec, "decode_with_shapes", quiet, function() helpers.assert_eq(check(source, "ok"), false) end)
			end)
		end
		-- Neither an unreadable image nor one a seam gave is lent.
		with_file("[a\n", function(path)
			boot(path)
			helpers.assert_eq(read_check(path), false)
		end)
		with_file(NEWER, function(path)
			boot(path, { read = function() return NEWER, "ok" end })
			helpers.assert_eq(read_check(path), false)
		end)
	end)
end

--- Registers the vectors in a driver suite.
--- @param fx table See fixture.lua.
return function(fx)
	fx.helpers.describe("migration admission: after a boot", function()
		register_schema_admission(fx)
		register_path_and_owner(fx)
		register_refused_images(fx)
	end)
end
