# PlateScout — common tasks. Run `make help`.
.PHONY: help openalpr app install run dev test test-live clean

OPENALPR_PREFIX ?= $(HOME)/.platescout/openalpr

help:
	@echo "make openalpr   Build + install OpenALPR (arm64) into ~/.platescout/openalpr"
	@echo "make app        Build ./build/PlateScout.app"
	@echo "make install    Build and copy to /Applications"
	@echo "make run        Build the app bundle and open it"
	@echo "make dev        swift run (debug build, unbundled)"
	@echo "make test       Unit tests (+ OpenALPR integration test if installed)"
	@echo "make test-live  Unit tests including live calls to biluppgifter.se"
	@echo "make clean      Remove build products"

openalpr:
	./scripts/install-openalpr.sh

app:
	./scripts/build-app.sh

install:
	./scripts/build-app.sh --install

run:
	./scripts/build-app.sh --open

dev:
	swift run PlateScout

test:
	PLATESCOUT_OPENALPR_PREFIX=$(OPENALPR_PREFIX) swift test

test-live:
	PLATESCOUT_LIVE_TESTS=1 PLATESCOUT_OPENALPR_PREFIX=$(OPENALPR_PREFIX) swift test

clean:
	swift package clean
	rm -rf ./build
