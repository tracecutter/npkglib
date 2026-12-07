.PHONY: FORCE all help init init-git init-git-sanitize init-git-fork init-gh \
		refresh reinstate reincarnate \
		clean clean-pyc clean-build clean-docs clean-bak \
		check check-sys check-types check-readme check-docs-ok check-lint check-style check-version reformat \
		test test-one test-verbose \
		docs docs-sync docs-ok \
		preflight preflight-build dist release release-guard validate-npkg \
		pub-guard pub-gh pub-docs pub-pypi pub-brew \
		status corpus

FORCE:

.DEFAULT_GOAL := refresh

MAKEFLAGS += --no-print-directory

# Require pfig
PFIG := $(shell command -v pfig 2>/dev/null)
ifeq ($(PFIG),)
$(error ❌ pfig is required. Install via: pipx install npkg-pfig)
endif

# exported variables
export PROJECT_NAME	:= $(shell pfig get -N 2>/dev/null)
export VERSION		:= $(shell pfig get -V 2>/dev/null)
export DIST_NAME	:= $(shell pfig get -D 2>/dev/null)

# integrity check
ifeq ($(strip $(PROJECT_NAME)),)
$(error ❌ Unable to determine project name)
endif

ifeq ($(strip $(VERSION)),)
$(error ❌ Unable to determine project version)
endif

ifeq ($(strip $(DIST_NAME)),)
$(error ❌ Unable to determine distribution name)
endif

# git tag state
BRANCH				:= $(shell git rev-parse --abbrev-ref HEAD)
TAG					:= $(if $(filter main,$(BRANCH)),v$(VERSION),$(BRANCH)/v$(VERSION))

# Project metadata
DOCS_ROOT			:= $(or $(shell pfig get key tool.xsym.docs-dir 2>/dev/null),docs)

DOCS_TOOLS			:= $(filter-out __%,$(notdir $(patsubst %/Makefile,%,$(wildcard $(DOCS_ROOT)/*/Makefile))))
DEV_MANPATH			:= $(abspath $(DOCS_ROOT)/xsym/_build/manpage)
ASSETS_DIR			:= $(PROJECT_NAME)/_assets
README_BUILD		:= $(DOCS_ROOT)/xsym/_build/readme/README.md
README_ROOT			:= README.md
DOCS_OUTPUTS		?= $(README_ROOT)
DOCS_OK_TAG			:= $(if $(filter main,$(BRANCH)),docs-ok,npkg-docs-ok/$(BRANCH))
BREWREPO			:= homebrew-$(PROJECT_NAME)

# Does this project need to be executed in-situ within target project?
NPKG_TYPE			:= $(or $(shell pfig get key tool.npkg.type 2>/dev/null),external)
NPKG_ROLE			:= $(or $(shell pfig get key tool.npkg.role 2>/dev/null),tool)

IS_IN_SITU			:= $(if $(filter in-situ,$(NPKG_TYPE)),1,0)
IS_EXTERNAL			:= $(if $(filter external,$(NPKG_TYPE)),1,0)
IS_TOOL				:= $(if $(filter tool,$(NPKG_ROLE)),1,0)
IS_PACKAGE			:= $(if $(filter package,$(NPKG_ROLE)),1,0)

INIT_STAMP			= .init_stamp

# ------------------------------------------------------------
# 🔒 Development safety checks
# ------------------------------------------------------------

# expected venv = current directory name
EXPECTED_VENV := $(notdir $(CURDIR))

define ensure-venv-active
	@if [ -z "$${VIRTUAL_ENV}" ]; then \
		echo "❌ ERROR: No virtualenv active."; \
		echo "   Expected: $(EXPECTED_VENV)"; \
		exit 1; \
	fi
endef

define ensure-correct-venv
	@if [ "$(EXPECTED_VENV)" != "$$(basename $$VIRTUAL_ENV)" ]; then \
		echo "❌ ERROR: Wrong virtualenv active: $$(basename $$VIRTUAL_ENV)"; \
		echo "   Expected: $(EXPECTED_VENV)"; \
		exit 1; \
	fi
endef


all:
	$(MAKE) clean
	$(MAKE) refresh
	$(MAKE) docs
	$(MAKE) docs-sync
	$(MAKE) check
	$(MAKE) test

help:
	@echo "init - populate a virtual env project with required dependencies"
	@echo "init-git - create, initilize, and commit initial local git repo"
	@echo "init-git-sanitize - sanitize (reset) an existing git repo"
	@echo "init-git-fork - clean a forked git repo to be untagged"
	@echo "init-gh - create github remote and push project to GitHub"
	@echo "refresh - refresh $(PROJECT_NAME) into active venv (editable)"
	@echo "reinstate - reinstantiate $(PROJECT_NAME) with latest dependencies."
	@echo "reincarnate - rebuild $(PROJECT_NAME) venv from scratch."
	@echo "clean - full clean of all artifacts and backup files"
	@echo "clean-pyc - remove Python file artifacts"
	@echo "clean-build - remove build artifacts"
	@echo "clean-docs - remove doc build artifacts"
	@echo "clean-bak - remove backup files"
	@echo "check - execute all checks including lint and style compliance"
	@echo "check-sys - check all system dependencies"
	@echo "check-readme - check readme matches current usage"
	@echo "check-lint - check for lint using ruff"
	@echo "check-style - check style compliance with black"
	@echo "check-types - check types with mypy"
	@echo "reformat - reformat all python files to comply with black style"
	@echo "test - run tests"
	@echo "test-one - run one test quickly"
	@echo "test-verbose - run tests verbosely"
	@echo "docs-ok - approve the current published documentation for release"
	@echo "docs - generate standard documentation (readme, manpages, ...)"
	@echo "docs-sync - publish xsym artifacts and then generate standard documentation (sphinx, ...)"
	@echo "docs-all - generate additional documentation (e.g. PDF, EPUB, ...)"
	@echo "docs-<tool>-all - generate standard documentation from tool (xsym, sphinx)"
	@echo "docs-<tool>-publish - publish documentation from tool build (README.md)"
	@echo "docs-<tool>-clean - remove documentation build artifacts"
	@echo "manpath - print an export MANPATH definition to wire manpages to current shell."
	@echo "preflight - check everything is ready for release"
	@echo "dist - generate full distribution and stage package for release."
	@echo "release - validate, tag, and push"
	@echo "pub-gh - publish the tagged release and distribution artifacts to GitHub"
	@echo "pub-docs - publish documents on GitHub.io"
	@echo "pub-pypi - publish release on PyPi"
	@echo "pub-brew - publish release on GitHub as homebrew tap"

init: $(INIT_STAMP)
	@echo "✅ Project initialization complete."

$(INIT_STAMP):
	$(call ensure-venv-active)
	$(call ensure-correct-venv)

	@echo "🔧 Initializing development environment for $(PROJECT_NAME)…"

	@echo "📦 Installing base development tools…"
	python -m pip install --upgrade pip wheel build twine

	@echo "📦 Installing project in editable mode (dev)…"
	python -m pip install -e ".[dev]"

	@echo "📚 Configuring MANPATH (if applicable)…"
	@if [ "$(IS_TOOL)" = "1" ] && [ "$(IS_EXTERNAL)" = "1" ] && [ -d "$(DEV_MANPATH)" ]; then \
		HOOKDIR="$${VIRTUAL_ENV}/bin/postactivate.d"; \
		HOOK="$$HOOKDIR/$(PROJECT_NAME)-manpath.sh"; \
		MANDEV="$(DEV_MANPATH)"; \
		mkdir -p "$$HOOKDIR"; \
		echo "# $(PROJECT_NAME) dev manpages" > "$$HOOK"; \
		echo "DEV_MANPATH=\"$$MANDEV\"" >> "$$HOOK"; \
		echo "case \":\$$MANPATH:\" in" >> "$$HOOK"; \
		echo "  *:\$$DEV_MANPATH:*) ;;" >> "$$HOOK"; \
		echo "  *) export MANPATH=\"\$$DEV_MANPATH:\$$(manpath)\" ;; " >> "$$HOOK"; \
		echo "esac" >> "$$HOOK"; \
		echo "✔ MANPATH hook installed"; \
		echo ""; \
		echo "ℹ Reactivate the venv to apply:"; \
		echo "  deactivate && source $${VIRTUAL_ENV}/bin/activate"; \
	else \
		echo "ℹ️ Skipping MANPATH hook"; \
	fi

	@echo "🔍 Running initial lint (if applicable)…"
	@if [ "$(IS_TOOL)" = "1" ] && command -v pfig >/dev/null 2>&1; then \
		pfig lint || echo "⚠️ pfig lint reported issues"; \
	else \
		echo "ℹ️ Skipping system lint"; \
	fi

	@touch $(INIT_STAMP)

init-git:
	@if git rev-parse --git-dir >/dev/null 2>&1; then \
		echo "❌ git repo exists, use make init-git-sanitize to sanitize repo."; \
		echo "⚠️  Branches, tags, and remotes will be removed."; \
	else \
		echo "🔧 Initializing local git repo…"; \
		git init; \
		git checkout -b main; \
		git add .; \
		git commit -m 'Initial commit'; \
		echo "✅ Local git repo ready."; \
	fi

init-git-sanitize:
	@if git rev-parse --git-dir >/dev/null 2>&1; then \
		echo "🧹 Sanitizing existing git repository…"; \
		echo "🔀 Ensuring main branch…"; \
		git checkout main 2>/dev/null || git checkout -b main; \
		echo "🗑️ Removing extraneous branches…"; \
		git branch | grep -v "main" | xargs -r git branch -D || true; \
		echo "🏷️ Removing inherited tags…"; \
		git tag -l | xargs -r git tag -d || true; \
		echo "🔗 Removing origin…"; \
		git remote remove origin 2>/dev/null || true; \
		echo "✅ Git repository sanitized."; \
	else \
		echo "❌ Not a git repo, use make init-git."; \
	fi

init-git-fork:
	@if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then \
		echo "❌ Not a git repository; use make init-git."; \
		exit 1; \
	fi
	@echo "🧹 Sanitizing existing forked git repository…"
	@echo "🔀 Ensuring main branch…"
	@git switch main 2>/dev/null || git switch -c main
	@echo "🗑️ Removing inherited local branches…"
	@git for-each-ref --format='%(refname:short)' refs/heads/ | \
		grep -vx 'main' | \
		while IFS= read -r branch; do git branch -D "$$branch"; done
	@echo "🏷️ Removing inherited tags…"
	@git tag -l | while IFS= read -r tag; do git tag -d "$$tag"; done
	@echo "🔗 Removing origin…"
	@if git remote get-url origin >/dev/null 2>&1; then \
		git remote remove origin; \
	fi
	@echo "✅ Git forked repository sanitized."

GH_VISIBILITY ?= private   # or override with: make init-gh GH_VISIBILITY=public

init-gh:
	@if ! command -v gh >/dev/null 2>&1; then \
		echo "❌ GitHub CLI (gh) not installed. Install with: brew install gh"; \
		exit 1; \
	fi
	@if [ ! -d .git ]; then \
		echo "❌ No local git repo. Run: make init-git"; \
		exit 1; \
	fi
	@echo "🐙 Preparing GitHub repository $(PROJECT_NAME)…"
	@if gh repo view $(PROJECT_NAME) >/dev/null 2>&1; then \
		echo "⚠️ GitHub repo already exists; skipping creation."; \
	else \
		echo "📦 Creating GitHub repo: $(PROJECT_NAME) ($(GH_VISIBILITY))"; \
		gh repo create $(PROJECT_NAME) --source=. --$(GH_VISIBILITY); \
	fi
	@echo "🔼 Pushing local history to GitHub…"
	@git push -u origin main
	@echo "🌐 Ensuring gh-pages branch exists…"
	@if git ls-remote --exit-code --heads origin gh-pages >/dev/null 2>&1; then \
		echo "⚠️ gh-pages already exists; skipping creation."; \
	else \
		CUR_BRANCH=$$(git branch --show-current); \
		git checkout --orphan gh-pages >/dev/null 2>&1; \
		git rm -rf . >/dev/null 2>&1 || true; \
		printf "<!doctype html>\n" > index.html; \
		printf "<meta charset=\"utf-8\">\n" >> index.html; \
		printf "<title>$(PROJECT_NAME)</title>\n" >> index.html; \
		printf "<h1>$(PROJECT_NAME)</h1>\n" >> index.html; \
		printf "<p>GitHub Pages branch initialized.</p>\n" >> index.html; \
		touch .nojekyll; \
		git add index.html .nojekyll; \
		git commit -m "Initialize gh-pages" >/dev/null; \
		git push -u origin gh-pages; \
		git checkout $$CUR_BRANCH >/dev/null 2>&1; \
	fi
	@echo "✅ GitHub project ready."
	@echo "ℹ️  To enable Pages, go to: Settings → Pages → set source to gh-pages branch."

# ------------------------------------------------------------
#  🟩 Rules for development workflow support
# ------------------------------------------------------------

# Default dev twitch:
# Reassert editable wiring only (cheap, non-destructive, no resolver churn)
refresh:
	$(call ensure-venv-active)
	$(call ensure-correct-venv)
	@echo "📦 Refreshing editable install of $(PROJECT_NAME)…"
	python -m pip install -q --no-deps --editable .
	@echo "✅ $(PROJECT_NAME) refreshed (editable)."

# Reinstate declared intent:
# Ensure the active environment reflects pyproject.toml,
# upgrading eagerly *within declared constraints*.
#
# Notes:
#  - This may advance the environment ahead of pyproject.toml floors.
#  - No packages are removed; hitch-hiking cruft is left intact.
#  - Any resulting intent drift is surfaced by `pfig lint`
#    and resolved explicitly via `pfig restate`.
reinstate:
	$(call ensure-venv-active)
	$(call ensure-correct-venv)
	@echo "🔎 Validating declared intent…"
	@pfig lint || (echo "❌ Package dependency version problem; fix: 'pfig restate' or edit pyproject.toml" && exit 1)
	@echo "♻️  Reinstating environment to declared intent (eager)…"
	python -m pip install -U pip setuptools wheel
	python -m pip install --upgrade --upgrade-strategy eager --editable ".[dev]"
	@echo "✅ Environment declared project dependencies now in effect."

# Reincarnate virtual environment:
# This destroys(!) the project virtual environment and recreates it (e.g. changing Python versions)
reincarnate:
	@echo "🔥 Reincarnating $(PROJECT_NAME)…"

	@if [ "$$(basename "$$VIRTUAL_ENV")" = "$(PROJECT_NAME)" ]; then \
		echo "❌ Refusing to reincarnate active environment '$(PROJECT_NAME)'."; \
		echo "👉 Run: deactivate"; \
		exit 1; \
	fi

	rmvirtualenv $(PROJECT_NAME) 2>/dev/null || true
	mkvirtualenv $(PROJECT_NAME)

	. $(WORKON_HOME)/$(PROJECT_NAME)/bin/activate && \
		pip install -U pip setuptools wheel && \
		pip install -e .[dev]

	@echo "✨ $(PROJECT_NAME) reborn."
	@echo "👉 Enter with: workon $(PROJECT_NAME)"

# ------------------------------------------------------------
#  🟩 Rules to tidy up the project
# ------------------------------------------------------------

clean: clean-pyc clean-build clean-docs clean-bak
	@echo "✅ All clean."

clean-pyc:
	@echo "🧹 Cleaning python artifacts…"
	@find . -name '__pycache__' -type d -exec rm -rf {} +
	@find . -name '*.pyc' -exec rm -f {} +
	@find . -name '*.pyo' -exec rm -f {} +
	@find . -name '*~' -exec rm -f {} +

clean-build:
	@echo "🧹 Cleaning build artifacts…"
	@rm -fr build/
	@rm -fr dist/
	@rm -fr $(ASSETS_DIR)
	@rm -fr downloads/
	@rm -fr *.egg-info
	@rm -fr htmlcov/

clean-docs:
	@echo "🧹 Cleaning documentation artifacts…"
	@for tool in $(DOCS_TOOLS); do \
		if [ -f "$(DOCS_ROOT)/$$tool/Makefile" ]; then \
			echo "🧼 Cleaning $$tool..."; \
			$(MAKE) -C "$(DOCS_ROOT)/$$tool" clean || exit 1; \
		fi \
	done

clean-bak:
	@echo "🧹 Cleaning *.bak backups…"
	@find . -name '*.bak' -exec rm -f {} +

# ------------------------------------------------------------
#  🟩 Rules to check for lint, style, formatting
# ------------------------------------------------------------

check: check-sys check-readme check-lint check-style check-types

check-sys:
	@if [ "$(IS_TOOL)" = "1" ]; then \
		echo "🔍 Running system/environment validation via pfig lint…"; \
		pfig lint; \
	else \
		echo "ℹ️ Skipping system lint (package project)"; \
	fi

check-readme:
	@echo "🔍 Checking README.md is current…"
	@if [ ! -f "$(README_BUILD)" ]; then \
		echo "❌ Generated README missing: $(README_BUILD)"; \
		echo "   Run: make docs"; \
		exit 1; \
	fi
	@diff -u $(README_BUILD) $(README_ROOT) >/dev/null || \
		( echo "❌ README.md is out of date. Run: make docs-sync" && exit 1 )
	@echo "✅ README.md is up to date."

check-style:
	black --check --diff .

check-lint:
	ruff check --no-cache .

check-types:
	mypy $(PROJECT_NAME)

check-version:
	@echo "🔢 Checking version lineage…"; \
	branch=$$(git rev-parse --abbrev-ref HEAD); \
	version="$(VERSION)"; \
	\
	if [ "$$branch" = "main" ]; then \
		pattern="^v[0-9]"; \
	else \
		pattern="^$$branch/v[0-9]"; \
	fi; \
	\
	latest=$$(git tag -l | grep -E "$$pattern" | sed -E 's|.*/v||; s|^v||' | sort -V | tail -n1); \
	\
	if [ -n "$$latest" ]; then \
		printf "   latest: %s\n" "$$latest"; \
		printf "   current: %s\n" "$$version"; \
		\
		if [ "$$latest" = "$$version" ] || \
		   [ "$$(printf "%s\n%s\n" "$$latest" "$$version" | sort -V | head -n1)" = "$$version" ]; then \
			echo "❌ Version $$version is not a valid successor of $$latest"; \
			exit 1; \
		fi; \
	else \
		echo "   (no prior tags in this lineage)"; \
	fi

reformat:
	black .

# ------------------------------------------------------------
# 🧪 Rules to test package
# ------------------------------------------------------------

test:
	pytest -q

test-verbose:
	pytest -v

test-one:
	pytest -q $(TEST)

# ------------------------------------------------------------
#  🟩 Documentation rules
# ------------------------------------------------------------

docs:
	@echo "📚 Building documentation tools..."
	@for tool in $(DOCS_TOOLS); do \
		$(MAKE) docs-$$tool || exit 1; \
	done

docs-sync:
	@echo "🔄 Syncing documentation tools..."
	@for tool in $(DOCS_TOOLS); do \
		$(MAKE) docs-$$tool-sync || exit 1; \
	done

docs-%: FORCE
	@rest=$*; \
	tool=$${rest%%-*}; \
	backend=$${rest#*-}; \
	if [ "$$tool" = "$$backend" ]; then backend=""; fi; \
	if [ -z "$$backend" ]; then \
		if [ -f "$(DOCS_ROOT)/$$tool/Makefile" ]; then \
			echo "🔧 Building $(DOCS_ROOT)/$$tool"; \
			$(MAKE) -C "$(DOCS_ROOT)/$$tool"; \
		else \
			echo "ℹ️ Skipping $$tool (no Makefile)"; \
		fi; \
	else \
		if [ -f "$(DOCS_ROOT)/$$tool/Makefile" ]; then \
			echo "🔧 Building $(DOCS_ROOT)/$$tool target $$backend"; \
			$(MAKE) -C "$(DOCS_ROOT)/$$tool" "$$backend"; \
		else \
			echo "❌ Unknown docs tool: $$tool"; \
			exit 1; \
		fi; \
	fi

# MANPATH modification if venv hook not added by init (not run)
manpath:
	@echo "export MANPATH=\"$(DEV_MANPATH):$$HOME/.local/share/man:$$(manpath)\""

# Record a sorted manifest as a Git blob, so approval follows output bytes rather
# than a source commit. The tag is moved only by explicit approval.
define docs-snapshot
	assets=$$(pfig get -L) || exit 1; \
	files=$$({ \
		printf '%s\n' $(DOCS_OUTPUTS); \
		printf '%s\n' "$$assets" | while IFS="$$(printf '\t')" read -r src dst; do \
			if [ "$$src" != "$${src#"$(abspath $(DOCS_ROOT))/"}" ] || \
				[ "$$src" != "$${src#"$(DOCS_ROOT)/"}" ]; then \
				printf '%s\n' "$${src#"$(CURDIR)/"}"; \
			fi; \
		done; \
	} | while IFS= read -r output; do \
		find "$$output" -type f ! -name .buildinfo -exec sh -ec ' \
		for path do \
			hash=$$(git hash-object --no-filters -- "$$path"); \
			printf "%s  %s\n" "$$hash" "$$path"; \
		done' sh {} + || exit 1; \
	done) || exit 1; \
	test -n "$$files" || exit 1; \
	snapshot=$$(printf '%s\n' "$$files" | LC_ALL=C sort -u -k2 | git hash-object -w --stdin) || exit 1;
endef

docs-ok:
	@$(docs-snapshot) \
	git update-ref "refs/tags/$(DOCS_OK_TAG)" "$$snapshot" && \
	echo "✅ Published documentation approved."

check-docs-ok:
	@$(docs-snapshot) \
	approved=$$(git rev-parse --verify -q "refs/tags/$(DOCS_OK_TAG)^{blob}") || approved=; \
	if [ "$$snapshot" != "$$approved" ]; then \
		if [ -n "$$approved" ]; then git diff "$$approved" "$$snapshot"; fi; \
		echo "❌ Published documentation needs review. Review the outputs, then run make docs-ok."; \
		exit 1; \
	fi; \
	echo "✅ Published documentation matches the approved snapshot."

# ------------------------------------------------------------
#  📦 Build Python distribution
# ------------------------------------------------------------

dist:
	@echo "📦 Building distribution artifacts for $(DIST_NAME)…"

	rm -rf "$(PROJECT_NAME)/_assets"
	rm -rf dist/

	@echo "📜 Writing asset manifest…"
	mkdir -p "$(PROJECT_NAME)/_assets"
	pfig get -M > "$(PROJECT_NAME)/_assets/manifest.toml"

	@echo "📦 Staging assets…"
	@assets=$$(pfig get -L) || exit 1; \
	if [ -n "$$assets" ]; then \
		printf '%s\n' "$$assets" | \
		while IFS="$$(printf '\t')" read -r src dst; do \
			dst="$(PROJECT_NAME)/$$dst"; \
			mkdir -p "$$(dirname "$$dst")" || exit 1; \
			cp "$$src" "$$dst" || exit 1; \
		done; \
	fi

	@echo "🐍 Building Python distribution…"
	@python -m build > .build.log 2>&1 || { \
		cat .build.log; \
		exit 1; \
	}
	@python -m twine check dist/*
	@echo "✅ dist ready."

# ------------------------------------------------------------
#  🚀 RELEASE / PUBLISH PIPELINE
# ------------------------------------------------------------

preflight:
	@echo "🔍 Preflight: validating release readiness..."
	$(MAKE) check-version
	$(MAKE) preflight-build
	@pfig lint release
	@echo "✅ Takeoff clearance granted for $(PROJECT_NAME) $(VERSION)"

preflight-build:
	$(MAKE) validate-npkg
	$(MAKE) clean
	$(MAKE) refresh
	$(MAKE) docs
	$(MAKE) docs-sync
	$(MAKE) check-docs-ok
	$(MAKE) test
	$(MAKE) check
	$(MAKE) dist

release-guard:
	$(call ensure-venv-active)
	$(call ensure-correct-venv)
	@{ \
		branch=$$(git rev-parse --abbrev-ref HEAD); \
		[ -n "$$branch" ] && [ "$$branch" != "HEAD" ] || { \
			echo "❌ Cannot release from detached HEAD"; exit 1; }; \
		if [ "$$branch" != "main" ] && \
			! git config --local --get-all npkg.releaseBranch | grep -Fxq -- "$$branch"; then \
			echo "❌ Release from main or an explicitly enabled prototype branch."; exit 1; \
		fi; \
		[ -z "$$(git status --porcelain)" ] || { \
			echo "❌ Working tree is dirty. Commit or stash before tagging."; \
			exit 1; }; \
	}

validate-npkg:
	@if [ "$(IS_PACKAGE)" = "1" ] && [ "$(IS_EXTERNAL)" = "1" ]; then \
		echo "❌ Invalid config: package cannot be external"; \
		exit 1; \
	fi

status:
	@echo "BRANCH=$(BRANCH)"
	@echo "TAG=$(TAG)"
	@echo "NPKG_ROLE=$(NPKG_ROLE)"
	@echo "NPKG_TYPE=$(NPKG_TYPE)"
	@echo "IS_TOOL=$(IS_TOOL)"
	@echo "IS_PACKAGE=$(IS_PACKAGE)"
	@echo "IS_EXTERNAL=$(IS_EXTERNAL)"
	@echo "IS_IN_SITU=$(IS_IN_SITU)"

# ------------------------------------------------------------
#  🚀 Local release
# ------------------------------------------------------------

release:
	$(MAKE) release-guard
	$(MAKE) preflight
	$(MAKE) release-guard

	# Existing push and tag operations follow.
	@echo "🚀 Releasing $(PROJECT_NAME) $(VERSION)…"
	@echo "🌿 $(BRANCH) → 🏷️ $(TAG)"

	@# --------------------------------------------------------
	@# Ensure branch is not a namespace parent
	@# --------------------------------------------------------
	@if git for-each-ref --format='%(refname:short)' refs/heads | grep -q "^$(BRANCH)/"; then \
		echo "❌ Branch '$(BRANCH)' has children; cannot release from namespace"; \
		exit 1; \
	fi

	@# --------------------------------------------------------
	@# Ensure tag does NOT already exist
	@# --------------------------------------------------------
	@if git rev-parse "$(TAG)" >/dev/null 2>&1; then \
		echo "❌ Tag $(TAG) already exists"; \
		echo ""; \
		echo "💡 You probably want to bump the version:"; \
		echo "   pfig bump patch|minor|major"; \
		exit 1; \
	fi

	@# --------------------------------------------------------
	@# Push branch first (must succeed before tagging)
	@# --------------------------------------------------------
	@echo "📤 Pushing $(BRANCH)…"
	@git push origin "$(BRANCH)"

	@# --------------------------------------------------------
	@# Create and push tag
	@# --------------------------------------------------------
	@echo "🏷️ Creating $(TAG)…"
	@git tag -a "$(TAG)" -m "Release $(TAG)"

	@echo "📤 Pushing tag…"
	@git push origin "$(TAG)"

	@# --------------------------------------------------------
	@# Warn if GitHub Pages not configured (non-fatal)
	@# --------------------------------------------------------
	@gh api repos/{owner}/{repo}/pages >/dev/null 2>&1 || { \
		echo "⚠️  GitHub Pages not configured."; \
		echo "   Go to: Settings → Pages → set source to gh-pages branch."; \
	}

	@echo "🎉 Local release complete for $(PROJECT_NAME) $(VERSION)"

# ------------------------------------------------------------
#  🌐 Publish docs to GitHub Pages (gh-pages branch)
# ------------------------------------------------------------

pub-guard: release-guard
	@if ! git tag --points-at HEAD | grep -Fxq "$(TAG)"; then \
		echo "❌ HEAD must carry release tag $(TAG)."; \
		exit 1; \
	fi

pub-gh: pub-guard
	@if ! command -v gh >/dev/null 2>&1; then \
		echo "❌ GitHub CLI (gh) is required for pub-gh."; \
		exit 1; \
	fi
	@if gh release view "$(TAG)" >/dev/null 2>&1; then \
		echo "ℹ️ GitHub release $(TAG) already exists."; \
	else \
		assets=$$(find dist -maxdepth 1 -type f 2>/dev/null | sort); \
		[ -n "$$assets" ] || { \
			echo "❌ No distribution artifacts found in dist/."; \
			echo "   Run 'make dist' before publishing."; \
			exit 1; \
		}; \
		echo "🌐 Publishing GitHub release $(TAG)…"; \
		gh release create "$(TAG)" $$assets \
			--verify-tag \
			--generate-notes \
			--title "$(PROJECT_NAME) $(VERSION)"; \
	fi

pub-docs: pub-guard
	@if [ "$(BRANCH)" != "main" ]; then \
		echo "❌ Publish the shared documentation site from main."; exit 1; \
	fi
	@echo "🌐 Publishing documentation tools..."
	@for tool in $(DOCS_TOOLS); do \
		$(MAKE) docs-$$tool-publish || exit 1; \
	done

# ------------------------------------------------------------
#  🐍 Publish to PyPI
# ------------------------------------------------------------

pub-pypi: pub-guard
	@echo "🚀 Uploading $(DIST_NAME) $(VERSION) to PyPI…"
	python -m twine check dist/*
	python -m twine upload dist/*
	@echo "📦 Uploaded to PyPI."

# ------------------------------------------------------------
#  🍺 Publish/update Homebrew tap (stub)
# ------------------------------------------------------------

pub-brew: pub-guard
	@echo "🍺 Updating Homebrew tap for $(PROJECT_NAME)…"
	@echo "TODO: Implement formula generation + commit/push to $(BREWREPO)"
	@echo "✔️ Brew publishing stub"

# ------------------------------------------------------------
#  Generate complete pdf of source code for physical backup
# ------------------------------------------------------------

CORPUS_PS := corpus.ps
CORPUS_PS2 := corpus2.ps
CORPUS_PDF := corpus.pdf

SOURCES := pyproject.toml Makefile $(shell find $(or $(PROJECT_NAME),.) -name "*.py" | sort)

corpus.pdf:
	enscript -2GrT4fCourier6 -C --file-align=1 --toc \
	-o $(CORPUS_PS) $(SOURCES)
	@pages=$$(grep -c '^%%Page:' $(CORPUS_PS)); \
	psselect $$pages,1-$$((pages-1)) $(CORPUS_PS) $(CORPUS_PS2)
	ps2pdf $(CORPUS_PS2) $(CORPUS_PDF)

corpus: corpus.pdf
