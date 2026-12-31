GAME := clover-green
ACTIVITY_TITLE := Clover Green

VENGI_DIR ?= vengi
-include config.mk
include $(VENGI_DIR)/contrib/scenegame.mk

.PHONY: check-po
check-po:
	mkdir -p build
	xgettext --language=Lua --keyword= --keyword=tr --keyword=N_ --from-code=UTF-8 --no-wrap --package-name=clover-green -o build/clover-green.pot putt.lua courses.lua powerups.lua
	msgfmt --check -o /dev/null po/de.po
	msgcmp po/de.po build/clover-green.pot
