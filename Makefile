ODIN       ?= odin
BIN_DIR    := bin
BIN        := $(BIN_DIR)/neon_arena
SRC_DIR    := src
SRC        := $(shell find $(SRC_DIR) -name '*.odin') $(wildcard assets/shaders/*.wgsl)

WGPU_VER   := 29.0.1.1
WGPU_ARCH  := $(if $(filter arm64,$(shell uname -m)),aarch64,x86_64)
WGPU_DIR   := $(shell $(ODIN) root)vendor/wgpu/lib/wgpu-macos-$(WGPU_ARCH)-release/lib
WGPU_LIB   := $(WGPU_DIR)/libwgpu_native.a
WGPU_URL   := https://github.com/gfx-rs/wgpu-native/releases/download/v$(WGPU_VER)/wgpu-macos-$(WGPU_ARCH)-release.zip

.PHONY: all build run debug run-debug check wgpu clean

all: build

build: $(BIN)

$(BIN): $(SRC) | $(WGPU_LIB)
	@mkdir -p $(BIN_DIR)
	$(ODIN) build $(SRC_DIR) -out:$(BIN) -o:speed

run: build
	./$(BIN)

debug: $(BIN)-debug

$(BIN)-debug: $(SRC) | $(WGPU_LIB)
	@mkdir -p $(BIN_DIR)
	$(ODIN) build $(SRC_DIR) -out:$(BIN)-debug -debug

run-debug: debug
	./$(BIN)-debug

check: | $(WGPU_LIB)
	$(ODIN) check $(SRC_DIR) -vet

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
	rm -rf $(BIN_DIR)
