SHELL := /bin/bash
JOBS ?= 2
CXX ?= g++
RTL := $(wildcard rtl/*.sv)
BENCH_FRAMES ?= 10000
BUILD := $(CURDIR)/build
SIM := $(BUILD)/verilator/Vnanotrade
UNITS := $(BUILD)/units/Vunits

.PHONY: all setup lint build vectors test benchmark synth pnr sweep results clean
all: test

setup:
	bash scripts/setup.sh

lint:
	source scripts/local-env.sh && verilator --lint-only -Wall --assert -DNANOTRADE_ASSERT --top-module nanotrade $(RTL)

build: $(SIM)

$(SIM): $(RTL) verification/sim.cpp reference/engine.cpp reference/engine.hpp Makefile
	mkdir -p $(BUILD)/verilator
	source scripts/local-env.sh && verilator --cc --exe --build -j $(JOBS) -Wall --trace --assert \
		-DNANOTRADE_ASSERT --top-module nanotrade --Mdir $(BUILD)/verilator \
		-CFLAGS '-std=c++20 -O2 -I$(CURDIR)/reference' $(RTL) \
		$(CURDIR)/verification/sim.cpp $(CURDIR)/reference/engine.cpp

vectors:
	python3 verification/vectors.py $(BUILD)/vectors --bench-frames $(BENCH_FRAMES)

$(UNITS): $(RTL) verification/units.sv Makefile
	mkdir -p $(BUILD)/units
	source scripts/local-env.sh && verilator --binary --timing -j $(JOBS) --assert \
		-Wno-PINMISSING -DNANOTRADE_ASSERT --top-module units --Mdir $(BUILD)/units $(RTL) verification/units.sv

test: $(SIM) $(UNITS) vectors
	$(UNITS)
	$(SIM) $(BUILD)/vectors $(BUILD)/verification

$(BUILD)/cpu_bench: benchmarks/cpu.cpp reference/engine.cpp reference/engine.hpp
	mkdir -p $(BUILD)
	$(CXX) -std=c++20 -O3 -DNDEBUG -Wall -Wextra -Wpedantic -Ireference benchmarks/cpu.cpp reference/engine.cpp -o $@

benchmark: test $(BUILD)/cpu_bench
	$(CXX) --version > $(BUILD)/cpu-compiler.txt
	$(BUILD)/cpu_bench $(BUILD)/vectors/dense.itch $(BUILD)/cpu.csv

synth:
	bash synthesis/run.sh synth

pnr:
	bash synthesis/run.sh pnr

sweep:
	bash synthesis/sweep.sh

results: benchmark
	python3 scripts/report.py

clean:
	rm -rf build
