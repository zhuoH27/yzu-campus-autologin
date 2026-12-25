// campus_login_node.js —— 校园网自动认证 HTTP 执行体（由 campus_login.ps1 调用）
// 输入：stdin 一行 JSON {"user":..,"pass":..,"service":..,"portalUrl":..,"mode":"login|services"}
//      （管道传递，不进命令行/环境变量/日志）；手动调试可用 CAMPUS_USER/CAMPUS_PASS/
//      CAMPUS_SERVICE/CAMPUS_PORTAL_URL 环境变量。
// portalUrl：使用者自己的认证入口链接（https://sso.yzu.edu.cn/login?service=...），
//      查询串与各接口地址全部由它派生，脚本内不保存任何个人参数。
// 为什么 HTTP 走 Node：sso.yzu.edu.cn 的 CAS POST 对 TLS 客户端栈敏感，实测
// 仅 Node(OpenSSL) 能拿到 302，Schannel(.NET/curl)/Python 均被重渲染登录页(200)，
// 请求字节完全一致也一样（已用多组对照实验核实）。
// 退出码：0 = 成功；1 = 失败（可重试）；2 = 参数/凭据缺失；4 = 凭据被拒绝（账号/密码错误、验证码、锁定）
'use strict';
const crypto = require('crypto');
const fs = require('fs');

// ---------- 输入 ----------
let USER = process.env.CAMPUS_USER || '';
let PASS = process.env.CAMPUS_PASS || '';
let SERVICE_NAME = process.env.CAMPUS_SERVICE || '电信互联网服务';
let PORTAL_URL = process.env.CAMPUS_PORTAL_URL || '';
let MODE = 'login';
if (!process.stdin.isTTY) {
  try {
    const j = JSON.parse(fs.readFileSync(0, 'utf8').split(/\r?\n/)[0].trim());
    USER = j.user || USER; PASS = j.pass || PASS;
    if (j.service) SERVICE_NAME = j.service;
    if (j.portalUrl) PORTAL_URL = j.portalUrl;
    if (j.mode) MODE = j.mode;
  } catch (e) { /* 参数缺失走统一报错 */ }
}
if (!USER || !PASS) { console.log('[!] 缺少凭据（stdin JSON 或 CAMPUS_USER/CAMPUS_PASS）'); process.exit(2); }
if (/\uFFFD/.test(SERVICE_NAME)) { console.log('[!] 服务名编码损坏（管道编码不匹配），拒绝执行'); process.exit(2); } // 防 GBK/UTF-8 错配把错误服务名发给服务器

// ---------- 由认证入口链接派生端点（service= 内为 eportal 地址 + 查询串） ----------
function derivePortal(portalUrl) {
  const s = String(portalUrl).trim();
  let u;
  try { u = new URL(s); } catch (e) { return null; }
  if (!/^https?:$/.test(u.protocol) || !/login/i.test(u.pathname)) return null;
  // service= 值有两种形态：整体百分号编码（地址栏原样）或已解码；
  // 前者取整段解码，后者 URLSearchParams 只能截到第一个 &，故候选全解码后选查询串最长的
  const cands = [];
  const idx = s.indexOf('service=');
  const raw = idx >= 0 ? s.slice(idx + 8) : '';
  try { cands.push(decodeURIComponent(raw)); } catch (e) { /* 忽略 */ }
  const sp = u.searchParams.get('service');
  if (sp) cands.push(sp);
  let best = null;
  for (const c of cands) {
    try {
      const e = new URL(c);
      if (/^https?:$/.test(e.protocol) && (!best || e.search.length > best.search.length)) best = e;
    } catch (e) { /* 候选无效，跳过 */ }
  }
  if (!best) return null;
  const entryQs = best.search.slice(1);
  if (!entryQs) return null;
  return {
    casUrl: s,                                                     // 登录页 GET（即入口链接本身）
    casPost: u.origin + u.pathname,                                // 登录表单 POST
    entryQs: entryQs,                                              // loginOfCas 的 queryString
    eportalApi: best.origin + best.pathname.replace(/[^/]*$/, '') + 'InterFace.do?method=',
  };
}
const P = derivePortal(PORTAL_URL);
if (!P) { console.log('[!] portalUrl 无效：需为完整认证链接（https://sso.yzu.edu.cn/login?service=...）'); process.exit(2); }
const ENTRY_QS = P.entryQs, CAS_URL = P.casUrl, CAS_POST = P.casPost, EPORTAL_API = P.eportalApi;
const TIMEOUT_MS = 30000;
const MAX_HOPS = 5;          // 跳转链上限（实测 2-3 跳）
const DEADLINE_MS = 240000;  // 总时限 240s：远小于计划任务 600s 上限，杜绝孤儿进程/静默超时

// 总时限兜底：任何拖沓都在 240s 内收敛
setTimeout(() => { console.log('=== 认证失败：总时限 ' + (DEADLINE_MS / 1000) + 's 到期 ==='); process.exit(1); }, DEADLINE_MS);

// ---------- Cookie 罐（按 host 隔离） ----------
const jar = new Map();
function storeCookies(res, urlStr) {
  const host = new URL(urlStr).hostname;
  const list = res.headers.getSetCookie ? res.headers.getSetCookie() : [];
  for (const sc of list) {
    const [pair] = sc.split(';'); const eq = pair.indexOf('=');
    if (eq < 0) continue;
    const name = pair.slice(0, eq).trim(), value = pair.slice(eq + 1).trim();
    if (!jar.has(host)) jar.set(host, new Map());
    if (/Max-Age=0|expires=Thu, 01 Jan 1970/i.test(sc)) jar.get(host).delete(name); else jar.get(host).set(name, value);
  }
}
function cookieHeader(urlStr) {
  const host = new URL(urlStr).hostname; const parts = [];
  for (const [h, kv] of jar) if (host === h || host.endsWith('.' + h)) for (const [n, v] of kv) parts.push(n + '=' + v);
  return parts.join('; ');
}

// ---------- AES-ECB（与 CAS 前端 aesEncrypt 一致：key = Base64 解码） ----------
function aesEnc(b64key, msg) {
  const key = Buffer.from(b64key, 'base64');
  const c = crypto.createCipheriv('aes-' + key.length * 8 + '-ecb', key, null);
  return Buffer.concat([c.update(msg, 'utf8'), c.final()]).toString('base64');
}

async function req(urlStr, opts = {}) {
  const res = await fetch(urlStr, {
    redirect: 'manual',
    method: opts.method || 'GET',
    headers: { 'Cookie': cookieHeader(urlStr), 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)', ...(opts.headers || {}) },
    body: opts.body,
    signal: AbortSignal.timeout(TIMEOUT_MS),
  });
  storeCookies(res, urlStr);
  return res;
}
// eportal InterFace.do 要求字段双重 URL 编码（AuthInterFace.js 的 encodeParams 行为）
const dd = (s) => encodeURIComponent(encodeURIComponent(s));

function grab(html, id) {
  const m = html.match(new RegExp('id="' + id + '">([^<]*)<'));
  return m ? m[1].trim() : '';
}
// 日志脱敏：userIndex/userId 一律涂掉（响应原文永不进日志）
function redact(s) { return String(s || '').replace(/(userIndex|userId)[^,}\s]*/gi, '$1=[REDACTED]'); }
function safeMsg(s, n) { return redact(s).slice(0, n || 60); }

// ---------- A/B/C：CAS 登录 -> 跟随跳转到 eportal 落地页 ----------
async function casLanding() {
  let res = await req(CAS_URL);
  if (res.status !== 200 && res.status !== 302) throw new Error('CAS 登录页 HTTP ' + res.status);
  let cur = '';
  if (res.status === 302) {
    // 罕见：CAS 侧已有会话直接放行，沿跳转链到 eportal 落地页，跳过 A/B
    cur = new URL(res.headers.get('location'), CAS_URL).href;
    console.log('[A] CAS 直接 302 放行（已有会话），跳过登录表单');
  } else {
    const html = await res.text();
    const croypto = grab(html, 'login-croypto'), flowkey = grab(html, 'login-page-flowkey');
    if (!croypto || !flowkey) throw new Error('登录页缺少 login-croypto / login-page-flowkey（页面结构可能已变化）');
    console.log('[A] CAS 登录页 OK（croypto/flowkey 长度 ' + croypto.length + '/' + flowkey.length + '）');

    // ---- B. 提交 CAS 登录表单（密码 AES-ECB 加密，仅密文出网） ----
    const form = new URLSearchParams();
    form.set('username', USER);
    form.set('password', aesEnc(croypto, PASS));
    form.set('croypto', croypto);
    form.set('captcha_payload', aesEnc(croypto, JSON.stringify({})));
    form.set('execution', flowkey);
    form.set('_eventId', 'submit');
    form.set('type', 'UsernamePassword');
    form.set('geolocation', '');
    res = await req(CAS_POST, { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' }, body: form.toString() });
    if (res.status !== 302) {
      const body = await res.text();
      const m = body.match(/login-error-msg[^>]*>([^<]*)</);
      const hint = m ? m[1].trim() : '';
      const err = new Error('CAS 登录未跳转（HTTP ' + res.status + (hint ? '，提示：' + safeMsg(hint) : '') + '）');
      err.retryable = !/用户名|密码|验证码|锁定|错误/.test(hint); // 凭据/验证码类错误重试无意义
      throw err;
    }
    console.log('[B] CAS 登录 OK（302 -> eportal ticket）');
    cur = new URL(res.headers.get('location'), CAS_POST).href;
  }

  // ---- C. 跟随跳转到 eportal 落地页 ----
  let landing = '';
  for (let hop = 0; hop < MAX_HOPS; hop++) {
    const r = await req(cur);
    landing = await r.text();
    const loc = r.headers.get('location');
    if (r.status >= 300 && r.status < 400 && loc) { cur = new URL(loc, cur).href; continue; }
    break;
  }
  const isSelectionPage = /selectService|net_access_type|getServices|选择服务/.test(landing);
  console.log('[C] eportal 落地 OK（选择服务页：' + isSelectionPage + '）');
  return { cur, landing, isSelectionPage };
}

// ---------- 查询可选服务名（mode=services，只查询不改选） ----------
function extractServiceNames(txt) {
  // 服务名藏在 JSON 字段 serviceName/serviceShowName 里；服务清单以转义 JSON
  // 嵌在外层 JSON 的 HTML 串中（\"serviceName\":\"...\"），先统一还原引号再取值
  const names = [];
  const un = String(txt).replace(/\\"/g, '"');
  for (const key of ['serviceName', 'serviceShowName']) {
    const parts = un.split('"' + key + '":');
    for (let i = 1; i < parts.length; i++) {
      const seg = parts[i];
      const q1 = seg.indexOf('"');
      if (q1 !== 0) continue;
      const q2 = seg.indexOf('"', q1 + 1);
      if (q2 < 0) continue;
      const v = seg.slice(q1 + 1, q2);
      if (v && names.indexOf(v) < 0) names.push(v);
    }
  }
  return names;
}

async function listServices() {
  jar.clear();
  const { cur } = await casLanding();
  const res = await req(EPORTAL_API + 'getServices&queryString=' + encodeURIComponent(ENTRY_QS), {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'Referer': cur },
    body: '',
  });
  const txt = await res.text();
  console.log('[S] getServices HTTP ' + res.status);
  const names = extractServiceNames(txt);
  if (names.length) {
    console.log('[S] 可选服务名（填入 config.json 的 serviceName）：');
    for (const n of names) console.log('    - ' + n);
  } else {
    console.log('[S] 未能从返回中提取服务名（前 300 字符）：' + redact(txt).slice(0, 300));
    throw new Error('getServices 返回中无 serviceName');
  }
}

// ---------- 单次完整登录流程 ----------
async function attempt() {
  // 每次尝试从零开始：清空 Cookie，避免上一次尝试的 SESSION 让 CAS 直接 302 跳走
  jar.clear();
  const { cur, isSelectionPage } = await casLanding();

  // ---- D. 需要时选择目标服务（等价页面 selectService -> loginOfCas；自动跳转则跳过） ----
  let loginResult = null;
  if (isSelectionPage) {
    const body = 'userId=' + dd(USER) + '&flag=casauthofservicecheck&service=' + dd(SERVICE_NAME) +
      '&queryString=' + dd(ENTRY_QS) + '&operatorPwd=&operatorUserId=&passwordEncrypt=' + dd('false') +
      '&rememberService=' + dd('true');
    try {
      const res = await req(EPORTAL_API + 'loginOfCas', {
        method: 'POST',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'Referer': cur },
        body,
      });
      const txt = await res.text();
      try { loginResult = JSON.parse(txt); } catch (e) { loginResult = { result: 'badjson', message: 'non-JSON(HTTP ' + res.status + ')' }; }
      console.log('[D] loginOfCas[' + SERVICE_NAME + '] result=' + (loginResult.result || '?') + (loginResult.message ? ' msg=' + safeMsg(loginResult.message) : ''));
    } catch (e) {
      // 网络异常不提前定罪：转入 E 步裁定（可能旧会话仍在线）
      loginResult = { result: 'error', message: e.message };
      console.log('[D] loginOfCas 请求异常（转入 E 步裁定）：' + safeMsg(e.message));
    }
  } else {
    console.log('[D] 页面已自动选择并跳转，按约定跳过选择步骤');
  }

  // ---- E. 复核在线状态（最终判定以本步为准；result=wait 为登录后瞬态，轮询至多 5 次） ----
  let j = null;
  for (let k = 1; k <= 5; k++) {
    const res = await req(EPORTAL_API + 'getOnlineUserInfo', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8' },
      body: 'userIndex=',
    });
    const info = await res.text();
    try { j = JSON.parse(info); } catch (e) { throw new Error('getOnlineUserInfo 返回非 JSON（HTTP ' + res.status + '）'); }
    console.log('[E] online(' + k + '/5): result=' + j.result + ' service=' + (j.service || '(空)') + (j.message ? ' msg=' + safeMsg(j.message) : ''));
    if (j.result === 'success' || j.result === 'fail') break;
    await new Promise((s) => setTimeout(s, 2000));
  }

  const online = j.result === 'success';
  const svcOk = !j.service || j.service === SERVICE_NAME;
  return { online, svcOk, service: j.service || '', loginResult };
}

(async () => {
  if (MODE === 'services') {
    try {
      await listServices();
      console.log('=== 服务选项查询完成 ===');
      process.exit(0);
    } catch (e) {
      console.log('=== 服务选项查询失败：' + safeMsg(e.message, 120) + ' ===');
      process.exit(1);
    }
  }

  let lastErr = null;
  for (let i = 1; i <= 2; i++) {
    try {
      const r = await attempt();
      if (r.online && r.svcOk) {
        console.log('=== 认证完成（在线，服务=' + (r.service || SERVICE_NAME) + '） ===');
      } else if (r.online && !r.svcOk) {
        // 自动选择的服务与目标不一致：按“自动跳转则不再选”的约定只告警
        console.log('[!] 警告：当前服务为[' + r.service + ']，非目标[' + SERVICE_NAME + ']（自动选择已生效，按约定不再改选）');
        console.log('=== 认证完成（在线，服务=' + r.service + '，WRONG-SERVICE） ===');
      } else {
        // 只带 result/message（且消息脱敏），响应原文与 userIndex 永不进日志
        const lr = r.loginResult || {};
        throw new Error('未在线：result=' + (lr.result || '?') + (lr.message ? ' msg=' + safeMsg(lr.message) : ''));
      }
      // ---- F. 外网连通性抽检（信息性，不影响判定；双探针） ----
      let probed = false;
      for (const t of ['http://connect.rom.miui.com/generate_204', 'http://www.baidu.com']) {
        try {
          const p = await fetch(t, { redirect: 'manual', signal: AbortSignal.timeout(10000) });
          console.log('[F] 外网连通性抽检：' + t + ' -> HTTP ' + p.status);
          probed = true;
          break;
        } catch (e) { /* 尝试下一个探针 */ }
      }
      if (!probed) console.log('[F] 外网连通性抽检失败（两探针均不可达）');
      process.exit(0);
    } catch (e) {
      lastErr = e;
      console.log('[!] 第 ' + i + ' 次尝试失败：' + safeMsg(e.message, 120));
      if (e.retryable === false) break;
      if (i < 2) await new Promise((s) => setTimeout(s, 3000));
    }
  }
  const rejected = !!(lastErr && lastErr.retryable === false);
  console.log('=== 认证失败：' + safeMsg(lastErr ? lastErr.message : '未知错误', 120) + ' ===');
  if (rejected) {
    // 凭据/验证码/锁定类拒绝：重试无意义，用独立退出码告知调用方计入护栏
    console.log('=== 凭据被拒绝（账号或密码错误 / 验证码 / 锁定），请更新密码后再试 ===');
    process.exit(4);
  }
  process.exit(1);
})();
