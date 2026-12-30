import dgram from 'node:dgram';

const sockA = dgram.createSocket('udp4');
const sockB = dgram.createSocket('udp4');

function checksum32(buf, len) {
  let h = 2166136261 >>> 0;
  for (let i = 0; i < len; i++) {
    h = Math.imul((h ^ buf[i]) >>> 0, 16777619) >>> 0;
  }
  return h;
}

function encode(buf, sender, tag, aux, fa, fb) {
  const v = new DataView(buf.buffer, buf.byteOffset, 32);
  buf[0] = 86; buf[1] = 69; buf[2] = 1; buf[3] = sender;
  buf[4] = tag; buf[5] = aux; buf[6] = 0; buf[7] = 0;
  v.setBigUint64(8, fa, false);
  v.setBigUint64(16, fb, false);
  buf[24] = 0; buf[25] = 0; buf[26] = 0; buf[27] = 0;
  v.setUint32(28, checksum32(buf, 28), false);
}

function decode(buf) {
  const v = new DataView(buf.buffer, buf.byteOffset, 32);
  if (buf.length < 32 || buf[0] !== 86 || buf[1] !== 69 || buf[2] !== 1) return null;
  if (checksum32(buf, 28) !== v.getUint32(28, false)) return null;
  return { tag: buf[4], aux: buf[5], fa: v.getBigUint64(8, false) };
}

await Promise.all([
  new Promise(r => sockA.bind(0, '127.0.0.1', r)),
  new Promise(r => sockB.bind(0, '127.0.0.1', r)),
]);

const portA = sockA.address().port;
const portB = sockB.address().port;
const txA = Buffer.alloc(32);
const txB = Buffer.alloc(32);
const ITERS = 2000;
let seq = 1n;
let recvExpected = 1n;
let done = 0;

sockB.on('message', (msg) => {
  const rx = decode(msg);
  if (rx && rx.tag === 0 && rx.fa === recvExpected) {
    recvExpected += 1n;
    encode(txB, 1, 1, 1, rx.fa, 0n);
    sockB.send(txB, portA, '127.0.0.1');
  }
});

const t0 = process.hrtime.bigint();
await new Promise((resolve) => {
  sockA.on('message', (msg) => {
    const ack = decode(msg);
    if (ack && ack.tag === 1) {
      done++;
      if (done === ITERS) {
        resolve();
      } else {
        seq += 1n;
        encode(txA, 0, 0, 1, seq, seq * 31n);
        sockA.send(txA, portB, '127.0.0.1');
      }
    }
  });
  encode(txA, 0, 0, 1, seq, seq * 31n);
  sockA.send(txA, portB, '127.0.0.1');
});
const dtNs = Number(process.hrtime.bigint() - t0);
const usPerRtt = Math.round((dtNs / ITERS) / 1000);
const pps = Math.round((ITERS * 2 * 1e9) / dtNs);
console.log(`Node.js UDP Direct (${ITERS} RTTs): ${usPerRtt} us/RTT (${pps} real UDP pkts/s)`);
sockA.close();
sockB.close();
