ODIN       ?= odin
ODIN_ROOT  := $(shell $(ODIN) root)
DIST_DIR   := dist
BIN_DIR    := $(DIST_DIR)/bin
BIN        := $(BIN_DIR)/neon_arena
WEB_DIR    := $(DIST_DIR)/web
WASM       := $(WEB_DIR)/neon_arena.wasm
WEB_FILES  := $(WEB_DIR)/index.html $(WEB_DIR)/odin.js $(WEB_DIR)/wgpu.js
WEB_PORT   ?= 8000
SRC_DIR    := src
SRC        := $(shell find $(SRC_DIR) -name '*.odin') $(wildcard assets/shaders/*.wgsl)

# vendor:wgpu names the wgpu-native release it was written against.
WGPU_VER   := $(shell grep -o 'tag/v[0-9.]*' $(ODIN_ROOT)vendor/wgpu/wgpu.odin | head -1 | cut -c6-)
WGPU_ARCH  := $(if $(filter arm64 aarch64,$(shell uname -m)),aarch64,x86_64)
WGPU_OS    := $(if $(filter Darwin,$(shell uname -s)),macos,linux)
WGPU_SO    := $(if $(filter macos,$(WGPU_OS)),dylib,so)
WGPU_URL   := https://github.com/gfx-rs/wgpu-native/releases/download/v$(WGPU_VER)/wgpu-$(WGPU_OS)-$(WGPU_ARCH)-release.zip

# vendor:wgpu only looks for wgpu-native inside the Odin install, which is read-only for
# system packages and wiped by Homebrew upgrades. Native builds therefore use a local
# ODIN_ROOT that mirrors the real one and holds the library where vendor:wgpu expects it.
LOCAL_ROOT  := .odin-root
WGPU_PKG    := $(LOCAL_ROOT)/vendor/wgpu/wgpu.odin
WGPU_DIR    := $(LOCAL_ROOT)/vendor/wgpu/lib/wgpu-$(WGPU_OS)-$(WGPU_ARCH)-release/lib
WGPU_LIB    := $(WGPU_DIR)/libwgpu_native.a
NATIVE_ODIN := ODIN_ROOT=$(abspath $(LOCAL_ROOT))/ $(ODIN)

.PHONY: all build native web run serve debug run-debug check wgpu clean

all: build

build: native web

native: $(BIN)

web: $(WASM) $(WEB_FILES)

$(BIN): $(SRC) | $(WGPU_LIB)
	@mkdir -p $(BIN_DIR)
	$(NATIVE_ODIN) build $(SRC_DIR) -out:$(BIN) -o:speed

# wgpu.js calls back into Odin through the function table, so it must be exported.
$(WASM): $(SRC)
	@mkdir -p $(WEB_DIR)
	$(ODIN) build $(SRC_DIR) -target:js_wasm32 -out:$(WASM) -o:speed -extra-linker-flags:"--export-table"

$(WEB_DIR)/index.html: web/index.html
	@mkdir -p $(WEB_DIR)
	cp $< $@

# The JS glue must come from the same Odin release that compiled the wasm.
$(WEB_DIR)/odin.js: $(ODIN_ROOT)core/sys/wasm/js/odin.js
	@mkdir -p $(WEB_DIR)
	cp $< $@

$(WEB_DIR)/wgpu.js: $(ODIN_ROOT)vendor/wgpu/wgpu.js
	@mkdir -p $(WEB_DIR)
	cp $< $@

run: native
	./$(BIN)

# Browsers refuse to fetch wasm from file:// URLs, so the web build needs a server.
serve: web
	python3 -m http.server $(WEB_PORT) --directory $(WEB_DIR)

debug: $(BIN)-debug

$(BIN)-debug: $(SRC) | $(WGPU_LIB)
	@mkdir -p $(BIN_DIR)
	$(NATIVE_ODIN) build $(SRC_DIR) -out:$(BIN)-debug -debug

run-debug: debug
	./$(BIN)-debug

check: | $(WGPU_LIB)
	$(NATIVE_ODIN) check $(SRC_DIR) -vet
	$(ODIN) check $(SRC_DIR) -vet -target:js_wasm32

# Odin packages ship without the wgpu-native library.
wgpu: $(WGPU_LIB)

# Odin resolves symlinks before expanding #directory, so the wgpu package is copied rather
# than linked; everything else links back to the real install. Rebuilt when Odin updates.
$(WGPU_PKG): $(ODIN_ROOT)vendor/wgpu/wgpu.odin
	@mkdir -p $(LOCAL_ROOT)/vendor/wgpu
	@for d in base core shared; do ln -sfn $(ODIN_ROOT)$$d $(LOCAL_ROOT)/$$d; done
	@for d in $(ODIN_ROOT)vendor/*; do [ "$${d##*/}" = wgpu ] || ln -sfn $$d $(LOCAL_ROOT)/vendor/; done
	@for f in $(ODIN_ROOT)vendor/wgpu/*; do [ "$${f##*/}" = lib ] || cp -R $$f $(LOCAL_ROOT)/vendor/wgpu/; done
	@touch $@

$(WGPU_LIB): $(WGPU_PKG)
	@tmp=$$(mktemp -d) && \
	echo "Fetching wgpu-native v$(WGPU_VER) ($(WGPU_OS) $(WGPU_ARCH))" && \
	curl -sSLf -o $$tmp/wgpu.zip $(WGPU_URL) && \
	unzip -q $$tmp/wgpu.zip -d $$tmp/out && \
	mkdir -p $(WGPU_DIR) && \
	cp $$tmp/out/lib/libwgpu_native.a $$tmp/out/lib/libwgpu_native.$(WGPU_SO) $(WGPU_DIR)/ && \
	rm -rf $$tmp

clean:
	rm -rf $(DIST_DIR)
