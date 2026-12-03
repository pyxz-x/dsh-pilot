const crypto=require('node:crypto'),fs=require('node:fs'),os=require('node:os'),path=require('node:path')
const relay=JSON.parse(fs.readFileSync(path.join(os.homedir(),'.dsh','relay.json'),'utf8'))
const b64u=b=>Buffer.from(b).toString('base64url'), hex=b=>Buffer.from(b).toString('hex'), b64=b=>Buffer.from(b).toString('base64')
const hkdf=(ikm,salt,info)=>Buffer.from(crypto.hkdfSync('sha256',ikm,salt,info,32))
const sha=b=>crypto.createHash('sha256').update(b).digest()
function seal(k,p,aad){const n=crypto.randomBytes(12),c=crypto.createCipheriv('aes-256-gcm',k,n);c.setAAD(Buffer.from(aad));return Buffer.concat([n,c.update(Buffer.from(p)),c.final(),c.getAuthTag()])}
const BASE=process.env.BASE||'http://101.43.14.191:4003'
async function tryPair(extra, label){
  const id=relay.instanceId, dk=crypto.randomBytes(32), keyId=hex(sha(dk)).slice(0,16)
  const pk=hkdf(Buffer.from(relay.pairingTicket,'base64url'),Buffer.from(id,'utf8'),Buffer.from('dsh-pair-v2'))
  const plain=JSON.stringify({deviceKey:b64u(dk),keyId,device:{name:'pair-probe',platform:'harmonyos'}})
  const res=await fetch(BASE+'/api/mobile/v1/pair',{method:'POST',headers:{'content-type':'application/json',...extra},body:JSON.stringify({instanceId:id,sealed:b64(seal(pk,plain,'pair|v2|'+id))})})
  const t=await res.text()
  console.log(label,res.status,t.slice(0,180))
}
;(async()=>{ await tryPair({}, 'no-header ')
 await tryPair({'x-dsh-instance':relay.instanceId}, 'with-instance')
})().catch(e=>console.log('ERR',e.message))
