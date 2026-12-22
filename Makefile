SCENE := $(CURDIR)/build/clover-green.vengi
BUILDTYPE ?= Release
VOXCONVERT ?= $(shell command -v vengi-voxconvert)

-include config.mk

.PHONY: scene run web deploy
scene:
	mkdir -p build
	$(VOXCONVERT) --script "$(CURDIR)/clover-green.lua" --output "$(SCENE)" --force

ifeq ($(VOXCONVERT),)
VOXCONVERT := vengi/build/voxconvert/vengi-voxconvert
scene: converter
.PHONY: converter
converter:
	$(MAKE) -C vengi voxconvert BUILDTYPE=$(BUILDTYPE)
endif

run: scene
	$(MAKE) -C vengi scenegame BUILDTYPE=$(BUILDTYPE)
	vengi/build/scenegame/vengi-scenegame --scene "$(SCENE)" $(ARGS)

web: scene
	$(MAKE) -C vengi emscripten-scenegame BUILDTYPE=$(BUILDTYPE)
	cp "$(SCENE)" vengi/build/emscripten/scenegame/scene.vengi
	python3 vengi/contrib/network/websocket_gateway.py --directory vengi/build/emscripten/scenegame

deploy: scene
	@test -n "$(DEPLOY_HOST)" && test -n "$(DEPLOY_DIR)" || { echo "Set DEPLOY_HOST and DEPLOY_DIR in config.mk" >&2; exit 1; }
	@tmp=.clover-green.$$$$; printf '%s\n' 'cd "$(DEPLOY_DIR)"' "put build/clover-green.vengi $$tmp" \
		"chmod 644 $$tmp" "rename $$tmp clover-green.vengi" | sftp -b - "$(DEPLOY_HOST)"
