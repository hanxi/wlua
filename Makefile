.PHONY: all check test skynet 3rd lua-rax clean cleanall install uninstall

SKYNET_LUA_DIR := $(CURDIR)/skynet/3rd/lua
SKYNET_REVISION_FILE := luaclib/.skynet-revision
LUA_RAX_INCLUDE_DIR ?= $(SKYNET_LUA_DIR)
LUA_RAX_OUTPUT_DIR ?= $(CURDIR)
LUACHECK ?= luacheck

all: 3rd check

3rd: skynet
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

check:
	$(LUACHECK) lualib service demo tests --exclude-files lualib/rax.lua --ignore 212/self

WLUA_BIN := /usr/local/bin/wlua
WLUA_HOME := /usr/local/wlua
install: 3rd
	bash install.sh $(WLUA_BIN) $(WLUA_HOME)

test: 3rd
	"$(SKYNET_LUA_DIR)/lua" -e 'assert(_VERSION == "Lua 5.5")'
	find lualib service demo tests -name '*.lua' -exec "$(SKYNET_LUA_DIR)/luac" -p {} +
	@set -e; for test in tests/*.test.lua; do \
		LUA_PATH='tests/?.lua;lualib/?.lua;skynet/lualib/?.lua;;' LUA_CPATH='luaclib/?.so;;' \
			"$(SKYNET_LUA_DIR)/lua" "$$test"; \
	done
	$(MAKE) -C 3rd/lua-rax test LUA="$(SKYNET_LUA_DIR)/lua" LUA_INCLUDE_DIR="$(SKYNET_LUA_DIR)"
	bash tests/smoke.sh

uninstall:
	rm -f $(WLUA_BIN)
	rm -rf $(WLUA_HOME)
