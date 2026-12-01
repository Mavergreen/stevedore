name: release

on:
  push:
    branches-ignore: ['renovate/**']
  pull_request:
    branches: [main]
  workflow_dispatch:
    inputs:
      apple_oracle:
        description: "Run the combined Apple oracle and native arm64 gate (coordinate capacity first)"
        type: boolean
        default: false
      repackage:
        description: "Publish a packaging-only .N+1 even though this declared state is released"
        type: boolean
        default: false
      reconcile:
        description: "Set by the nightly reconcile backstop"
        type: boolean
        default: false

permissions:
  contents: read

# spec: shipyard SKILL.md "Release workflow" -- a run that can publish is alone in its group
concurrency:
  group: >-
    release-${{ github.event_name == 'pull_request' && github.ref || github.run_id }}
  cancel-in-progress: ${{ github.event_name == 'pull_request' }}

jobs:
  # spec: shipyard SKILL.md "Versioning" and "A release is a declared state, not an event" -- a push builds and
  #       never publishes; a dispatch on main publishes when no release carries this declared state, or always
  #       with repackage; repackage-on-ingredient-bump.yml and reconcile.yml are the dispatches that follow
  #       an ingredient bump
  ver:
    runs-on: ubuntu-latest
    timeout-minutes: 10
    outputs:
      version: ${{ steps.ver.outputs.ver }}
      publish: ${{ steps.ver.outputs.publish }}
    steps:
      - uses: actions/checkout@v7
        with: { fetch-depth: 0, persist-credentials: false }
      - uses: Mavergreen/shipyard/.github/actions/install@v1
      - name: Version (YYYYMMDD.N) + publish decision
        id: ver
        env:
          REPACKAGE: ${{ inputs.repackage }}
          GH_TOKEN: ${{ github.token }}
        run: |
          set -eu
          mode="$(sh "$SHIPYARD_SCRIPTS/release-mode.sh")"
          ver="$(sh "$SHIPYARD_SCRIPTS/release-version.sh" --product stevedore --mode "$mode")"
          pub=no
          if [ "$GITHUB_REF" = refs/heads/main ] && [ "$GITHUB_EVENT_NAME" = workflow_dispatch ]; then
            if [ "$REPACKAGE" = true ]; then
              pub=yes
            else
              digest="$(sh "$SHIPYARD_SCRIPTS/release-state.sh")"
              answer="$(sh "$SHIPYARD_SCRIPTS/release-needed.sh" --digest "$digest" --version "$ver")"
              echo "release-needed: $answer"
              if [ "$answer" = PUBLISH ]; then pub=yes; fi
            fi
          fi
          { echo "ver=$ver"; echo "publish=$pub"; } >> "$GITHUB_OUTPUT"
          echo "version=$ver publish=$pub"

  version-check:
    needs: ver
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - uses: actions/checkout@v7
        with: { fetch-depth: 0, persist-credentials: false }
      - uses: Mavergreen/shipyard/.github/actions/install@v1
      - name: Check the version and release notes before any build or Apple gate
        env:
          PUBLISHING: ${{ needs.ver.outputs.publish }}
        run: |
          set -eu
          mode="$(sh "$SHIPYARD_SCRIPTS/release-mode.sh")"
          V="$(sh "$SHIPYARD_SCRIPTS/release-version.sh" --product stevedore --mode "$mode")"
          sh "$SHIPYARD_SCRIPTS/check-release-version.sh" --product stevedore --version "$V" \
            --sha "$GITHUB_SHA" --publishing "$PUBLISHING" --mode "$mode"

  build-linux:
    needs: [ver, version-check]
    runs-on: ubuntu-latest
    timeout-minutes: 30
    steps:
      - uses: actions/checkout@v7
        with: { persist-credentials: false }
      - uses: Mavergreen/shipyard/.github/actions/install@v1
      - name: Build out of tree
        run: echo "MAVERICKS_BUILD_ROOT=$RUNNER_TEMP/mm-build" >> "$GITHUB_ENV"
      - name: The suites read payloads with cpio
        run: command -v cpio || { sudo apt-get update -qq && sudo apt-get install -y -qq cpio; }
      - name: Pin the version the ver job resolved
        env:
          VER: ${{ needs.ver.outputs.version }}
        run: printf '%s\n' "$VER" > VERSION
      - name: Record the pre-build tree
        run: sh "$SHIPYARD_SCRIPTS/assert-tree-clean.sh" --record
      - name: Verify the Linux compiler archive pin and selected tree
        run: sh tests/linux/compiler-pin-test.sh
      - name: Build Linux and both Darwin slices with the shared pinned clang22/SDK installer
        run: |
          set -eu
          L="$(STEVEDORE_TARGET=linux sh build/build.sh)"
          D="$(STEVEDORE_TARGET=darwin sh build/build.sh)"
          A="$(ARCH=arm64 STEVEDORE_TARGET=darwin sh build/build.sh)"
          echo "STEVEDORE_LINUX=$L" >> "$GITHUB_ENV"
          mkdir -p "$RUNNER_TEMP/cross-x86_64" "$RUNNER_TEMP/cross-arm64"
          for b in stevedore stevedore-golden stevedore-pin-mismatch stevedore-component-limits stevedore-cpio-limits; do
            cp "$D/$b" "$RUNNER_TEMP/cross-x86_64/"
            cp "$A/$b" "$RUNNER_TEMP/cross-arm64/"
          done
      - name: The Linux stevedore carries this version
        env:
          VER: ${{ needs.ver.outputs.version }}
        run: |
          got="$("$STEVEDORE_LINUX/stevedore" --version)"
          [ "$got" = "stevedore $VER" ] || { echo "::error::the Linux stevedore says '$got', not 'stevedore $VER'"; exit 1; }
      # spec: shipyard SKILL.md "Install layout and identity" and fetch_product_tar.sh -- the Linux deliverable is
      #       opt/mavergreen/stevedore/ alone, owned by root, its mtimes HEAD's commit time, gzipped by stevedore
      - name: Package the Linux tarball
        env:
          VER: ${{ needs.ver.outputs.version }}
        run: |
          set -eu
          s="$RUNNER_TEMP/tar-stage"
          rm -rf "$s"
          mkdir -p "$s/opt/mavergreen/stevedore/bin" dist
          cp "$STEVEDORE_LINUX/stevedore" "$s/opt/mavergreen/stevedore/bin/stevedore"
          chmod 755 "$s/opt" "$s/opt/mavergreen" "$s/opt/mavergreen/stevedore" "$s/opt/mavergreen/stevedore/bin" \
            "$s/opt/mavergreen/stevedore/bin/stevedore"
          out="dist/stevedore-$VER-linux-x86_64.tar.gz"
          tar --sort=name --format=ustar --owner=0 --group=0 --numeric-owner \
            --mtime="@$(git log -1 --format=%ct)" -C "$s" -cf "$RUNNER_TEMP/stevedore.tar" opt
          "$STEVEDORE_LINUX/stevedore" gzip < "$RUNNER_TEMP/stevedore.tar" > "$out"
          tar -tzf "$out" > "$RUNNER_TEMP/listing"
          printf '%s\n' opt/ opt/mavergreen/ opt/mavergreen/stevedore/ opt/mavergreen/stevedore/bin/ \
            opt/mavergreen/stevedore/bin/stevedore > "$RUNNER_TEMP/want"
          diff "$RUNNER_TEMP/want" "$RUNNER_TEMP/listing" || { echo "::error::the tarball holds more or less than opt/mavergreen/stevedore/bin/stevedore"; exit 1; }
          echo "STEVEDORE_TARBALL=$PWD/$out" >> "$GITHUB_ENV"
      - name: Shipyard's product-archive reader takes the tarball, as fetch_product_tar.sh will
        run: |
          set -eu
          x="$RUNNER_TEMP/tarball/stevedore"
          mkdir -p "$(dirname "$x")"
          python3 "$SHIPYARD_SCRIPTS/product-tar.py" "$STEVEDORE_TARBALL" stevedore \
            "$(sha256sum < "$STEVEDORE_TARBALL" | cut -c1-64)" "$x"
          echo "STEVEDORE_FROM_TARBALL=$x/bin/stevedore" >> "$GITHUB_ENV"
      - name: Every host-agnostic suite runs the tarball's stevedore, and none skips
        env:
          STEVEDORE_DETERMINISM_OUT: ${{ runner.temp }}/determinism
        run: STEVEDORE="$STEVEDORE_FROM_TARBALL" STEVEDORE_BUILD="$STEVEDORE_LINUX" sh "$SHIPYARD_SCRIPTS/run-repo-tests.sh" --strict-host
      - uses: actions/upload-artifact@v7
        with:
          name: determinism-release-linux
          path: ${{ runner.temp }}/determinism
          if-no-files-found: error
      - uses: actions/upload-artifact@v7
        with:
          name: dist-linux
          path: dist/*.tar.gz
          if-no-files-found: error
      - uses: actions/upload-artifact@v7
        with:
          name: cross-x86_64
          path: ${{ runner.temp }}/cross-x86_64
          if-no-files-found: error
      - uses: actions/upload-artifact@v7
        with:
          name: cross-arm64
          path: ${{ runner.temp }}/cross-arm64
          if-no-files-found: error
      - name: The build must not have written into the source tree
        run: sh "$SHIPYARD_SCRIPTS/assert-tree-clean.sh"

  package:
    needs: [ver, build-linux]
    if: github.event_name != 'pull_request' || github.event.pull_request.head.repo.full_name != github.repository || startsWith(github.head_ref, 'renovate/')
    runs-on: ubuntu-latest
    timeout-minutes: 45
    steps:
      - uses: actions/checkout@v7
        with: { fetch-depth: 0, persist-credentials: false }
      - uses: Mavergreen/shipyard/.github/actions/install@v1
      - name: Build out of tree
        run: echo "MAVERICKS_BUILD_ROOT=$RUNNER_TEMP/mm-build" >> "$GITHUB_ENV"
      - name: Pin the version the ver job resolved
        env:
          VER: ${{ needs.ver.outputs.version }}
        run: printf '%s\n' "$VER" > VERSION
      - name: The portable pkg readers need cpio
        run: command -v cpio || { sudo apt-get update -qq && sudo apt-get install -y -qq cpio; }
      - name: Record the pre-build tree
        run: sh "$SHIPYARD_SCRIPTS/assert-tree-clean.sh" --record
      - uses: actions/cache@v6
        with:
          path: ~/.cache/mavergreen-clang22
          key: clang22-cross-${{ hashFiles('components/clang22/version') }}
      - uses: actions/download-artifact@v8
        with: { name: cross-x86_64, path: "${{ runner.temp }}/cross-x86_64" }
      - uses: actions/download-artifact@v8
        with: { name: cross-arm64, path: "${{ runner.temp }}/cross-arm64" }
      - uses: actions/download-artifact@v8
        with: { name: dist-linux, path: dist }
      - name: Merge both Linux cross-built Darwin slices
        run: |
          set -eu
          A="$RUNNER_TEMP/cross-arm64"
          chmod 755 "$A"/* "$RUNNER_TEMP/cross-x86_64"/*
          mkdir "$RUNNER_TEMP/linux-packaged"
          tar -xzf dist/*-linux-x86_64.tar.gz -C "$RUNNER_TEMP/linux-packaged"
          echo "STEVEDORE_VERSION_READER=$RUNNER_TEMP/linux-packaged/opt/mavergreen/stevedore/bin/stevedore" >> "$GITHUB_ENV"
          CL="$(sh build/fetch-clang22.sh)"
          "$CL/bin/llvm-lipo" -create "$RUNNER_TEMP/cross-x86_64/stevedore" "$A/stevedore" -output "$RUNNER_TEMP/stevedore"
          chmod 755 "$RUNNER_TEMP/stevedore"
          { echo "LIPO=$CL/bin/llvm-lipo"; echo "OTOOL=$CL/bin/llvm-otool"; echo "NM=$CL/bin/llvm-nm"; echo "STRINGS=$CL/bin/llvm-strings"; } >> "$GITHUB_ENV"
      - name: Both slices are 10.9-safe and record their pinned SDKs
        env:
          MAVERICKS_ALLOW_ARCHS: x86_64 arm64
        run: sh "$SHIPYARD_SCRIPTS/assert_binary_compatible.sh" "$RUNNER_TEMP/stevedore"
      - name: Build the universal Sparkle updater
        run: |
          set -eu
          app="$(sh build/build-updater.sh)"
          reader="$(sh build/fetch-stevedore.sh)/bin/stevedore"
          feed="$("$reader" plist get "$app/Contents/Info.plist" SUFeedURL)"
          [ "$feed" = https://github.com/Mavergreen/stevedore/releases/latest/download/stevedore.xml ] \
            || { echo "::error::the updater polls $feed, not stevedore's feed"; exit 1; }
          echo "STEVEDORE_UPDATER=$app" >> "$GITHUB_ENV"
      - name: Every mtime in the pkg is HEAD's commit time
        run: echo "SOURCE_DATE_EPOCH=$(git log -1 --format=%ct)" >> "$GITHUB_ENV"
      - name: Package the universal pkg and save its inputs for the independent Apple gate
        env:
          STEVEDORE_ORACLE_INPUTS_OUT: ${{ runner.temp }}/oracle-inputs.tar.gz
        run: sh build/package-pkg.sh "$RUNNER_TEMP/stevedore" "$STEVEDORE_UPDATER"
      - name: Ingredient pins are well declared
        run: sh "$SHIPYARD_SCRIPTS/check-ingredient-pins.sh"
      - name: Release notes
        env:
          VER: ${{ needs.ver.outputs.version }}
          GH_TOKEN: ${{ github.token }}
        run: |
          sh "$SHIPYARD_SCRIPTS/release-notes.sh" --tag "$VER" --version "$VER" \
            --product stevedore --min-os 10.9.5 --out dist/RELEASE_NOTES.md
      - name: Record the declared state in the notes
        run: |
          set -eu
          digest="$(sh "$SHIPYARD_SCRIPTS/release-state.sh")"
          sh "$SHIPYARD_SCRIPTS/release-state-record.sh" --notes-file dist/RELEASE_NOTES.md --digest "$digest"
      - name: Sign the pkg and write its feed
        if: needs.ver.outputs.publish == 'yes'
        env:
          SPARKLE_PRIVATE_KEY: ${{ secrets.SPARKLE_PRIVATE_KEY }}
          GH_TOKEN: ${{ github.token }}
          VER: ${{ needs.ver.outputs.version }}
        run: |
          set -eu
          printenv SPARKLE_PRIVATE_KEY | grep -q . || { echo "::error::SPARKLE_PRIVATE_KEY is not visible to this repo"; exit 1; }
          base="https://github.com/${GITHUB_REPOSITORY}/releases/download/$VER"
          sh "$SHIPYARD_SCRIPTS/sign_and_appcast.sh" --product stevedore --feed-dir dist \
            --channel-title "stevedore for Mavericks" --version "$VER" --pkg-url "$base/stevedore-$VER.pkg" \
            --notes-file dist/RELEASE_NOTES.md --pkg "dist/stevedore-$VER.pkg" --min-os 10.9.5
      - name: Unsigned stand-in feed (never published)
        if: needs.ver.outputs.publish != 'yes'
        env:
          VER: ${{ needs.ver.outputs.version }}
        run: sh "$SHIPYARD_SCRIPTS/stand-in-feeds.sh" dist "$VER"
      - name: Artifact conformance
        env:
          VER: ${{ needs.ver.outputs.version }}
        run: |
          set -eu
          facts="$(sh "$SHIPYARD_SCRIPTS/artifact-facts.sh" dist "$VER")"
          printf '%s\n' "$facts" | sh "$SHIPYARD_SCRIPTS/check-artifact-conformance.sh"
      - name: The feed is an upgrade
        if: needs.ver.outputs.publish == 'yes'
        env:
          VER: ${{ needs.ver.outputs.version }}
        run: |
          sh "$SHIPYARD_SCRIPTS/assert_appcast_upgradeable.sh" --appcast dist/stevedore.xml \
            --version "$VER" --tag-glob '[0-9]*.[0-9]*'
      - uses: actions/upload-artifact@v7
        with:
          name: stevedore
          if-no-files-found: error
          path: |
            dist/*.pkg
            dist/*.tar.gz
            dist/build-info.txt
            dist/RELEASE_NOTES.md
            dist/*.xml
      - uses: actions/upload-artifact@v7
        with:
          name: oracle-inputs
          path: ${{ runner.temp }}/oracle-inputs.tar.gz
          if-no-files-found: error
      - name: The build must not have written into the source tree
        run: sh "$SHIPYARD_SCRIPTS/assert-tree-clean.sh"

  # platform: Apple tools and native arm64 are the only paid macOS work. Publication always waits for this gate.
  oracle:
    needs: [ver, build-linux, package]
    if: needs.ver.outputs.publish == 'yes' || inputs.apple_oracle == true
    runs-on: macos-26
    timeout-minutes: 15
    steps:
      - uses: actions/checkout@v7
        with: { persist-credentials: false }
      - uses: Mavergreen/shipyard/.github/actions/install@v1
      - uses: actions/download-artifact@v8
        with: { name: stevedore, path: dist }
      - uses: actions/download-artifact@v8
        with: { name: cross-arm64, path: sd }
      - uses: actions/download-artifact@v8
        with: { name: oracle-inputs, path: oracle }
      - uses: actions/download-artifact@v8
        with: { name: determinism-release-linux, path: determinism-linux }
      - name: Current Apple tools compare the cross-built candidate and the Linux-built release package
        env:
          VER: ${{ needs.ver.outputs.version }}
          STEVEDORE_BUILD: ${{ github.workspace }}/sd
          STEVEDORE_REQUIRE_ORACLE: 1
        run: |
          set -eu
          chmod 755 sd/*
          export SOURCE_DATE_EPOCH="$(git log -1 --format=%ct)"
          STEVEDORE_DETERMINISM_OUT="$PWD/determinism-arm64" sh tests/determinism-test.sh
          cmp determinism-linux/SHA256SUMS determinism-arm64/SHA256SUMS
          sh tests/bom-test.sh
          sh tests/cpio-test.sh
          sh tests/xar-test.sh
          sh tests/component-oracle-test.sh
          sh tests/product-oracle-test.sh
          sh tests/package-pkg-test.sh
          mkdir oracle/work
          tar -xzf oracle/oracle-inputs.tar.gz -C oracle/work
          sh build/oracle-pkg.sh "$PWD/oracle/work" "$PWD/dist/stevedore-$VER.pkg" "$SOURCE_DATE_EPOCH" "$VER"
      - name: The pkg installs here, and its arm64 slice runs
        env:
          VER: ${{ needs.ver.outputs.version }}
        run: |
          set -eu
          sudo installer -pkg "dist/stevedore-$VER.pkg" -target /
          got="$(pkgutil --pkg-info dev.mavergreen.stevedore | sed -n 's/^version: //p')"
          [ "$got" = "$VER" ] || { echo "::error::the receipt says $got, not $VER"; exit 1; }
          got="$(/usr/local/mavergreen/bin/stevedore --version)"
          [ "$got" = "stevedore $VER" ] || { echo "::error::the installed stevedore says '$got', not 'stevedore $VER'"; exit 1; }
          [ "$(uname -m)" = arm64 ] && [ "$(arch)" = arm64 ] || { echo "::error::this runner is not running arm64 natively"; exit 1; }
          upd="/Library/Application Support/Mavergreen/stevedore-updater.app"
          got="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$upd/Contents/Info.plist")"
          [ "$got" = "$VER" ] || { echo "::error::the installed updater says $got, not $VER"; exit 1; }
          /usr/local/bin/mavergreen check

  # spec: shipyard SKILL.md "Acceptance on real 10.9" (check 29) -- this run's own pkg, installed on Mac OS X 10.9,
  #       and every suite run against the stevedore it installed
  on-target:
    needs: [ver, build-linux, package]
    if: github.event_name != 'pull_request' || github.event.pull_request.head.repo.full_name != github.repository || startsWith(github.head_ref, 'renovate/')
    runs-on: ubuntu-latest
    timeout-minutes: 60
    permissions:
      contents: read
      packages: write
    steps:
      - uses: actions/checkout@v7
        with: { persist-credentials: false }
      - uses: Mavergreen/shipyard/.github/actions/install@v1
      - uses: actions/download-artifact@v8
        with: { name: stevedore, path: dist }
      - uses: actions/download-artifact@v8
        with: { name: cross-x86_64, path: sd }
      - name: The guest gets shipyard's whole tree and the test helpers
        run: |
          chmod 755 sd/*
          cp -R "$(dirname "$SHIPYARD_SCRIPTS")" .shipyard
      - name: Install the pkg on Mac OS X 10.9 and run every suite against the stevedore it installed
        uses: Mavergreen/mavericks-vm@v1
        env:
          STEVEDORE_VERSION_UNDER_TEST: ${{ needs.ver.outputs.version }}
        with:
          image-key: ${{ secrets.MAVERICKS_VM_KEY }}
          envs: STEVEDORE_VERSION_UNDER_TEST
          copyback: false
          run: |
            set -eu
            sw_vers
            V="$STEVEDORE_VERSION_UNDER_TEST"
            sudo -n true || { echo "the guest's user cannot sudo without a password, and installer needs root"; exit 1; }
            sudo installer -pkg "dist/stevedore-$V.pkg" -target /
            SD=/usr/local/mavergreen/stevedore/bin/stevedore
            got="$(pkgutil --pkg-info dev.mavergreen.stevedore | sed -n 's/^version: //p')"
            [ "$got" = "$V" ] || { echo "the receipt says $got, not $V"; exit 1; }
            got="$("$SD" plist get /usr/local/mavergreen/stevedore/mavergreen.plist version)"
            [ "$got" = "$V" ] || { echo "the installed manifest says $got, not $V"; exit 1; }
            got="$(/usr/local/mavergreen/bin/stevedore --version)"
            [ "$got" = "stevedore $V" ] || { echo "the installed stevedore says '$got', not 'stevedore $V'"; exit 1; }
            got="$("$SD" plist get "/Library/Application Support/Mavergreen/stevedore-updater.app/Contents/Info.plist" CFBundleShortVersionString)"
            [ "$got" = "$V" ] || { echo "the installed updater says $got, not $V"; exit 1; }
            [ -f /Library/LaunchAgents/dev.mavergreen.stevedore-updatecheck.plist ] || { echo "the updater's daily check is not installed"; exit 1; }
            /usr/local/bin/mavergreen check
            rc=0
            STEVEDORE="$SD" STEVEDORE_BUILD="$PWD/sd" SHIPYARD_SCRIPTS="$PWD/.shipyard/scripts" STEVEDORE_REQUIRE_ORACLE=1 \
              sh .shipyard/scripts/run-repo-tests.sh --strict-host > tests.log 2>&1 || rc=$?
            cat tests.log
            [ "$rc" -eq 0 ] || exit 1
            if grep '^SKIP ' tests.log; then echo "a suite skipped on 10.9, where every one of them must run"; exit 1; fi

  # spec: shipyard SKILL.md "Sparkle updater" -- no log of a signing run, and no file about to be released,
  #       carries a piece of the key; a build that fails after signing left logs too
  scan:
    needs: [ver, package]
    if: always() && needs.ver.outputs.publish == 'yes' && github.ref == 'refs/heads/main'
    permissions: { actions: read, contents: read }
    uses: Mavergreen/shipyard/.github/workflows/scan-for-key.yml@v1
    with: { artifact: stevedore }
    secrets: { SPARKLE_PRIVATE_KEY: "${{ secrets.SPARKLE_PRIVATE_KEY }}" }

  publish:
    needs: [ver, package, on-target, oracle, scan]
    if: needs.ver.outputs.publish == 'yes' && github.ref == 'refs/heads/main'
    permissions: { contents: write }
    uses: Mavergreen/shipyard/.github/workflows/publish-release.yml@v1
    with: { product: stevedore, version: "${{ needs.ver.outputs.version }}", artifact: stevedore }
