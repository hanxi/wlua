.PHONY: check skynet 3rd lua-rax

LUA_RAX_INCLUDE_DIR ?= $(CURDIR)/skynet/3rd/lua
LUA_RAX_OUTPUT_DIR ?= $(CURDIR)

all: 3rd check

3rd: skynet
	git submodule update --init
	cd 3rd/lua-cjson && $(MAKE) install LUA_INCLUDE_DIR=../../skynet/3rd/lua DESTDIR=../.. LUA_CMODULE_DIR=./luaclib CC='$(CC) -std=gnu99'
	$(MAKE) lua-rax

lua-rax:
	git submodule update --init 3rd/lua-rax
	$(MAKE) -C 3rd/lua-rax LUA_INCLUDE_DIR="$(abspath $(LUA_RAX_INCLUDE_DIR))"
	install -D -m 0755 3rd/lua-rax/rax.so "$(LUA_RAX_OUTPUT_DIR)/luaclib/rax.so"
	install -D -m 0644 3rd/lua-rax/rax.lua "$(LUA_RAX_OUTPUT_DIR)/lualib/rax.lua"

skynet:
	git submodule update --init
	cd skynet && $(MAKE) linux TLS_MODULE=ltls

clean:
	rm -f luaclib/*.so

cleanall: clean
	cd 3rd/lua-cjson && make clean
	cd 3rd/lua-rax && make clean
	cd skynet && make cleanall

check:
	luacheck `find . -name '*.lua' '!' -path './skynet/*' '!' -path './3rd/*' '!' -path './tmp/*' '!' -path './run/*' | xargs` --ignore 212/self

WLUA_BIN := /usr/local/bin/wlua
WLUA_HOME := /usr/local/wlua
install: skynet 3rd
	bash install.sh $(WLUA_BIN) $(WLUA_HOME)

uninstall:
	rm -f $(WLUA_BIN)
	rm -rf $(WLUA_HOME)
