CXX      := g++
CXXFLAGS := -O3 -std=c++17 -Wall -Wextra -Wno-unused-parameter -fPIC -Iinclude -Isrc/sim
LDFLAGS  := -lm -lpthread
NVCC     := $(shell which nvcc 2>/dev/null)
CUDA_ARCH ?= sm_120

OUT_DIR  := build

.PHONY: all cpu cuda test bench clean

all: cpu

$(OUT_DIR):
	mkdir -p $(OUT_DIR)

cpu: $(OUT_DIR) $(OUT_DIR)/libdota2_cpu.so $(OUT_DIR)/test_sim $(OUT_DIR)/bench_cpu

$(OUT_DIR)/libdota2_cpu.so: src/sim/dota_cpu.cpp src/sim/dota_scene.cpp src/sim/dota_sim.cuh include/dota2.h include/dota2_scene.h | $(OUT_DIR)
	$(CXX) $(CXXFLAGS) -shared -o $@ src/sim/dota_cpu.cpp src/sim/dota_scene.cpp $(LDFLAGS)

$(OUT_DIR)/test_sim: src/tests/test_sim.cpp src/sim/dota_cpu.cpp src/sim/dota_sim.cuh include/dota2.h | $(OUT_DIR)
	$(CXX) $(CXXFLAGS) -o $@ src/tests/test_sim.cpp src/sim/dota_cpu.cpp $(LDFLAGS)

$(OUT_DIR)/bench_cpu: src/tools/bench_cpu.cpp src/sim/dota_cpu.cpp src/sim/dota_sim.cuh include/dota2.h | $(OUT_DIR)
	$(CXX) $(CXXFLAGS) -o $@ src/tools/bench_cpu.cpp src/sim/dota_cpu.cpp $(LDFLAGS)

test: $(OUT_DIR)/test_sim
	./$(OUT_DIR)/test_sim

bench: $(OUT_DIR)/bench_cpu
	./$(OUT_DIR)/bench_cpu

cuda: $(OUT_DIR)
	@if [ -z "$(NVCC)" ]; then echo "nvcc not found on this machine"; exit 1; fi
	$(NVCC) -O3 -std=c++17 -arch=$(CUDA_ARCH) --compiler-options '-fPIC' -Iinclude -Isrc/sim -shared -o $(OUT_DIR)/libdota2_cuda.so src/cuda/dota_cuda.cu
	$(NVCC) -O3 -std=c++17 -arch=$(CUDA_ARCH) -Iinclude -Isrc/sim -o $(OUT_DIR)/bench_cuda src/cuda/cuda_bench.cu src/cuda/dota_cuda.cu

clean:
	rm -rf $(OUT_DIR)

$(OUT_DIR)/fuzz_sim: src/tools/fuzz_sim.cpp src/sim/dota_cpu.cpp src/sim/dota_sim.cuh include/dota2.h | $(OUT_DIR)
	$(CXX) $(CXXFLAGS) -o $@ src/tools/fuzz_sim.cpp src/sim/dota_cpu.cpp $(LDFLAGS)

fuzz: $(OUT_DIR)/fuzz_sim
	./$(OUT_DIR)/fuzz_sim --envs 128 --steps 1000
