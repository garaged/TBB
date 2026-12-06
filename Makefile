.PHONY: ci spec-check localization-check project test-evidence

spec-check:
	bash scripts/spec-check.sh

localization-check:
	python3 scripts/check-localization.py

ci: spec-check localization-check

project:
	bash scripts/generate-app-icon.sh
	xcodegen generate

test-evidence:
	@bash scripts/test-evidence.sh
