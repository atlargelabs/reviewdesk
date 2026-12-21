.PHONY: hooks check viewer-test latex-test example

hooks:
	git config --local core.hooksPath .githooks

check: viewer-test latex-test

viewer-test:
	bash scripts/check.sh

latex-test:
	python3 tests/latex.py

example:
	bash scripts/example.sh
	cp .build/quickstart.pdf examples/quickstart.pdf
