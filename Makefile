# Tend Makefile
# Build a macOS menu bar app without Xcode

# =============================================================================
# Configuration
# =============================================================================

APP_NAME     := Tend
BUNDLE_ID    := com.tend.app
MIN_MACOS    := 13.0

# Directories
SRC_DIR      := Sources/TimeTracker
RES_DIR      := Resources
BUILD_DIR    := build
APP_BUNDLE   := $(BUILD_DIR)/$(APP_NAME).app
CONTENTS     := $(APP_BUNDLE)/Contents
MACOS_DIR    := $(CONTENTS)/MacOS
RESOURCES    := $(CONTENTS)/Resources
SLICES_DIR   := $(BUILD_DIR)/slices

# Compiler settings
# swiftc honours a single -target (and rejects -arch without full Xcode), so a
# universal binary needs one compile pass per architecture, merged with lipo.
SWIFT        := swiftc
ARCHS        := arm64 x86_64
SWIFTFLAGS   := -swift-version 5 \
                -sdk $(shell xcrun --sdk macosx --show-sdk-path)

# Frameworks
FRAMEWORKS   := -framework Cocoa \
                -framework SwiftUI \
                -framework EventKit \
                -framework Combine \
                -framework AVFoundation

# Source files
SOURCES      := $(wildcard $(SRC_DIR)/*.swift)
EXECUTABLE   := $(MACOS_DIR)/$(APP_NAME)

# =============================================================================
# Build Targets
# =============================================================================

.PHONY: all build release run run-demo run-demo-foreground install uninstall login-item login-item-remove clean help check

# Tend is ad-hoc signed, and macOS matches its Calendar grant against that exact
# signature. Replacing the binary of a running copy leaves the system unable to
# resolve its code identity, the calendar daemon starts refusing it, and the app
# loses all calendar data until it is relaunched. So: warn on build, refuse on install.
RUNNING_APP := $(shell pgrep -f "$(APP_NAME).app/Contents/MacOS/$(APP_NAME)" | head -1)

define RUNNING_APP_WARNING
if [ -n "$(RUNNING_APP)" ]; then \
	echo "⚠️  $(APP_NAME) is running (pid $(RUNNING_APP)) — replacing its binary revokes"; \
	echo "   its calendar access until you quit and reopen it."; \
fi
endef

define RUNNING_APP_GUARD
@if [ -n "$(RUNNING_APP)" ]; then \
	echo "❌ $(APP_NAME) is running (pid $(RUNNING_APP)). Quit it first — replacing the"; \
	echo "   binary revokes its calendar access (⌘Q in the popover, then re-run)."; \
	exit 1; \
fi
endef

# Default target
all: build

# Debug build
build: $(EXECUTABLE) $(CONTENTS)/Info.plist $(CONTENTS)/PkgInfo
	@echo "✓ Build complete: $(APP_BUNDLE)"

# Release build (optimized)
release: SWIFTFLAGS += -O -whole-module-optimization
release: clean build
	@echo "✓ Release build complete"

# The main executable — compiled once per architecture, then merged
$(EXECUTABLE): $(SOURCES) | $(MACOS_DIR) $(SLICES_DIR)
	@$(RUNNING_APP_WARNING)
	@echo "→ Compiling Swift sources for $(ARCHS)..."
	@for arch in $(ARCHS); do \
		echo "   • $$arch"; \
		$(SWIFT) $(SWIFTFLAGS) -target $$arch-apple-macosx$(MIN_MACOS) $(FRAMEWORKS) \
			-o $(SLICES_DIR)/$(APP_NAME)-$$arch $(SOURCES) || exit 1; \
	done
	@lipo -create -output $@ $(foreach arch,$(ARCHS),$(SLICES_DIR)/$(APP_NAME)-$(arch))
	@echo "✓ Universal binary: $$(lipo -archs $@)"
	@echo "→ Code signing..."
	@codesign --force --deep --sign - \
		--entitlements $(RES_DIR)/Tend.entitlements \
		$(APP_BUNDLE) 2>/dev/null || echo "  (ad-hoc signing)"

# Copy Info.plist
$(CONTENTS)/Info.plist: $(RES_DIR)/Info.plist | $(CONTENTS)
	@echo "→ Copying Info.plist..."
	@cp $< $@

# Create PkgInfo
$(CONTENTS)/PkgInfo: | $(CONTENTS)
	@echo -n "APPL????" > $@

# Create directories
$(MACOS_DIR):
	@mkdir -p $@

$(CONTENTS):
	@mkdir -p $@

$(RESOURCES):
	@mkdir -p $@

$(SLICES_DIR):
	@mkdir -p $@

# =============================================================================
# Run & Install
# =============================================================================

# Run the app
run: build
	@echo "→ Launching $(APP_NAME)..."
	@open $(APP_BUNDLE)

# Run with synthetic demo data (no calendar access needed)
run-demo: build
	@echo "→ Launching $(APP_NAME) in demo mode..."
	@open $(APP_BUNDLE) --args --demo

# Run demo in foreground (see logs)
run-demo-foreground: build
	@echo "→ Running $(APP_NAME) in demo mode (foreground)..."
	@$(EXECUTABLE) --demo

# Run in foreground (see logs)
run-foreground: build
	@echo "→ Running $(APP_NAME) in foreground (Ctrl+C to quit)..."
	@$(EXECUTABLE)

# Install to /Applications
install: check-not-running release
	@echo "→ Installing to /Applications..."
	@cp -r $(APP_BUNDLE) /Applications/
	@echo "✓ Installed to /Applications/$(APP_NAME).app"

# Refuses to touch /Applications while the app it is about to replace is running
.PHONY: check-not-running
check-not-running:
	$(RUNNING_APP_GUARD)

# Uninstall from /Applications
uninstall:
	@echo "→ Removing from /Applications..."
	@rm -rf /Applications/$(APP_NAME).app
	@echo "✓ Uninstalled"

# Register app to open at login
login-item:
	@echo "→ Registering $(APP_NAME) to open at login..."
	@swift -e 'import ServiceManagement; try SMAppService.mainApp.register(); print("✓ $(APP_NAME) will open at login")'

# Unregister app from login items
login-item-remove:
	@echo "→ Removing $(APP_NAME) from login items..."
	@swift -e 'import ServiceManagement; try SMAppService.mainApp.unregister(); print("✓ $(APP_NAME) removed from login items")'

# =============================================================================
# Utility Targets
# =============================================================================

# Clean build artifacts
clean:
	@echo "→ Cleaning..."
	@rm -rf $(BUILD_DIR)
	@echo "✓ Clean complete"

# Check prerequisites
check:
	@echo "Checking build prerequisites..."
	@echo ""
	@echo "macOS version:"
	@sw_vers -productVersion
	@echo ""
	@echo "Xcode Command Line Tools:"
	@xcode-select -p 2>/dev/null || echo "  ❌ Not installed (run: xcode-select --install)"
	@echo ""
	@echo "Swift version:"
	@swift --version 2>/dev/null || echo "  ❌ Swift not found"
	@echo ""
	@echo "Source files:"
	@ls -1 $(SRC_DIR)/*.swift 2>/dev/null || echo "  ❌ No sources found"
	@echo ""

# Show help
help:
	@echo "Tend Makefile"
	@echo ""
	@echo "Usage: make [target]"
	@echo ""
	@echo "Targets:"
	@echo "  build              Build debug version (default)"
	@echo "  release            Build optimized release version"
	@echo "  run                Build and launch the app"
	@echo "  run-demo           Build and launch with synthetic demo data"
	@echo "  run-demo-foreground  Run demo in terminal (see logs)"
	@echo "  run-foreground     Build and run in terminal (see logs)"
	@echo "  install            Build release and install to /Applications"
	@echo "  uninstall          Remove from /Applications"
	@echo "  login-item         Register app to open at login"
	@echo "  login-item-remove  Unregister app from login items"
	@echo "  clean              Remove build directory"
	@echo "  check              Verify build prerequisites"
	@echo "  help               Show this help message"
	@echo ""
	@echo "Examples:"
	@echo "  make                       # Build debug version"
	@echo "  make run                   # Build and launch"
	@echo "  make release install       # Build release and install"
	@echo "  make install login-item    # Install and register for login"
	@echo ""
