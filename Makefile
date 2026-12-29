SHELL_SCRIPTS := script/app_bundle.sh script/build_and_run.sh script/package.sh script/layout_dmg.sh script/install_latest.sh script/install_agent_tools.sh script/sparkle.sh script/test.sh script/test_app_bundle.sh script/test_install_latest.sh script/test_install_agent_tools.sh script/version.sh

.PHONY: build check run package install-latest install-agent-tools release status

VERSION ?=

build:
	swift build

check:
	./script/test.sh
	./script/test_install_latest.sh
	./script/test_app_bundle.sh
	./script/test_install_agent_tools.sh
	@for script in $(SHELL_SCRIPTS); do \
		bash -n "$$script" || exit 1; \
	done
	@# Shared sources are mirrored by hand. A standalone checkout must still build.
	@for shared in ../ato/Sources/AtoApp/Shared ../nee/Sources/Nee/Shared; do \
		if [ -d "$$shared" ] && ! diff -r Sources/CC/Shared "$$shared"; then \
			echo "Sources/CC/Shared differs from $$shared. Apply the change to every copy." >&2; \
			exit 1; \
		fi; \
	done

run:
	./script/build_and_run.sh

package:
	CC_VERSION="$(VERSION)" ./script/package.sh

install-latest:
	./script/install_latest.sh

install-agent-tools:
	./script/install_agent_tools.sh

release:
	@set -eu; \
	version=$$(CC_VERSION="$(VERSION)" bash script/version.sh); \
	test "$(VERSION)" = "v$$version" && test "$$version" != 0.0.0 || { echo "usage: make release VERSION=vX.Y.Z" >&2; exit 2; }; \
	revision=$$(git rev-parse HEAD); \
	test -z "$$(git status --porcelain)" && test "$$revision" = "$$(git ls-remote origin refs/heads/main | cut -f1)" || \
	  { echo "Release requires a clean checkout of the published main commit." >&2; exit 1; }; \
	CC_VERSION="$$version" CC_UNIVERSAL=1 ./script/package.sh; \
	gh release create "v$$version" --draft --target "$$revision" --title "v$$version" --notes "cc: for macOS." \
	  dist/cc-macos.dmg dist/cc-macos.zip dist/appcast.xml

status:
	git status -sb
