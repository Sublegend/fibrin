import fs from 'node:fs';

const bytes = fs.readFileSync('/tmp/vein_proto.wasm');
const { instance } = await WebAssembly.instantiate(bytes, {});
if (typeof instance.exports.__wasm_call_ctors === 'function') {
  instance.exports.__wasm_call_ctors();
}
const acc = instance.exports.vein_wasm_bench(1000000n);
console.log(`vein-bench: iters=1000000 checksum=${acc}`);
