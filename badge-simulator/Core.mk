CORE_DIR ?= ../badge-core
CORE_MODULES = BadgeWindow BadgeFrames BadgeImages
CORE_FILES = $(addsuffix .h,$(CORE_MODULES)) $(addsuffix .m,$(CORE_MODULES))
CORE_SRC = $(addprefix core/,$(filter %.m %.c,$(CORE_FILES)))
.PHONY: sync-core
sync-core:
	@changes=$$(git -C "$(CORE_DIR)" status --porcelain -- src) && test -z "$$changes"
	mkdir -p core
	cp $(foreach file,$(CORE_FILES),"$(CORE_DIR)/src/$(file)") core/
	git -C "$(CORE_DIR)" rev-parse HEAD > core.rev
