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

WGPU_VER   := 29.0.1.1
WGPU_ARCH  := $(if $(filter arm64,$(shell uname -m)),aarch64,x86_64)
WGPU_DIR   := $(ODIN_ROOT)vendor/wgpu/lib/wgpu-macos-$(WGPU_ARCH)-release/lib
WGPU_LIB   := $(WGPU_DIR)/libwgpu_native.a
WGPU_URL   := https://github.com/gfx-rs/wgpu-native/releases/download/v$(WGPU_VER)/wgpu-macos-$(WGPU_ARCH)-release.zip

.PHONY: all build native web run serve debug run-debug check wgpu clean

all: build

build: native web

native: $(BIN)

web: $(WASM) $(WEB_FILES)

$(BIN): $(SRC) | $(WGPU_LIB)
	@mkdir -p $(BIN_DIR)
	$(ODIN) build $(SRC_DIR) -out:$(BIN) -o:speed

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
	$(ODIN) build $(SRC_DIR) -out:$(BIN)-debug -debug

run-debug: debug
	./$(BIN)-debug

check: | $(WGPU_LIB)
	$(ODIN) check $(SRC_DIR) -vet
	$(ODIN) check $(SRC_DIR) -vet -target:js_wasm32

# The Homebrew Odin package ships without the macOS wgpu-native library, and upgrades wipe it.
wgpu: $(WGPU_LIB)

$(WGPU_LIB):
	@tmp=$$(mktemp -d) && \
	echo "Fetching wgpu-native v$(WGPU_VER) ($(WGPU_ARCH))" && \
	curl -sSLf -o $$tmp/wgpu.zip $(WGPU_URL) && \
	unzip -q $$tmp/wgpu.zip -d $$tmp/out && \
	mkdir -p $(WGPU_DIR) && \
	cp $$tmp/out/lib/libwgpu_native.a $$tmp/out/lib/libwgpu_native.dylib $(WGPU_DIR)/ && \
	rm -rf $$tmp

clean:
	rm -rf $(DIST_DIR)
