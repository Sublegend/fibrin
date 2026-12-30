import fs from 'node:fs';

const bytes = fs.readFileSync('/tmp/vein_shield.wasm');
const { instance } = await WebAssembly.instantiate(bytes, {});
const e = instance.exports;
if (typeof e.__wasm_call_ctors === 'function') e.__wasm_call_ctors();
console.log('Exports:', Object.keys(e).filter(k => k.startsWith('vein_') || k.startsWith('blood_')));

const keyPtr = e.blood_alloc(32, 16) >>> 0;
const plainPtr = e.blood_alloc(128, 16) >>> 0;
const framesPtr = e.blood_alloc(336, 16) >>> 0;
const outPtr = e.blood_alloc(128, 16) >>> 0;

let mem = new Uint8Array(e.memory.buffer);
const key = new TextEncoder().encode('7-cobalt-tiger-vein-shield-2026!').slice(0, 32);
const msg = 'HELLO FROM BLOOD v0.0.26 AES-256-GCM + GF(256) REED-SOLOMON WASM! DROP 2 PACKETS OR FLIP BITS - STILL 100% RECOVERED!!          ';
const plain = new TextEncoder().encode(msg).slice(0, 128);
mem.set(key, keyPtr);
mem.set(plain, plainPtr);

const sealOk = e.vein_shield_seal(keyPtr, 32, plainPtr, 128, framesPtr, 336);
console.log('sealOk:', sealOk);

// Refresh memory view after Blood calls (in case memory grew!)
mem = new Uint8Array(e.memory.buffer);
// Tamper 1 bit in shard #2!
mem[framesPtr + 2 * 56 + 15] ^= 0x01;
// Drop shard #0 completely (mask = 0b111110 = 62 -> shards 1,2(tampered!),3,4,5 present -> 4 good shards!)
const res = e.vein_shield_open(keyPtr, 32, framesPtr, 336, 0b111110, outPtr, 128) >>> 0;
const ok = res & 1;
const tamperCaught = (res >>> 8) & 0xff;
const rebuilt = (res >>> 16) & 0xff;

mem = new Uint8Array(e.memory.buffer);
const recovered = new TextDecoder().decode(mem.slice(outPtr, outPtr + 128)).trimEnd();
console.log({ ok, tamperCaught, rebuilt, recovered, exactMatch: recovered === msg.trimEnd() });
