// tools/test/tools-codegen/helpers/flatpak-recipes.cjs

/**
 * ==============================================================================
 * MODULE: Expected Flatpak Recipes
 * DESCRIPTION:
 * The Flatpak modules the Linux native runtime generator must write.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');

const RECIPES = {
	'network-luv': {
		'config-opts': [
			'-DCMAKE_INSTALL_LIBDIR=lib',
			'-DLUA_BUILD_TYPE=System',
			'-DWITH_LUA_ENGINE=LuaJIT',
			'-DBUILD_MODULE=ON',
			'-DBUILD_SHARED_LIBS=OFF',
			'-DBUILD_STATIC_LIBS=OFF',
			'-DWITH_SHARED_LIBUV=OFF'
		],
		'post-install': ['test -f /app/lib/lua/5.1/luv.so']
	},
	'network-schemas': {
		'config-opts': ['--libdir=lib', '-Dintrospection=false'],
		'post-install': ['glib-compile-schemas /app/share/glib-2.0/schemas']
	},
	'network-krb5': {
		'build-commands': [
			'cd src && autoreconf --verbose --force --install',
			'cd src && ./configure --prefix=/app --disable-static --disable-rpath --without-system-verto',
			'make -C src',
			'make -C src install'
		],
		'post-install': [
			'test -x /app/bin/krb5-config',
			'test -f /app/lib/libgssapi_krb5.so',
			'test -f /app/include/gssapi/gssapi.h',
			'test "$(pkg-config --variable=prefix mit-krb5-gssapi)" = /app',
			'/app/bin/krb5-config --libs gssapi'
		],
		cleanup: [
			'/sbin',
			'/bin/kadmin',
			'/bin/kinit',
			'/bin/ktutil',
			'/bin/sclient',
			'/bin/sim_client',
			'/bin/uuclient',
			'/bin/gss-client',
			'/bin/compile_et',
			'/bin/krb5-config',
			'/share/examples',
			'/share/et',
			'/lib/krb5/plugins/kdb',
			'/lib/krb5/plugins/preauth/otp.so',
			'/lib/krb5/plugins/preauth/test.so',
			'/lib/libgssrpc.so*',
			'/lib/libkadm5*',
			'/lib/libkdb5.so*',
			'/lib/libkrad.so*'
		]
	},
	'network-curl': {
		'config-opts': [
			'-DCMAKE_INSTALL_LIBDIR=lib',
			'-DBUILD_CURL_EXE=ON',
			'-DBUILD_SHARED_LIBS=ON',
			'-DBUILD_TESTING=OFF',
			'-DCURL_USE_OPENSSL=ON',
			'-DCURL_USE_GSSAPI=ON',
			'-DGSS_ROOT_DIR=/app'
		],
		'post-install': [
			'test -x /app/bin/curl',
			"features=$(/app/bin/curl --disable --version) && printf '%s\\n' \"$features\" | grep -Eq '^Features: (.* )?GSS-API( |$)' && printf '%s\\n' \"$features\" | grep -Eq '^Features: (.* )?SPNEGO( |$)'"
		]
	},
	'network-duktape': {
		'build-commands': [
			"test \"$(grep -c '\\$(DUKTAPE_SRCDIR)/duktape\\.c$' Makefile.sharedlibrary)\" -eq 2 && sed -i 's|\\$(DUKTAPE_SRCDIR)/duktape\\.c$|$(DUKTAPE_SRCDIR)/duktape.c -lm|' Makefile.sharedlibrary",
			'make -f Makefile.sharedlibrary INSTALL_PREFIX=/app',
			'make -f Makefile.sharedlibrary INSTALL_PREFIX=/app install'
		],
		cleanup: ['/lib/libduktaped.so*']
	},
	'network-libproxy': {
		'config-opts': [
			'--libdir=lib',
			'-Ddocs=false',
			'-Dtests=false',
			'-Dvapi=false',
			'-Dintrospection=false',
			'-Dconfig-xdp=true',
			'-Dpacrunner-duktape=true',
			'-Dcurl=true'
		]
	},
	'network-gio-proxy': {
		'config-opts': [
			'--libdir=lib',
			'-Dlibproxy=enabled',
			'-Dgnome_proxy=disabled',
			'-Dgnutls=enabled',
			'-Denvironment_proxy=disabled',
			'-Dinstalled_tests=false'
		]
	},
	'owned-luafilesystem': {
		'build-commands': [
			`gcc -O2 -shared -fPIC -I/app/include/luajit-2.1 ${path.posix.join('src', 'lfs.c')} -o lfs.so`,
			'install -Dm755 lfs.so /app/lib/lua/5.1/lfs.so'
		]
	},
	'owned-luaposix': {
		'build-commands': [
			'/app/bin/luajit build-aux/luke LUA_INCDIR=/app/include/luajit-2.1',
			'/app/bin/luajit build-aux/luke install INST_LIBDIR=/app/lib/lua/5.1 INST_LUADIR=/app/share/lua/5.1'
		],
		'post-install': [
			'test -f /app/lib/lua/5.1/posix/sys/stat.so',
			'test -f /app/share/lua/5.1/posix/init.lua'
		]
	},
	'owned-sqlite3': {
		'build-commands': [
			'gcc -O2 -DSQLITE_THREADSAFE=0 -DSQLITE_OMIT_LOAD_EXTENSION shell.c sqlite3.c -o sqlite3 -lm',
			'install -Dm755 sqlite3 /app/bin/sqlite3'
		]
	},
	'owned-zstd': {
		'build-commands': ['make -C programs zstd', 'install -Dm755 programs/zstd /app/bin/zstd']
	},
	'owned-openssl': {
		'build-commands': [
			'./Configure no-shared no-tests --prefix=/app/lib/ergopti-openssl --openssldir=/app/lib/ergopti-openssl',
			'make build_programs',
			'install -Dm755 apps/openssl /app/bin/openssl'
		]
	}
};

module.exports = { RECIPES };
