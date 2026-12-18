CC ?= cc
PKG_CONFIG ?= pkg-config
LUA_PKG ?= lua5.1
PREFIX ?= /usr/local
BINDIR ?= $(PREFIX)/bin

CFLAGS ?= -O2 -Wall -Wextra

# Find Lua headers and library, preferring lua5.1 to match the original build.
ifeq ($(origin LUA_LIBS), undefined)
ifneq ($(shell $(PKG_CONFIG) --exists $(LUA_PKG) && echo yes),)
LUA_CFLAGS := $(shell $(PKG_CONFIG) --cflags $(LUA_PKG))
LUA_LIBS := $(shell $(PKG_CONFIG) --libs $(LUA_PKG))
else ifneq ($(shell $(PKG_CONFIG) --exists lua && echo yes),)
LUA_CFLAGS := $(shell $(PKG_CONFIG) --cflags lua)
LUA_LIBS := $(shell $(PKG_CONFIG) --libs lua)
else
LUA_CFLAGS := -I/usr/include/lua5.1
LUA_LIBS := -llua5.1 -lm
endif
endif
ifeq ($(origin LUA_CFLAGS), undefined)
LUA_CFLAGS :=
endif

LUA_SRC = knauel.lua lib/argparse.lua lib/file.lua lib/knauel.lua lib/helper.lua
EMBED_H = build/embedded_lua.h

knauel: src/knauel.c $(EMBED_H)
	$(CC) $(CPPFLAGS) $(CFLAGS) $(LUA_CFLAGS) -Ibuild -o $@ src/knauel.c $(LDFLAGS) $(LUA_LIBS)

$(EMBED_H): $(LUA_SRC) tools/embed.sh
	sh tools/embed.sh $@ \
		knauel_main_lua:knauel.lua \
		lib_argparse_lua:lib/argparse.lua \
		lib_file_lua:lib/file.lua \
		lib_knauel_lua:lib/knauel.lua \
		lib_helper_lua:lib/helper.lua

install: knauel
	install -Dm775 knauel $(DESTDIR)$(BINDIR)/knauel

test: knauel
	KNAUEL_BIN="$(CURDIR)/knauel" sh tests/run.sh

uninstall:
	rm -rf $(DESTDIR)$(BINDIR)/knauel

clean:
	rm -rf build knauel knauel.luastatic.c

.PHONY: knauel test install uninstall clean
