// 用 Node 复算 docs/e2ee-vectors.json，验证鸿蒙端 SelfTestPage 的假设（nonce 是 hex、AAD 拼法）。
const fs = require('fs');
const crypto = require('crypto');

const v = JSON.parse(fs.readFileSync('docs/e2ee-vectors.json', 'utf8'));
const I = v.inputs, E = v.expect;
const hex = (b) => Buffer.from(b).toString('hex');
const hkdf = (ikm, salt, info) => Buffer.from(crypto.hkdfSync('sha256', ikm, salt, Buffer.from(info), 32));
const gcm = (key, nonce, plain, aad) => {
  const c = crypto.createCipheriv('aes-256-gcm', key, nonce);
  c.setAAD(Buffer.from(aad));
  return Buffer.concat([c.update(Buffer.from(plain, 'utf8')), c.final(), c.getAuthTag()]);
};
const out = [];
const ok = (name, exp, act) => out.push([name, exp === act ? 'OK' : 'FAIL', exp === act ? '' : `\n    exp ${exp}\n    act ${act}`]);

const ticket = Buffer.from(I.ticket, 'hex');
const deviceKey = Buffer.from(I.deviceKey, 'hex');
const pairKey = hkdf(ticket, Buffer.from(I.instanceId, 'utf8'), 'dsh-pair-v2');
ok('pairKey', E.pairKey, hex(pairKey));
const up = hkdf(deviceKey, Buffer.alloc(0), 'dsh-v2|up');
const down = hkdf(deviceKey, Buffer.alloc(0), 'dsh-v2|down');
const sig = hkdf(deviceKey, Buffer.alloc(0), 'dsh-v2|sig');
ok('keyUp', E.keyUp, hex(up));
ok('keyDown', E.keyDown, hex(down));
ok('keySig', E.keySig, hex(sig));

const pairNonce = Buffer.from(I.pairNonce, 'hex');
ok('pair nonce len 12', '12', String(pairNonce.length));
const pairSealed = Buffer.concat([pairNonce, gcm(pairKey, pairNonce, I.pairPlain, `pair|v2|${I.instanceId}`)]);
ok('pairSealed', E.pairSealed, hex(pairSealed));

const bodyNonce = Buffer.from(I.bodyNonce, 'hex');
ok('body nonce len 12', '12', String(bodyNonce.length));
const reqNonce = bodyNonce.toString('base64url');
const upSealed = Buffer.concat([bodyNonce, gcm(up, bodyNonce, I.bodyPlain, `v2|up|${I.requestMethod}|${I.requestPath}`)]);
ok('upSealed', E.upSealed, hex(upSealed));

const downNonce = Buffer.from(I.downNonce, 'hex');
const downSealed = Buffer.concat([downNonce, gcm(down, downNonce, I.responsePlain,
  `v2|down|${I.requestMethod}|${I.requestPath}|${I.requestTs}|${reqNonce}`)]);
ok('downSealed', E.downSealed, hex(downSealed));

const paramsNonce = Buffer.from(I.paramsNonce, 'hex');
const paramsSealed = Buffer.concat([paramsNonce, gcm(up, paramsNonce, I.paramsPlain,
  `v2|params|${I.requestTs}|${reqNonce}`)]);
ok('paramsSealed', E.paramsSealed, hex(paramsSealed));

// 签名哈希的对象是「封装后的请求体」：{"v":2,"c":"<base64(nonce||ct||tag)>"}
const envelopeBody = JSON.stringify({ v: 2, c: upSealed.toString('base64') });
const bodyHash = crypto.createHash('sha256').update(Buffer.from(envelopeBody, 'utf8')).digest('hex');
const canonical = ['v2', I.requestMethod, I.requestPath, I.requestQuery, String(I.requestTs), reqNonce, bodyHash].join('\n');
ok('canonical', E.canonical, canonical);
ok('signature', E.signature, crypto.createHmac('sha256', sig).update(Buffer.from(canonical, 'utf8')).digest('base64url'));
ok('reqNonce', 'RERERERERERERERE', reqNonce);
ok('bodyHash', E.canonical.split('\n')[6], bodyHash);

let fail = 0;
for (const [n, s, d] of out) { if (s !== 'OK') fail++; console.log(`${s.padEnd(4)} ${n}${d}`); }
console.log(fail === 0 ? '\nALL VECTORS MATCH — SelfTestPage 假设成立' : `\n${fail} MISMATCH`);