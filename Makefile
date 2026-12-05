.PHONY: ci spec-check project test-evidence

spec-check:
	bash scripts/spec-check.sh

ci: spec-check

project:
	bash scripts/generate-app-icon.sh
	xcodegen generate

test-evidence:
	@bash scripts/test-evidence.sh
