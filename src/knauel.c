#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include <lua.h>
#include <lauxlib.h>
#include <lualib.h>

#include "embedded_lua.h"

/* Compatibility with Lua 5.2+, where loadstring was renamed to load. */
static int l_loadstring(lua_State *L)
{
	size_t len;
	const char *str = luaL_checklstring(L, 1, &len);
	if (luaL_loadbuffer(L, str, len, str) != 0) {
		/* Return nil, errmsg like the standard loadstring. */
		lua_pushnil(L);
		lua_insert(L, -2);
		return 2;
	}
	return 1;
}

static char *expand_tilde(const char *path)
{
	if (path[0] != '~' || (path[1] != '/' && path[1] != '\0'))
		return strdup(path);

	const char *home = getenv("HOME");
	if (!home || !*home)
		return NULL;

	size_t home_len = strlen(home);
	size_t rest_len = strlen(path + 1);
	char *out = malloc(home_len + rest_len + 1);
	if (!out)
		return NULL;
	memcpy(out, home, home_len);
	memcpy(out + home_len, path + 1, rest_len + 1);
	return out;
}

static int push_path_error(lua_State *L, int err, const char *fallback)
{
	lua_pushnil(L);
	lua_pushstring(L, err ? strerror(err) : fallback);
	return 2;
}

/* native.symlink(source, linkpath) -> true | nil, errmsg */
static int l_symlink(lua_State *L)
{
	const char *source = luaL_checkstring(L, 1);
	const char *linkpath = luaL_checkstring(L, 2);

	char *expanded_source = expand_tilde(source);
	char *expanded_link = expand_tilde(linkpath);
	if (!expanded_source || !expanded_link) {
		free(expanded_source);
		free(expanded_link);
		return push_path_error(L, 0, "HOME is not set");
	}

	int result = symlink(expanded_source, expanded_link);
	int err = errno;
	free(expanded_source);
	free(expanded_link);

	if (result == 0) {
		lua_pushboolean(L, 1);
		return 1;
	}
	return push_path_error(L, err, "could not create symlink");
}

/* native.unlink(path) -> true | nil, errmsg */
static int l_unlink(lua_State *L)
{
	const char *path = luaL_checkstring(L, 1);
	char *expanded = expand_tilde(path);
	if (!expanded)
		return push_path_error(L, 0, "HOME is not set");

	int result = unlink(expanded);
	int err = errno;
	free(expanded);

	if (result == 0) {
		lua_pushboolean(L, 1);
		return 1;
	}
	return push_path_error(L, err, "could not remove path");
}

static int run_error(lua_State *L, const char *prefix)
{
	const char *msg = lua_tostring(L, -1);
	fprintf(stderr, "%s: %s\n", prefix, msg ? msg : "unknown error");
	lua_pop(L, 1);
	return 1;
}

/* Pops the value on top of the stack and stores it in package.loaded[name]. */
static void set_package_loaded(lua_State *L, const char *name)
{
	lua_getglobal(L, "package");
	lua_getfield(L, -1, "loaded");
	lua_pushstring(L, name);
	lua_pushvalue(L, -4);
	lua_rawset(L, -3);
	lua_pop(L, 3);
}

static int load_module(lua_State *L, const char *name,
		       const unsigned char *code, size_t code_len)
{
	if (luaL_loadbuffer(L, (const char *)code, code_len, name) != 0)
		return run_error(L, "error");
	if (lua_pcall(L, 0, 1, 0) != 0)
		return run_error(L, "error");

	set_package_loaded(L, name);
	return 0;
}

static void register_native_module(lua_State *L)
{
	lua_newtable(L);
	lua_pushcfunction(L, l_symlink);
	lua_setfield(L, -2, "symlink");
	lua_pushcfunction(L, l_unlink);
	lua_setfield(L, -2, "unlink");
	set_package_loaded(L, "knauel.native");
}

int main(int argc, char **argv)
{
	lua_State *L = luaL_newstate();
	if (!L) {
		fprintf(stderr, "error: could not create lua state\n");
		return 1;
	}

	luaL_openlibs(L);

	lua_pushcfunction(L, l_loadstring);
	lua_setglobal(L, "loadstring");

	/* Set up the global `arg` table like the standalone lua interpreter. */
	lua_createtable(L, argc, 0);
	for (int i = 0; i < argc; i++) {
		lua_pushstring(L, argv[i]);
		lua_rawseti(L, -2, i);
	}
	lua_setglobal(L, "arg");

	register_native_module(L);

	if (load_module(L, "lib.file", lib_file_lua, lib_file_lua_len) != 0 ||
	    load_module(L, "lib.argparse", lib_argparse_lua,
			lib_argparse_lua_len) != 0 ||
	    load_module(L, "lib.knauel", lib_knauel_lua,
			lib_knauel_lua_len) != 0 ||
	    load_module(L, "lib.helper", lib_helper_lua,
			lib_helper_lua_len) != 0) {
		lua_close(L);
		return 1;
	}

	if (luaL_loadbuffer(L, (const char *)knauel_main_lua, knauel_main_lua_len,
			    "knauel.lua") != 0) {
		run_error(L, "lua");
		lua_close(L);
		return 1;
	}

	if (lua_pcall(L, 0, 0, 0) != 0) {
		run_error(L, "lua");
		lua_close(L);
		return 1;
	}

	lua_close(L);
	return 0;
}
