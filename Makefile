.PHONY: all check test skynet 3rd lua-rax clean cleanall install uninstall windows windows-install

SKYNET_LUA_DIR := $(CURDIR)/skynet/3rd/lua
SKYNET_REVISION_FILE := luaclib/.skynet-revision
LUA_RAX_INCLUDE_DIR ?= $(SKYNET_LUA_DIR)
LUA_RAX_OUTPUT_DIR ?= $(CURDIR)
LUACHECK ?= luacheck

all: 3rd check

3rd: skynet luaclib/wlua_os.so
	$(MAKE) -C 3rd/lua-cjson install LUA_VERSION=5.5 LUA_INCLUDE_DIR="$(SKYNET_LUA_DIR)" DESTDIR=../.. LUA_CMODULE_DIR=./luaclib CC='$(CC) -std=gnu99'
	$(MAKE) lua-rax

lua-rax:
	git submodule update --init 3rd/lua-rax
	$(MAKE) -C 3rd/lua-rax LUA_INCLUDE_DIR="$(abspath $(LUA_RAX_INCLUDE_DIR))"
	install -D -m 0755 3rd/lua-rax/rax.so "$(LUA_RAX_OUTPUT_DIR)/luaclib/rax.so"
	install -D -m 0644 3rd/lua-rax/rax.lua "$(LUA_RAX_OUTPUT_DIR)/lualib/rax.lua"

skynet:
	git submodule update --init --recursive skynet 3rd/lua-cjson 3rd/lua-rax
	@set -e; \
	revision=$$(git -C skynet rev-parse HEAD); \
	if [ "$$revision" != "$$(cat $(SKYNET_REVISION_FILE) 2>/dev/null || true)" ]; then \
		$(MAKE) -C skynet cleanall; \
		$(MAKE) -C 3rd/lua-cjson clean; \
		$(MAKE) -C 3rd/lua-rax clean; \
		mkdir -p luaclib; \
		printf '%s\n' "$$revision" > $(SKYNET_REVISION_FILE); \
	fi
	$(MAKE) -C skynet linux TLS_MODULE=ltls

clean:
	rm -f luaclib/*.so

cleanall: clean
	cd 3rd/lua-cjson && make clean
	cd 3rd/lua-rax && make clean
	cd skynet && make cleanall

luaclib/wlua_os.so: src/wlua_os.c | skynet
	mkdir -p luaclib
	$(CC) -std=gnu99 -Wall -Wextra -O2 -fPIC -shared -I"$(SKYNET_LUA_DIR)" -o $@ $<

check:
	$(LUACHECK) wlua_cli.lua lualib service templates tests --exclude-files lualib/rax.lua --ignore 212/self

WLUA_BIN ?= /usr/local/bin/wlua
WLUA_HOME ?= /usr/local/wlua
install: 3rd
	"$(SKYNET_LUA_DIR)/lua" wlua_cli.lua _install "$(WLUA_HOME)" "$(WLUA_BIN)"

test: 3rd
	"$(SKYNET_LUA_DIR)/lua" -e 'assert(_VERSION == "Lua 5.5")'
	"$(SKYNET_LUA_DIR)/luac" -p wlua_cli.lua
	find lualib service templates tests -name '*.lua' -exec "$(SKYNET_LUA_DIR)/luac" -p {} +
	@set -e; for test in tests/*.test.lua; do \
		LUA_PATH='tests/?.lua;lualib/?.lua;skynet/lualib/?.lua;;' LUA_CPATH='luaclib/?.so;;' \
			"$(SKYNET_LUA_DIR)/lua" "$$test"; \
	done
	$(MAKE) -C 3rd/lua-rax test LUA="$(SKYNET_LUA_DIR)/lua" LUA_INCLUDE_DIR="$(SKYNET_LUA_DIR)"
	bash tests/smoke.sh

uninstall:
	@if [ -f "$(WLUA_HOME)/.wlua-install" ]; then \
		entry="$(WLUA_HOME)/wlua_cli.lua"; \
		if [ ! -f "$$entry" ]; then entry="$(WLUA_HOME)/wlua"; fi; \
		"$(WLUA_HOME)/skynet/3rd/lua/lua" "$$entry" _uninstall "$(WLUA_HOME)" "$(WLUA_BIN)"; \
	fi

# Cross-compile from Debian with the same x86-64 MinGW toolchain as Skynet.
WINDOWS_CC ?= x86_64-w64-mingw32-gcc
WINDOWS_AR ?= x86_64-w64-mingw32-ar
WINDOWS_RANLIB ?= x86_64-w64-mingw32-ranlib
WINDOWS_HOME ?= $(CURDIR)/dist/wlua
WINDOWS_PACKAGER_DIR ?= $(CURDIR)/dist/host-tools
WINDOWS_FLAGS = -std=gnu99 -O2 -shared -I"$(SKYNET_LUA_DIR)"
WINDOWS_LUA_LIB = -L"$(SKYNET_LUA_DIR)" -llua54

windows:
	git submodule update --init skynet 3rd/lua-cjson 3rd/lua-rax
	$(MAKE) -C skynet -f mingw.mk -f ../src/skynet_mingw.mk all PLAT=mingw \
		CC="$(WINDOWS_CC)" AR="$(WINDOWS_AR)" RANLIB="$(WINDOWS_RANLIB)"
	mkdir -p luaclib
	$(WINDOWS_CC) $(WINDOWS_FLAGS) -o luaclib/wlua_os.so src/wlua_os.c $(WINDOWS_LUA_LIB)
	$(WINDOWS_CC) $(WINDOWS_FLAGS) -DDISABLE_INVALID_NUMBERS -Wl,--export-all-symbols \
		-o luaclib/cjson.so 3rd/lua-cjson/lua_cjson.c 3rd/lua-cjson/strbuf.c 3rd/lua-cjson/fpconv.c $(WINDOWS_LUA_LIB)
	$(WINDOWS_CC) $(WINDOWS_FLAGS) -Wl,--export-all-symbols \
		-o luaclib/rax.so 3rd/lua-rax/lua_rax.c 3rd/lua-rax/rax.c $(WINDOWS_LUA_LIB)
	cp 3rd/lua-rax/rax.lua lualib/rax.lua

windows-install: windows
	mkdir -p "$(WINDOWS_PACKAGER_DIR)"
	$(CC) -std=gnu99 -O2 -DLUA_USE_LINUX -I"$(CURDIR)/skynet/skynet-src" -Wl,-E -o "$(WINDOWS_PACKAGER_DIR)/lua" \
		"$(SKYNET_LUA_DIR)/onelua.c" -lm -ldl
	$(CC) -std=gnu99 -O2 -fPIC -shared -I"$(SKYNET_LUA_DIR)" -o "$(WINDOWS_PACKAGER_DIR)/wlua_os.so" src/wlua_os.c
	WLUA_PACKAGER_MODULE="$(WINDOWS_PACKAGER_DIR)/wlua_os.so" "$(WINDOWS_PACKAGER_DIR)/lua" \
		-e 'package.loaded.wlua_os = assert(package.loadlib(os.getenv("WLUA_PACKAGER_MODULE"), "luaopen_wlua_os"))()' \
		wlua_cli.lua _install-windows "$(WINDOWS_HOME)"
