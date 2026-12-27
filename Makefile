LAZBUILD ?= $(or $(shell command -v lazbuild 2>/dev/null),$(wildcard $(HOME)/fpcupdeluxe/lazarus/lazbuild),lazbuild)
ST=strip
# Set default path header for installation. Can be changed by
#  environment variable or CLI
UNAME_S := $(shell uname -s)
ifeq ($(UNAME_S),Darwin)
  DESTDIR  = $(HOME)/cqrlog
  WS      ?= cocoa
else
  DESTDIR  = /usr
  WS      ?= qt6
endif
#
datadir  = $(DESTDIR)/share/cqrlog
bindir   = $(DESTDIR)/bin
sharedir = $(DESTDIR)/share
tmpdir   = /tmp
PWD = $(shell pwd)

# Version derived from src/uVersion.pas so it never drifts from the app
CQR_MAJOR   := $(shell sed -n 's/^[[:space:]]*cMAJOR[[:space:]]*=[[:space:]]*\([0-9][0-9]*\).*/\1/p' src/uVersion.pas)
CQR_MINOR   := $(shell sed -n 's/^[[:space:]]*cMINOR[[:space:]]*=[[:space:]]*\([0-9][0-9]*\).*/\1/p' src/uVersion.pas)
CQR_RELEASE := $(shell sed -n 's/^[[:space:]]*cRELEAS[[:space:]]*=[[:space:]]*\([0-9][0-9]*\).*/\1/p' src/uVersion.pas)
CQR_VERSION := $(CQR_MAJOR).$(CQR_MINOR).$(CQR_RELEASE)
# Monotonic build number for CFBundleVersion: git commit count (auto-grows per
# commit), falling back to cBUILD from src/uVersion.pas when there is no git repo
CQR_BUILD_FALLBACK := $(shell sed -n 's/^[[:space:]]*cBUILD[[:space:]]*=[[:space:]]*\([0-9][0-9]*\).*/\1/p' src/uVersion.pas)
CQR_BUILD := $(shell git rev-list --count HEAD 2>/dev/null || echo $(CQR_BUILD_FALLBACK))

.DEFAULT_GOAL := cqrlog

.PHONY : help test dependencies hamlib clean install deb deb_src debug \
         appimage appimage-qt5 docker-image docker docker-build docker-install \
         docker-appimage docker-appimage-qt5 docker-deb docker-deb-src rpm docker-rpm \
         install_macos sign_macos dmg_create dmg dmg-upload test-dmg flatpak docker-flatpak \
         lint-lfm update-ctyfiles

cqrlog: src/cqrlog.lpi
	$(LAZBUILD) --ws=$(WS) src/cqrlog.lpi
	$(ST) src/cqrlog
	gzip tools/cqrlog.1 -c > tools/cqrlog.1.gz

clean:
	rm -f -v src/*.o src/*.ppu src/*.bak src/lnet/lib/*.ppu src/lnet/lib/*.o src/lnet/lib/*.bak src/cqrlog src/cqrlog.compiled src/ipc/*.o src/ipc/*.ppu src/cqrlog.or
	rm -f -v src/*.lrs src/*.ps src/*.lrt src/*.rsh  src/*.rst src/*.a src/synapse/*.a src/synapse/*.o src/synapse/*.ppu
	rm -f -v src/mysql/*.ppu src/mysq/*.bak src/mysql/*.o
	rm -f -v tools/cqrlog.1.gz
	rm -rf src/backup
	rm -f -v src/richmemo/*.o src/richmemo/*.ppu src/richmemo/gtk2/*.ppu src/richmemo/gtk2/*.o
	rm -f -v tools/adif_hash_generator tools/adif_hash_generator.lpi tools/adif_hash_generator.lps
	rm -rf $(tmpdir)/.lazarus

install:
	install -d -v         $(bindir)
	install -d -v         $(datadir)
	install -d -v         $(datadir)/ctyfiles
	install -d -v         $(datadir)/help
	install -d -v         $(datadir)/help/img
	install -d -v         $(datadir)/members
	install -d -v         $(datadir)/xplanet
	install -d -v         $(datadir)/voice_keyer
	install -d -v         $(datadir)/zipcodes
	install -d -v         $(datadir)/images
#	install -d -v         $(datadir)/images/icon/32x32
#	install -d -v         $(datadir)/images/icon/48x48
#	install -d -v         $(datadir)/images/icon/64x64
#	install -d -v         $(datadir)/images/icon/128x128
#	install -d -v         $(datadir)/images/icon/256x256
#	install -d -v         $(sharedir)/pixmaps
	install -d -v         $(sharedir)/icons
	install -d -v         $(sharedir)/icons/hicolor/32x32/apps
	install -d -v         $(sharedir)/icons/hicolor/48x48/apps
	install -d -v         $(sharedir)/icons/hicolor/64x64/apps
	install -d -v         $(sharedir)/icons/hicolor/128x128/apps
	install -d -v         $(sharedir)/icons/hicolor/256x256/apps
	install -d -v         $(sharedir)/applications
	install -d -v         $(sharedir)/metainfo
	install -d -v         $(sharedir)/man/man1
	install    -v -m 0755 src/cqrlog $(bindir)
	install    -v -m 0755 tools/cqrlog-apparmor-fix $(datadir)/cqrlog-apparmor-fix
	install    -v -m 0644 ctyfiles/* $(datadir)/ctyfiles/
	install    -v -m 0644 help/img/* $(datadir)/help/img/
	install    -v -m 0644 help/*.*   $(datadir)/help/
	install    -v -m 0644 members/*  $(datadir)/members/
	install    -v -m 0644 xplanet/*  $(datadir)/xplanet/
	install    -v -m 0755 voice_keyer/voice_keyer.sh  $(datadir)/voice_keyer/voice_keyer.sh
	install    -v -m 0644 voice_keyer/README $(datadir)/voice_keyer/README
	install    -v -m 0644 voice_keyer/F10.mp3 $(datadir)/voice_keyer/F10.mp3
	install    -v -m 0644 zipcodes/* $(datadir)/zipcodes/
#	install    -v -m 0644 images/*   $(datadir)/images/
	cp -v -R images/* $(datadir)/images/
#	install    -v -m 0644 images/icon/32x32/*   $(datadir)/images/icon/32x32/
#	install    -v -m 0644 images/icon/48x48/*   $(datadir)/images/icon/48x48/
#	install    -v -m 0644 images/icon/64x64/*   $(datadir)/images/icon/64x64/
#	install    -v -m 0644 images/icon/128x128/*   $(datadir)/images/icon/128x128/
#	install    -v -m 0644 images/icon/256x256/*   $(datadir)/images/icon/256x256/
	install    -v -m 0644 tools/cqrlog.desktop $(sharedir)/applications/cqrlog.desktop
	install    -v -m 0644 tools/com.cqrlog.cqrlog.appdata.xml $(sharedir)/metainfo/com.cqrlog.cqrlog.appdata.xml
#	install    -v -m 0644 images/icon/32x32/cqrlog.png $(sharedir)/pixmaps/cqrlog.png
	install    -v -m 0644 images/icon/32x32/cqrlog.png $(sharedir)/icons/hicolor/32x32/apps/cqrlog.png
	install    -v -m 0644 images/icon/48x48/cqrlog.png $(sharedir)/icons/hicolor/48x48/apps/cqrlog.png
	install    -v -m 0644 images/icon/64x64/cqrlog.png $(sharedir)/icons/hicolor/64x64/apps/cqrlog.png
	install    -v -m 0644 images/icon/128x128/cqrlog.png $(sharedir)/icons/hicolor/128x128/apps/cqrlog.png
	install    -v -m 0644 images/icon/256x256/cqrlog.png $(sharedir)/icons/hicolor/256x256/apps/cqrlog.png
	install    -v -m 0644 src/changelog.html $(datadir)/changelog.html
	install    -v -m 0644 tools/cqrlog.1.gz $(sharedir)/man/man1/cqrlog.1.gz
deb: dependencies ## Build a deb package (Linux, via tools/makedeb.sh)
	./tools/makedeb.sh
deb_src: ## Build a deb package with source (Linux)
	dpkg-buildpackage -rfakeroot -i -I -S
rpm: ## Build an rpm package (Fedora, Qt6, via tools/makerpm.sh; needs dnf builddep rpm/cqrlog.spec)
	./tools/makerpm.sh
debug:
	$(LAZBUILD) --ws=$(WS) --pcp=$(tmpdir)/.lazarus src/cqrlog.lpi
	gzip tools/cqrlog.1 -c > tools/cqrlog.1.gz

cqrlog_qt5: src/cqrlog.lpi
	$(LAZBUILD) --ws=qt5 --pcp=$(tmpdir)/.lazarus src/cqrlog.lpi
	$(ST) src/cqrlog
	gzip tools/cqrlog.1 -c > tools/cqrlog.1.gz

cqrlog_qt5_debug: src/cqrlog.lpi
	$(LAZBUILD) --ws=qt5 --pcp=$(tmpdir)/.lazarus src/cqrlog.lpi
	gzip tools/cqrlog.1 -c > tools/cqrlog.1.gz

cqrlog_qt6: src/cqrlog.lpi
	$(LAZBUILD) --ws=qt6 --pcp=$(tmpdir)/.lazarus src/cqrlog.lpi
	$(ST) src/cqrlog
	gzip tools/cqrlog.1 -c > tools/cqrlog.1.gz

cqrlog_qt6_debug: src/cqrlog.lpi
	$(LAZBUILD) --ws=qt6 --pcp=$(tmpdir)/.lazarus src/cqrlog.lpi
	gzip tools/cqrlog.1 -c > tools/cqrlog.1.gz

# GTK2 fallback build (Linux). Default build is QT6; use these only if a GTK2
# binary is ever needed again.
cqrlog_gtk2: src/cqrlog.lpi
	$(LAZBUILD) --ws=gtk2 --pcp=$(tmpdir)/.lazarus src/cqrlog.lpi
	$(ST) src/cqrlog
	gzip tools/cqrlog.1 -c > tools/cqrlog.1.gz

cqrlog_gtk2_debug: src/cqrlog.lpi
	$(LAZBUILD) --ws=gtk2 --pcp=$(tmpdir)/.lazarus src/cqrlog.lpi
	gzip tools/cqrlog.1 -c > tools/cqrlog.1.gz

# macOS .app bundle
APPBUNDLE   = $(DESTDIR)/CQRLOG.app
APPCONTENTS = $(APPBUNDLE)/Contents
APPMACOSDIR = $(APPCONTENTS)/MacOS
APPFWDIR    = $(APPCONTENTS)/Frameworks
APPRESDIR   = $(APPCONTENTS)/Resources
APPDATADIR  = $(APPCONTENTS)/share/cqrlog
# The Homebrew libraries copied into the bundle are built for the macOS of the
# machine that makes the DMG; an older system says so instead of a crash
MACOS_MIN   = 27.0
BREW_PREFIX = $(or $(shell brew --prefix 2>/dev/null),/opt/homebrew)
BUNDLED_BINARIES = $(APPFWDIR)/*.dylib $(APPMACOSDIR)/rigctld $(APPMACOSDIR)/rotctld
# libraries a file needs that are neither a part of macOS nor in the bundle
foreign_libs = otool -L "$(1)" | awk 'NR > 1 && $$1 !~ /^(\/usr\/lib|\/System|@loader_path|@executable_path)\// {print $$1}'

install_macos:
	@echo "Creating macOS application bundle..."
	install -d $(APPMACOSDIR)
	install -d $(APPRESDIR)
	install -d $(APPDATADIR)/ctyfiles
	install -d $(APPDATADIR)/help/img
	install -d $(APPDATADIR)/members
	install -d $(APPDATADIR)/xplanet
	install -d $(APPDATADIR)/voice_keyer
	install -d $(APPDATADIR)/zipcodes
	install -d $(APPDATADIR)/images
	install -m 0755 src/cqrlog $(APPMACOSDIR)/cqrlog
	printf '#!/bin/bash\nDIR="$$(cd "$$(dirname "$$0")" && pwd)"\nexec "$$DIR/cqrlog" "$$@"\n' > $(APPMACOSDIR)/cqrlog-launcher
	chmod 0755 $(APPMACOSDIR)/cqrlog-launcher
	install -m 0644 ctyfiles/* $(APPDATADIR)/ctyfiles/
	install -m 0644 help/img/* $(APPDATADIR)/help/img/
	install -m 0644 help/*.*   $(APPDATADIR)/help/
	install -m 0644 members/*  $(APPDATADIR)/members/
	install -m 0644 xplanet/*  $(APPDATADIR)/xplanet/
	install -m 0755 voice_keyer/voice_keyer.sh $(APPDATADIR)/voice_keyer/voice_keyer.sh
	install -m 0644 voice_keyer/README $(APPDATADIR)/voice_keyer/README
	install -m 0644 voice_keyer/F10.mp3 $(APPDATADIR)/voice_keyer/F10.mp3
	install -m 0644 zipcodes/* $(APPDATADIR)/zipcodes/
	cp -R images/* $(APPDATADIR)/images/
	install -m 0644 src/changelog.html $(APPDATADIR)/changelog.html
	@# Generate .icns icon from PNGs
	rm -rf $(tmpdir)/cqrlog-icon.iconset
	mkdir -p $(tmpdir)/cqrlog-icon.iconset
	sips -z 16 16 images/icon/32x32/cqrlog.png --out $(tmpdir)/cqrlog-icon.iconset/icon_16x16.png > /dev/null 2>&1
	cp images/icon/32x32/cqrlog.png $(tmpdir)/cqrlog-icon.iconset/icon_16x16@2x.png
	cp images/icon/32x32/cqrlog.png $(tmpdir)/cqrlog-icon.iconset/icon_32x32.png
	cp images/icon/64x64/cqrlog.png $(tmpdir)/cqrlog-icon.iconset/icon_32x32@2x.png
	cp images/icon/64x64/cqrlog.png $(tmpdir)/cqrlog-icon.iconset/icon_64x64.png
	cp images/icon/128x128/cqrlog.png $(tmpdir)/cqrlog-icon.iconset/icon_128x128.png
	cp images/icon/256x256/cqrlog.png $(tmpdir)/cqrlog-icon.iconset/icon_128x128@2x.png
	cp images/icon/256x256/cqrlog.png $(tmpdir)/cqrlog-icon.iconset/icon_256x256.png
	iconutil -c icns $(tmpdir)/cqrlog-icon.iconset -o $(APPRESDIR)/cqrlog.icns
	rm -rf $(tmpdir)/cqrlog-icon.iconset
	@# Generate Info.plist
	@printf '<?xml version="1.0" encoding="UTF-8"?>\n\
	<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n\
	<plist version="1.0">\n\
	<dict>\n\
	  <key>CFBundleExecutable</key>\n\
	  <string>cqrlog-launcher</string>\n\
	  <key>CFBundleIconFile</key>\n\
	  <string>cqrlog</string>\n\
	  <key>CFBundleIdentifier</key>\n\
	  <string>com.ok2cqr.cqrlog</string>\n\
	  <key>CFBundleName</key>\n\
	  <string>CQRLOG</string>\n\
	  <key>CFBundleDisplayName</key>\n\
	  <string>CQRLOG</string>\n\
	  <key>CFBundlePackageType</key>\n\
	  <string>APPL</string>\n\
	  <key>CFBundleShortVersionString</key>\n\
	  <string>$(CQR_VERSION)</string>\n\
	  <key>CFBundleVersion</key>\n\
	  <string>$(CQR_BUILD)</string>\n\
	  <key>LSMinimumSystemVersion</key>\n\
	  <string>$(MACOS_MIN)</string>\n\
	  <key>NSHighResolutionCapable</key>\n\
	  <true/>\n\
	</dict>\n\
	</plist>\n' > $(APPCONTENTS)/Info.plist
	@# Bundle external libraries and tools
	install -d $(APPFWDIR)
	@echo "Bundling libraries from $(BREW_PREFIX)..."
	@# Copy libraries
	cp $(BREW_PREFIX)/opt/openssl@3/lib/libssl.3.dylib $(APPFWDIR)/
	cp $(BREW_PREFIX)/opt/openssl@3/lib/libcrypto.3.dylib $(APPFWDIR)/
	cp $(BREW_PREFIX)/opt/mariadb/lib/libmariadb.3.dylib $(APPFWDIR)/
	cp $(BREW_PREFIX)/opt/hamlib/lib/libhamlib.4.dylib $(APPFWDIR)/
	cp $(BREW_PREFIX)/opt/libusb/lib/libusb-1.0.0.dylib $(APPFWDIR)/
	@# SQLite logs: dlopen()ed from here by uSqliteConnection (the system copy
	@# can be older than the 3.44 CQRLOG needs); only system libs below it
	cp $(BREW_PREFIX)/opt/sqlite/lib/libsqlite3.0.dylib $(APPFWDIR)/
	chmod 755 $(APPFWDIR)/*.dylib
	@# Copy rigctld / rotctld
	cp $(BREW_PREFIX)/opt/hamlib/bin/rigctld $(APPMACOSDIR)/
	cp $(BREW_PREFIX)/opt/hamlib/bin/rotctld $(APPMACOSDIR)/
	chmod 755 $(APPMACOSDIR)/rigctld $(APPMACOSDIR)/rotctld
	@# Own names first, so that foreign_libs lists only what a file needs
	@for lib in $(APPFWDIR)/*.dylib; do \
	  install_name_tool -id @loader_path/$$(basename "$$lib") "$$lib" || exit 1; \
	done
	@# What the Homebrew libraries above need changes with their updates
	@# (libmariadb moved to OpenSSL 4): copy it until nothing is missing
	@added=1; while [ -n "$$added" ]; do \
	  added=; \
	  for target in $(BUNDLED_BINARIES); do \
	    for dep in $$($(call foreign_libs,$$target)); do \
	      lib=$$(basename "$$dep"); \
	      [ -f "$(APPFWDIR)/$$lib" ] && continue; \
	      echo "  adding $$lib (needed by $$(basename "$$target"))"; \
	      cp "$$dep" "$(APPFWDIR)/$$lib" || exit 1; \
	      chmod 755 "$(APPFWDIR)/$$lib"; \
	      install_name_tool -id "@loader_path/$$lib" "$(APPFWDIR)/$$lib" || exit 1; \
	      added=1; \
	    done; \
	  done; \
	done
	@# Point the references into the bundle
	@for target in $(BUNDLED_BINARIES); do \
	  case "$$target" in \
	    */Frameworks/*) dir="@loader_path" ;; \
	    *)              dir="@executable_path/../Frameworks" ;; \
	  esac; \
	  for dep in $$($(call foreign_libs,$$target)); do \
	    install_name_tool -change "$$dep" "$$dir/$$(basename "$$dep")" "$$target" || exit 1; \
	  done; \
	done
	@# A library left outside the bundle works only on the machine that built it
	@for target in $(BUNDLED_BINARIES) $(APPMACOSDIR)/cqrlog; do \
	  left=$$($(call foreign_libs,$$target)); \
	  if [ -n "$$left" ]; then \
	    echo "ERROR: $$target needs libraries outside the bundle: $$left"; exit 1; \
	  fi; \
	done
	@# Re-sign after modification
	codesign --force --sign - --timestamp=none $(APPFWDIR)/*.dylib $(APPMACOSDIR)/rigctld $(APPMACOSDIR)/rotctld
	@echo "Application bundle created at $(APPBUNDLE)"

# Code signing and notarization. Notarization needs one-time credential setup:
#   xcrun notarytool store-credentials cqrlog \
#     --apple-id <apple-id-email> --team-id Z6YWGVCB3Q
# (asks for an app-specific password from https://account.apple.com)
SIGN_IDENTITY  ?= Developer ID Application: CalmBit s.r.o. (Z6YWGVCB3Q)
NOTARY_PROFILE ?= cqrlog
ENTITLEMENTS    = $(tmpdir)/cqrlog-entitlements.plist
# The hardened runtime needs every library signed by the same team; with an ad hoc
# signature (SIGN_IDENTITY=-) it would stop rigctld and rotctld loading theirs
HARDENED_RUNTIME = $(if $(filter -,$(SIGN_IDENTITY)),,--options runtime)

sign_macos:
	@echo "Signing bundle with '$(SIGN_IDENTITY)'..."
	@printf '<?xml version="1.0" encoding="UTF-8"?>\n\
	<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n\
	<plist version="1.0">\n\
	<dict>\n\
	  <key>com.apple.security.cs.disable-library-validation</key>\n\
	  <true/>\n\
	</dict>\n\
	</plist>\n' > $(ENTITLEMENTS)
	@# Strip Finder metadata (resource forks etc.) that codesign refuses
	xattr -cr $(APPBUNDLE)
	find $(APPBUNDLE) -name .DS_Store -delete
	codesign --force --timestamp $(HARDENED_RUNTIME) --sign "$(SIGN_IDENTITY)" \
	  $(APPFWDIR)/*.dylib
	codesign --force --timestamp $(HARDENED_RUNTIME) --sign "$(SIGN_IDENTITY)" \
	  $(APPMACOSDIR)/rigctld $(APPMACOSDIR)/rotctld
	codesign --force --timestamp $(HARDENED_RUNTIME) \
	  --entitlements $(ENTITLEMENTS) --sign "$(SIGN_IDENTITY)" \
	  $(APPMACOSDIR)/cqrlog
	codesign --force --timestamp $(HARDENED_RUNTIME) \
	  --entitlements $(ENTITLEMENTS) --sign "$(SIGN_IDENTITY)" \
	  $(APPBUNDLE)
	codesign --verify --strict --deep $(APPBUNDLE)
	@echo "Bundle signed."

DMGNAME = CQRLOG-$(CQR_VERSION)-macOS

# Builds and signs the DMG (shared by dmg and test-dmg)
dmg_create: install_macos sign_macos
	@echo "Creating DMG..."
	rm -f $(DESTDIR)/$(DMGNAME).dmg
	rm -rf $(tmpdir)/cqrlog-dmg
	mkdir -p $(tmpdir)/cqrlog-dmg
	ditto $(APPBUNDLE) $(tmpdir)/cqrlog-dmg/CQRLOG.app
	ln -s /Applications $(tmpdir)/cqrlog-dmg/Applications
	hdiutil create -volname "CQRLOG" -srcfolder $(tmpdir)/cqrlog-dmg \
	  -ov -format UDZO $(DESTDIR)/$(DMGNAME).dmg
	rm -rf $(tmpdir)/cqrlog-dmg
	codesign --force --timestamp --sign "$(SIGN_IDENTITY)" $(DESTDIR)/$(DMGNAME).dmg

dmg: dmg_create
	@echo "Notarizing (Apple usually takes 1-5 minutes)..."
	xcrun notarytool submit $(DESTDIR)/$(DMGNAME).dmg \
	  --keychain-profile "$(NOTARY_PROFILE)" --wait
	xcrun stapler staple $(DESTDIR)/$(DMGNAME).dmg
	spctl -a -t open --context context:primary-signature $(DESTDIR)/$(DMGNAME).dmg
	@echo "Signed and notarized DMG created at $(DESTDIR)/$(DMGNAME).dmg"

# Uploads the DMG made by 'make dmg' to the GitHub release v$(CQR_VERSION)
# (draft or published) and rebuilds cqrlog.ok2cqr.com so its Download section
# links to it right away. Needs gh logged in with write access to both repos.
dmg-upload:
	test -f $(DESTDIR)/$(DMGNAME).dmg || { echo "$(DESTDIR)/$(DMGNAME).dmg not found, run 'make dmg' first"; exit 1; }
	gh release upload v$(CQR_VERSION) $(DESTDIR)/$(DMGNAME).dmg --repo ok2cqr/cqrlog --clobber
	gh workflow run pages.yml --repo ok2cqr/cqrlog.ok2cqr.com
	@echo "DMG uploaded to v$(CQR_VERSION), website rebuild started"

# Signed but NOT notarized — for local testing only (Gatekeeper may complain
# on other machines; right-click > Open, or: xattr -dr com.apple.quarantine CQRLOG.app)
test-dmg: dmg_create
	@echo "Signed (NOT notarized) test DMG created at $(DESTDIR)/$(DMGNAME).dmg"

# ---------------------------------------------------------------------------
# Linux packaging targets (AppImage / deb / Docker). Imported from PR #564
# (Pavel, CO7WT). These are Linux-only and used mainly by the GitHub Actions
# workflows; they are NOT prerequisites of the cross-platform build targets so
# the macOS build is left untouched.
# ---------------------------------------------------------------------------

dependencies: ## Install all dependencies assuming a Ubuntu 26.04 LTS machine
	if [ -e /usr/bin/fpc ]; then \
		echo "Dependencies already installed" ; \
	else \
		sudo apt-get update && sudo apt-get install -y \
		build-essential git lazarus-ide lcl lcl-qt5 lcl-nogui \
		lcl-units lcl-utils lazarus lazarus-doc \
		lazarus-src fp-units-misc fp-units-rtl \
		fp-utils fpc fpc-source libssl-dev libfl-dev \
		libqt5pas1 libqt5pas-dev libqt6pas-dev libfuse2t64 libsquashfuse0 \
		wget devscripts debhelper qt5-qmake-bin qtchooser \
		mariadb-server mariadb-client libsqlite3-0 ; \
	fi

hamlib: dependencies ## Install latest hamlib 4.5.5 from git.
	if [ -e /lib/libhamlib.so.4 ]; then \
		echo "Hamlib already installed" ; \
	else \
		cd /tmp && \
		git clone https://github.com/Hamlib/Hamlib.git && \
		cd Hamlib && \
		git checkout Hamlib-4.5.5 && \
		./bootstrap && \
		./configure && \
		make -j4 && \
		sudo env DESTDIR= make install && \
		sudo cp /usr/local/lib/libhamlib* /lib/ ; \
	fi

appimage: dependencies clean cqrlog hamlib ## Build an appimage (Linux, QT6)
	./tools/appimage.sh QT6

appimage-qt5: dependencies clean cqrlog_qt5 hamlib ## Build an appimage (Linux, QT5)
	./tools/appimage.sh QT5

docker-image: ## Build the docker image to allow a docker build
	cd docker-build && docker build -t pavelmc/cqrlog-build:latest .

docker: ## Pull the pre-built docker image from the internet (~2Gb)
	if command -v docker > /dev/null 2>&1 ; then \
		docker pull pavelmc/cqrlog-build ; \
	else \
		echo "Docker is not installed" && exit 1 ; \
	fi

docker-build: docker ## Build it with a docker image to keep your system clean
	docker run --rm -ti -u root \
	-v $(PWD):/cqrlog \
	-v /usr/local/cqrlog:/usr/local/cqrlog \
	--device /dev/fuse \
	--cap-add SYS_ADMIN \
	--security-opt apparmor:unconfined \
	pavelmc/cqrlog-build \
	make cqrlog

docker-install: docker-build ## Install the files to the system using the binaries from the docker build
	docker run --rm -ti -u root \
	-v $(PWD):/cqrlog \
	-v /usr/local/cqrlog:/usr/local/cqrlog \
	--device /dev/fuse \
	--cap-add SYS_ADMIN \
	--security-opt apparmor:unconfined \
	pavelmc/cqrlog-build \
	make install

docker-appimage: docker-build ## Build an appimage using the binaries from the docker build, GTK2
	docker run --rm -ti -u root \
	-v $(PWD):/cqrlog \
	-v /usr/local/cqrlog:/usr/local/cqrlog \
	--device /dev/fuse \
	--cap-add SYS_ADMIN \
	--security-opt apparmor:unconfined \
	pavelmc/cqrlog-build \
	make appimage

docker-appimage-qt5: docker-build ## Build an appimage using the binaries from the docker build, QT5
	docker run --rm -ti -u root \
	-v $(PWD):/cqrlog \
	-v /usr/local/cqrlog:/usr/local/cqrlog \
	--device /dev/fuse \
	--cap-add SYS_ADMIN \
	--security-opt apparmor:unconfined \
	pavelmc/cqrlog-build \
	make appimage-qt5

docker-deb: docker ## Build a deb package using the binaries from the docker build
	docker run --rm -ti -u root \
	-v $(PWD):/cqrlog \
	-v /usr/local/cqrlog:/usr/local/cqrlog \
	--device /dev/fuse \
	--cap-add SYS_ADMIN \
	--security-opt apparmor:unconfined \
	pavelmc/cqrlog-build \
	make deb

docker-deb-src: docker-build ## Build a deb-src package using the binaries from the docker build
	docker run --rm -ti -u root \
	-v $(PWD):/cqrlog \
	-v /usr/local/cqrlog:/usr/local/cqrlog \
	--device /dev/fuse \
	--cap-add SYS_ADMIN \
	--security-opt apparmor:unconfined \
	pavelmc/cqrlog-build \
	make deb_src

# RPM in a throwaway Fedora container (native arch of the docker host)
RPM_FEDORA ?= 44
docker-rpm: ## Build an rpm package inside a fedora container
	docker run --rm -v $(PWD):/cqrlog -w /cqrlog fedora:$(RPM_FEDORA) bash -c '\
		dnf -y install rpm-build dnf-plugins-core git && \
		dnf -y builddep rpm/cqrlog.spec && \
		git config --global --add safe.directory /cqrlog && \
		make rpm'

# Flatpak (Qt6, self-hosted single-file bundle) -------------------------------
FLATPAK_ID       = com.cqrlog.cqrlog
FLATPAK_MANIFEST = flatpak/$(FLATPAK_ID).yml
FLATPAK_RUNTIME  = 6.10
# Keep builder state OUTSIDE the source tree: the cqrlog module pulls in the
# repo via a `dir` source, so a state dir under the repo would be copied into
# itself.
FLATPAK_WORK     ?= $(tmpdir)/cqrlog-flatpak
FLATPAK_BUNDLE   ?= cqrlog.flatpak
# flatpak-builder runs NCPU jobs by default; each cc1plus on the libQt6Pas
# bindings needs ~1.5 GiB, so a small Docker VM gets OOM-killed. Cap the job
# count by RAM (min 1, max NCPU).
FLATPAK_JOBS     ?= $(shell awk -v n=$$(nproc) '/^MemTotal/ {j=int($$2/1572864); if (j<1) j=1; if (j>n) j=n; print j}' /proc/meminfo)

flatpak: ## Build a single-file flatpak bundle (needs flatpak + flatpak-builder + org.kde.Sdk//6.10)
	flatpak --user remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
	flatpak --user install -y flathub org.kde.Platform//$(FLATPAK_RUNTIME) org.kde.Sdk//$(FLATPAK_RUNTIME)
	flatpak-builder --user --force-clean --install-deps-from=flathub --jobs=$(FLATPAK_JOBS) \
		--state-dir=$(FLATPAK_WORK)/state --repo=$(FLATPAK_WORK)/repo \
		$(FLATPAK_WORK)/build $(FLATPAK_MANIFEST)
	flatpak build-bundle $(FLATPAK_WORK)/repo $(FLATPAK_BUNDLE) $(FLATPAK_ID)
	@echo "Flatpak bundle created: $(FLATPAK_BUNDLE)"

docker-flatpak: ## Build the flatpak bundle inside a Fedora flatpak-builder container
	docker build -t cqrlog-flatpak-build flatpak/
	docker run --rm --privileged \
		-v $(PWD):/build -w /build \
		cqrlog-flatpak-build make flatpak

# Forms saved from Lazarus on macOS carry Cocoa control sizes; tools/lfm_layout.py
# simulates the Qt layout and fails on overlaps/clipping and on collapsed
# comboboxes. Only forms already converted to anchors are gated here; lint
# everything with: make lint-lfm LFM_LINT_FILES='src/*.lfm'
LFM_LINT_FILES ?= src/fPreferences.lfm src/fNewQSO.lfm src/fBandMapGfx.lfm

lint-lfm: ## Check Lazarus forms for layout that breaks on Qt/GTK (tools/lfm_layout.py)
	python3 tools/lfm_layout.py lint $(LFM_LINT_FILES)

# Unit tests. The Pascal suites are built with plain fpc (no LCL, no MySQL), so
# they do not need lazbuild nor a widget set.
FPC ?= $(or $(shell command -v fpc 2>/dev/null),$(firstword $(wildcard $(HOME)/fpcupdeluxe/fpc/bin/*/fpc)),fpc)

test: ## Run the unit tests (shared core, RBN receive path, DXCC parser, lfm layout tool)
	$(MAKE) -C src/core test FPC=$(FPC)
	$(MAKE) -C src/rbn test FPC=$(FPC)
	$(MAKE) -C src/dxcc-parser test FPC=$(FPC)
	cd tools && python3 -m unittest -q test_lfm_layout

# The country file set CQRLOG ships is what a fresh install starts with; refresh
# it before a release. ctyfiles/ver.dat is the date of the set and what the
# program compares with the published one (file timestamps do not survive git
# or a package install). qslmgr.csv is not part of the set and stays as it is.
CTY_URL ?= https://ok2cqr.github.io/cqrlog-cnty-files
CTY_TMP  = cty-update.tmp

update-ctyfiles: ## Refresh ctyfiles/ from the published country file set (before a release)
	rm -rf $(CTY_TMP)
	mkdir -p $(CTY_TMP)/set
	curl -fsSL -o $(CTY_TMP)/cqrlog-cty.tar.gz $(CTY_URL)/cqrlog-cty.tar.gz
	curl -fsSL -o $(CTY_TMP)/ver.dat $(CTY_URL)/ver.dat
	tar -xzf $(CTY_TMP)/cqrlog-cty.tar.gz -C $(CTY_TMP)/set
	@# sets published before ver.dat was one of their members
	test -f $(CTY_TMP)/set/ver.dat || cp $(CTY_TMP)/ver.dat $(CTY_TMP)/set/ver.dat
	grep -Eqx '[0-9]{4}-[0-9]{2}-[0-9]{2}' $(CTY_TMP)/set/ver.dat
	test -s $(CTY_TMP)/set/Country.tab
	cp $(CTY_TMP)/set/* ctyfiles/
	rm -rf $(CTY_TMP)
	@echo "ctyfiles/ now holds the set of $$(cat ctyfiles/ver.dat)"

help: ## List the make options available
	@grep -E '^[a-zA-Z0-9_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m%-30s\033[0m %s\n", $$1, $$2}'
