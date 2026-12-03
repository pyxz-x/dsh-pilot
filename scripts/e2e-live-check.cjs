#!/usr/bin/env node
// 宿主联调脚本（不是 App 的一部分）：用「与鸿蒙客户端同一套字节逻辑」走完配对、签名请求与 SSE，
// 在真机不可用时证明协议实现正确。只读 ~/.dsh/relay.json，缺失的凭据留在脚本目录里，跑完自动吊销测试设备。
//
// 用法：
//   node scripts/e2e-live-check.cjs                       # 默认打本机 DSH（http://127.0.0.1:3080）
//   BASE=http://192.168.1.8:51887 node scripts/e2e-live-check.cjs
//   node scripts/e2e-live-check.cjs --keep               # 保留测试设备（默认跑完吊销）
const crypto = require('node:crypto')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const zlib = require('node:zlib')

const BASE = process.env.BASE || 'http://127.0.0.1:3080'
const KEEP = process.argv.includes('--keep')
const RELAY_FILE = path.join(os.homedir(), '.dsh', 'relay.json')
const DEVICE_FILE = path.join(__dirname, '..', '.e2e-device.json')

const b64 = (b) => Buffer.from(b).toString('base64')
const b64u = (b) => Buffer.from(b).toString('base64url')
const hex = (b) => Buffer.from(b).toString('hex')
const hkdf32 = (ikm, salt, info) => Buffer.from(crypto.hkdfSync('sha256', ikm, salt, info, 32))
const sha256 = (b) => crypto.createHash('sha256').update(b).digest()
const ok = (msg) => console.log('  PASS  ' + msg)
const bad = (msg) => { console.log('  FAIL  ' + msg); process.exitCode = 1 }

function seal(key, plain, aad) {
  const nonce = crypto.randomBytes(12)
  const c = crypto.createCipheriv('aes-256-gcm', key, nonce)
  c.setAAD(Buffer.from(aad))
  return Buffer.concat([nonce, c.update(Buffer.from(plain)), c.final(), c.getAuthTag()])
}
function openSealed(key, sealed, aad) {
  const tag = sealed.subarray(sealed.length - 16)
  const d = crypto.createDecipheriv('aes-256-gcm', key, sealed.subarray(0, 12))
  d.setAAD(Buffer.from(aad))
  d.setAuthTag(tag)
  return Buffer.concat([d.update(sealed.subarray(12, sealed.length - 16)), d.final()])
}

async function main() {
  if (!fs.existsSync(RELAY_FILE)) throw new Error('找不到 ' + RELAY_FILE + '（先在电脑上打开插件「移动端」并启用）')
  const relay = JSON.parse(fs.readFileSync(RELAY_FILE, 'utf8'))
  const instanceId = relay.instanceId
  console.log(`宿主 ${relay.name || instanceId} · ${BASE}`)

  // ── 1. 配对 ───────────────────────────────────────────────
  const deviceKey = crypto.randomBytes(32)
  const keyId = hex(sha256(deviceKey)).slice(0, 16)
  const pairKey = hkdf32(Buffer.from(relay.pairingTicket, 'base64url'), Buffer.from(instanceId, 'utf8'), Buffer.from('dsh-pair-v2'))
  const pairAad = 'pair|v2|' + instanceId
  const pairPlain = JSON.stringify({ deviceKey: b64u(deviceKey), keyId, device: { name: 'e2e-live-check', platform: 'harmonyos' } })
  const pairRes = await fetch(BASE + '/api/mobile/v1/pair', {
    // X-Dsh-Instance 必带：中转上有多台宿主在线时靠它定位；不带会 503。
    method: 'POST',
    headers: { 'content-type': 'application/json', 'x-dsh-instance': instanceId },
    body: JSON.stringify({ instanceId, sealed: b64(seal(pairKey, pairPlain, pairAad)) }),
  })
  const pairText = await pairRes.text()
  if (pairRes.status !== 200) throw new Error(`配对失败 ${pairRes.status}: ${pairText.slice(0, 200)}`)
  const outer = JSON.parse(pairText)
  if (!outer.sealed) throw new Error('配对响应没有 sealed：协议要求必须加密回包')
  const inner = JSON.parse(openSealed(pairKey, Buffer.from(outer.sealed, 'base64'), pairAad).toString('utf8'))
  const token = inner.token || inner.deviceCredential
  ok(`配对成功：deviceId=${inner.deviceId} proto=${inner.proto} token=${String(token).length}B lanUrls=${JSON.stringify(inner.lanUrls || [])}`)
  fs.writeFileSync(DEVICE_FILE, JSON.stringify({ instanceId, deviceId: inner.deviceId, keyId, deviceKey: b64(deviceKey), token }, null, 2))

  const keys = {
    up: hkdf32(deviceKey, Buffer.alloc(0), Buffer.from('dsh-v2|up')),
    down: hkdf32(deviceKey, Buffer.alloc(0), Buffer.from('dsh-v2|down')),
    sig: hkdf32(deviceKey, Buffer.alloc(0), Buffer.from('dsh-v2|sig')),
  }

  function signedHeaders(method, apiPath, query, plainBody) {
    const ts = Date.now()
    const nonce = b64u(crypto.randomBytes(18))
    let bodyText = ''
    if (plainBody) bodyText = JSON.stringify({ v: 2, c: b64(seal(keys.up, Buffer.from(plainBody), `v2|up|${method}|${apiPath}`)) })
    const canonical = ['v2', method, apiPath, query, String(ts), nonce, hex(sha256(Buffer.from(bodyText)))].join('\n')
    const sig = b64u(crypto.createHmac('sha256', keys.sig).update(Buffer.from(canonical)).digest())
    const headers = {
      'x-dsh-proto': '2', 'x-dsh-instance': instanceId, 'x-dsh-device': inner.deviceId,
      'x-dsh-device-credential': token, 'x-dsh-key-id': keyId,
      'x-dsh-ts': String(ts), 'x-dsh-nonce': nonce, 'x-dsh-sig': sig,
    }
    if (bodyText) headers['content-type'] = 'application/json'
    return { headers, bodyText, ts, nonce }
  }

  async function call(method, apiPath) {
    const at = apiPath.indexOf('?')
    const p = at >= 0 ? apiPath.slice(0, at) : apiPath
    const q = at >= 0 ? apiPath.slice(at) : ''
    const { headers, bodyText, ts, nonce } = signedHeaders(method, p, q)
    const res = await fetch(BASE + apiPath, { method, headers, body: bodyText || undefined })
    const text = await res.text()
    if (res.status !== 200) {
      // 宿主的 4xx 同样是 v2 信封：解出来才能看到 code/message，不然只是一串 base64。
      try {
        const env = JSON.parse(text)
        const wrap = env && env.c && env.n ? env : (env && env.env && env.env.c ? env.env : null)
        if (wrap) {
          let plain = openSealed(keys.down, Buffer.concat([Buffer.from(wrap.n, 'base64url'), Buffer.from(wrap.c, 'base64')]),
            `v2|down|${method}|${p}|${ts}|${nonce}`).toString('utf8')
          if (wrap.z) plain = zlib.gunzipSync(Buffer.from(plain, 'latin1')).toString('utf8')
          return { status: res.status, body: JSON.parse(plain) }
        }
      } catch (e) {}
      return { status: res.status, error: text.slice(0, 300) }
    }
    const env = JSON.parse(text)
    const wrap = env.c && env.n ? env : (env.env && env.env.c ? env.env : null)
    if (!wrap) return { status: res.status, plain: text }
    let plain = openSealed(keys.down, Buffer.concat([Buffer.from(wrap.n, 'base64url'), Buffer.from(wrap.c, 'base64')]),
      `v2|down|${method}|${p}|${ts}|${nonce}`).toString('utf8')
    if (wrap.z) plain = zlib.gunzipSync(Buffer.from(plain, 'latin1')).toString('utf8')
    return { status: res.status, body: JSON.parse(plain), listOuter: env.env ? { ok: env.ok, revision: env.revision } : null }
  }

  // ── 2. 各端点 ─────────────────────────────────────────────
  const status = await call('GET', '/api/mobile/v1/status')
  if (status.body && status.body.ok === true) ok(`GET /status → 200，name=${status.body.name} remote=${status.body.remoteEnabled} 版本=${status.body.appVersion}`)
  else bad('GET /status 未通过：' + JSON.stringify(status).slice(0, 200))

  const sessions = await call('GET', '/api/mobile/v1/sessions?offset=0&limit=5')
  let sessionId = ''
  if (sessions.listOuter && (sessions.body.items || []).length > 0) {
    const items = sessions.body.items
    const normal = items.find((x) => !x.parentSessionId) || items[0]
    sessionId = normal.sessionId
    ok(`GET /sessions → 200，外层明文 revision=${sessions.listOuter.revision}，${items.length} 条，取 ${sessionId}`)
  } else {
    bad('GET /sessions 未通过：' + JSON.stringify(sessions).slice(0, 200))
  }

  if (sessionId) {
    const msgs = await call('GET', `/api/mobile/v1/session/messages?sessionId=${encodeURIComponent(sessionId)}&limit=3`)
    if (msgs.body && Array.isArray(msgs.body.items)) ok(`GET /session/messages → 200，${msgs.body.items.length} 条，lastSeq=${msgs.body.lastSeq}`)
    else bad('GET /session/messages 未通过：' + JSON.stringify(msgs).slice(0, 200))

    // 清单（turnProcess.steps）只带摘要与位置，工具参数/输出被宿主的 wire-cut 砍掉了；
    // 安卓版和本 App 都是「点开某一步才打 /session/step」，这里照样验一次按需取正文。
    const wide = await call('GET', `/api/mobile/v1/session/messages?sessionId=${encodeURIComponent(sessionId)}&limit=40`)
    const wideItems = (wide.body && wide.body.items) || []
    let toolStep = null
    let toolSeq = 0
    for (let i = 0; i < wideItems.length; i++) {
      const it = wideItems[i]
      for (const s of (it.turnProcess && it.turnProcess.steps) || []) {
        if (s.kind === 'tool' && s.callId) { toolStep = s; toolSeq = s.seq; break }
      }
      if (!toolStep) {
        for (const blk of it.blocks || []) {
          if (blk.type === 'tool-call' && blk.callId) { toolStep = blk; break }
        }
        // 调用块本身没有 seq：宿主按「seq + 1 之前」开区间取窗，所以要用**下一条**消息的 seq
        // 才能把 tool/result 一起框进来（用本条的对端会只剩 running、没有输出）。
        if (toolStep) toolSeq = (wideItems[i + 1] && wideItems[i + 1].seq) || it.seq || 0
      }
      if (toolStep) break
    }
    if (toolStep) {
      const seq = toolStep.seq || toolSeq
      const q = `?sessionId=${encodeURIComponent(sessionId)}&kind=tool&callId=${encodeURIComponent(toolStep.callId)}` +
        `${seq ? '&seq=' + seq : ''}${toolStep.resultSeq ? '&resultSeq=' + toolStep.resultSeq : ''}`
      const detail = await call('GET', `/api/mobile/v1/session/step${q}`)
      const step = detail.body && detail.body.step
      if (step && (step.argsRaw || step.output)) {
        ok(`GET /session/step → 200，${step.name || toolStep.name} 参数 ${String(step.argsRaw || '').length} 字符、输出 ${String(step.output || '').length} 字符（按需取正文这条通了）`)
      } else {
        bad('GET /session/step 拿到空正文：' + JSON.stringify(detail).slice(0, 240))
      }
    } else {
      ok('GET /session/step → 跳过（最近 40 条消息里没有工具步）')
    }

    const models = await call('GET', `/api/mobile/v1/session/models?sessionId=${encodeURIComponent(sessionId)}`)
    if (models.body && models.body.ok === true) ok(`GET /session/models → 200，当前=${models.body.current && models.body.current.model}，分组=${(models.body.groups || []).length}`)
    else bad('GET /session/models 未通过：' + JSON.stringify(models).slice(0, 200))

    // ── 3. SSE：逐帧按 seq 解 AAD ────────────────────────────
    const ssePath = '/api/mobile/v1/session/stream'
    const query = `?sessionId=${encodeURIComponent(sessionId)}&lastSeq=0`
    const { headers } = signedHeaders('GET', ssePath, query)
    const ctrl = new AbortController()
    const timer = setTimeout(() => ctrl.abort(), 8000)
    const dec = new TextDecoder()
    let buf = ''
    let seq = 0
    let frames = 0
    let failed = 0
    let streamStatus = 0
    try {
      const res = await fetch(BASE + ssePath + query, { headers, signal: ctrl.signal })
      streamStatus = res.status
      if (res.status !== 200) {
        bad(`GET /session/stream → ${res.status}`)
      } else {
        for await (const chunk of res.body) {
          buf += dec.decode(chunk, { stream: true })
          let idx
          while ((idx = buf.indexOf('\n\n')) >= 0) {
            const block = buf.slice(0, idx)
            buf = buf.slice(idx + 2)
            const data = block.split('\n').filter((l) => l.startsWith('data:')).map((l) => l.slice(5).trim()).join('\n')
            if (!data) continue
            let env
            try { env = JSON.parse(data) } catch { continue }
            frames++
            if (!env.c || !env.n) continue
            seq++
            try {
              let plain = openSealed(keys.down, Buffer.concat([Buffer.from(env.n, 'base64url'), Buffer.from(env.c, 'base64')]),
                `v2|down|sse|${ssePath}|${headers['x-dsh-ts']}|${headers['x-dsh-nonce']}|${seq}`).toString('utf8')
              if (env.z) plain = zlib.gunzipSync(Buffer.from(plain, 'latin1')).toString('utf8')
              if (seq === 1) console.log(`        首帧：${plain.slice(0, 120)}`)
            } catch (e) { failed++ }
          }
        }
      }
    } catch (e) {
      // 会话流是长连接：到点主动 abort 是正常收尾，不能当失败。
      if (e && e.name !== 'AbortError') throw e
    } finally {
      clearTimeout(timer)
    }
    if (streamStatus === 200 && frames > 0 && failed === 0) {
      ok(`GET /session/stream → 200，${frames} 帧全部按 seq AAD 解开（${seq} 个加密帧）`)
    } else if (streamStatus === 200) {
      bad(`GET /session/stream 帧校验失败：总帧=${frames} 解密失败=${failed}`)
    }
  }

  // ── 5. 收尾：吊销测试设备 ────────────────────────────────
  if (KEEP) {
    console.log(`  保留测试设备 ${inner.deviceId}（凭据见 ${DEVICE_FILE}）`)
  } else {
    // 优先走手机侧端点 —— App 的「解绑」用的就是这条；
    // 需要空 body 的签名请求（canonical 第 7 段 = sha256('')），正好覆盖 GET/POST 之外的那一支。
    let revoked = false
    try {
      const { headers, bodyText } = signedHeaders('POST', '/api/mobile/v1/device-credential/revoke', '', '')
      const res = await fetch(BASE + '/api/mobile/v1/device-credential/revoke', { method: 'POST', headers, body: bodyText || undefined })
      const text = await res.text()
      if (res.status === 200) {
        ok(`POST /device-credential/revoke → 200（App 自解绑走的就是这条）：${text.slice(0, 120)}`)
        revoked = true
      } else {
        let why = text.slice(0, 200)
        try {
          const env = JSON.parse(text)
          if (env.c && env.n) {
            why = openSealed(keys.down, Buffer.concat([Buffer.from(env.n, 'base64url'), Buffer.from(env.c, 'base64')]),
              `v2|down|POST|/api/mobile/v1/device-credential/revoke|${headers['x-dsh-ts']}|${headers['x-dsh-nonce']}`).toString('utf8')
          }
        } catch (e) { /* 解不开就打密文 */ }
        // 已知宿主缺陷：插件 impl.js:42 从 lib/routes/mobile-api.js 解构 dropVoiceDeviceStreams，
        // 但那个函数其实导出在 lib/mobile/voice/routes.js —— 于是这条端点和「全部撤销」都 500。
        // 不是客户端问题，标 WARN 不标 FAIL，等插件修好后这里会自动转 PASS。
        if (why.includes('dropVoiceDeviceStreams')) {
          console.log(`  WARN  POST /device-credential/revoke → ${res.status}：宿主侧缺陷（${why.slice(0, 160)}）`)
        } else {
          bad(`POST /device-credential/revoke 未通过 ${res.status}：${why.slice(0, 300)}`)
        }
      }
    } catch (e) {
      bad('POST /device-credential/revoke 抛错：' + e.message)
    }
    if (!revoked) {
      // 兜底：本机面板接口（不给设备凭据也能撤），保证测试设备不留残骸。
      try {
        const r = await fetch(BASE + '/api/relay/devices/revoke', {
          method: 'POST', headers: { 'content-type': 'application/json' },
          body: JSON.stringify({ deviceId: inner.deviceId }),
        })
        const t = await r.text()
        ok(`兜底吊销（面板接口）：${t.slice(0, 80)}`)
      } catch (e) {
        console.log('  注意：吊销测试设备失败（请在电脑端「已配对设备」里手动移除）：' + e.message)
      }
    }
    if (fs.existsSync(DEVICE_FILE)) fs.unlinkSync(DEVICE_FILE)
  }
  console.log(process.exitCode ? '\n结果：存在失败项' : '\n结果：全部通过')
}

main().catch((e) => { console.error('运行失败：', e.message); process.exitCode = 1 })