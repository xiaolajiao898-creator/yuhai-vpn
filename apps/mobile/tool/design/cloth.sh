cd /home/claude/work/app && clang --target=wasm32 -O3 -ffast-math -msimd128 -mbulk-memory -nostdlib -Wl,--no-entry -Wl,--export=__heap_base -Wl,-z,stack-size=65536 -o cloth.wasm cloth.c
