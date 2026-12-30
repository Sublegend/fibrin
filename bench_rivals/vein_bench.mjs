const iters = 1000000;
const wire = new Uint8Array(32);
const view = new DataView(wire.buffer);

function checksum32(buf, len) {
  let h = 2166136261 >>> 0;
  for (let i = 0; i < len; i++) {
    h = Math.imul((h ^ buf[i]) >>> 0, 16777619) >>> 0;
  }
  return h;
}

function encodePacketInto(sender, tag, aux, fa, fb) {
  wire[0] = 86; wire[1] = 69; wire[2] = 1; wire[3] = sender;
  wire[4] = tag; wire[5] = aux; wire[6] = 0; wire[7] = 0;
  view.setBigUint64(8, fa, false);
  view.setBigUint64(16, fb, false);
  wire[24] = 0; wire[25] = 0; wire[26] = 0; wire[27] = 0;
  view.setUint32(28, checksum32(wire, 28), false);
}

function decodePacket() {
  if (wire[0] !== 86 || wire[1] !== 69 || wire[2] !== 1) return null;
  if (checksum32(wire, 28) !== view.getUint32(28, false)) return null;
  return {
    sender: wire[3],
    tag: wire[4],
    aux: wire[5],
    fa: view.getBigUint64(8, false),
    fb: view.getBigUint64(16, false),
  };
}

const a = { id: 0, grantedCaps: 3, nextSeq: 1n, ackedSeq: 0n };
const b = { id: 1, grantedCaps: 3, recvExpected: 1n, directDeliveries: 0n };
let acc = 0n;

for (let i = 0; i < iters; i++) {
  const seq = a.nextSeq;
  a.nextSeq = seq + 1n;
  const payload = (BigInt(i) * 2654435761n + 17n) & 0xffffffffffffffffn;
  encodePacketInto(a.id, 0, 1, seq, payload);
  const rx = decodePacket();
  if (rx && rx.tag === 0 && (b.grantedCaps & (1 << rx.aux)) !== 0 && rx.fa === b.recvExpected) {
    b.recvExpected += 1n;
    b.directDeliveries += 1n;
    encodePacketInto(b.id, 1, 1, rx.fa, 0n);
    const ack = decodePacket();
    if (ack && ack.tag === 1 && ack.fa > a.ackedSeq && ack.fa < a.nextSeq) {
      a.ackedSeq = ack.fa;
      acc += a.ackedSeq + b.directDeliveries;
    }
  }
}

console.log(`vein-bench: iters=${iters} checksum=${acc}`);
