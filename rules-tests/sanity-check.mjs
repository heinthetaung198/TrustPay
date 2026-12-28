// Offline sanity check for ../firestore.rules — NOT a substitute
// for the Firestore emulator (see README.md). Updated for the
// 2026-12-20 re-audit residuals (dispute freeze, function-only
// reserve + reservedOrderId binding, email_verified admin gate,
// stamp-forgery guard, ping/report TTL bounds, admin report /
// orderFlag resolution). No dependencies:
//   node rules-tests/sanity-check.mjs
// Checks: balanced braces/parens/brackets outside strings and
// comments, no `.exists` property misuse, and that the audit
// hardening clauses are present (so a future edit cannot silently
// drop one). Exits non-zero on any failure.
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const src = readFileSync(join(here, '..', 'firestore.rules'), 'utf8');

let failures = 0;
function check(label, ok) {
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${label}`);
  if (!ok) failures++;
}

// Strip // comments and '...' strings (rules strings are
// single-quoted; no escapes are used in this file).
const stripped = src
  .split('\n')
  .map((line) => {
    let out = '';
    let inString = false;
    for (let i = 0; i < line.length; i++) {
      const c = line[i];
      if (inString) {
        if (c === "'") inString = false;
        continue;
      }
      if (c === "'") { inString = true; out += "''"; continue; }
      if (c === '/' && line[i + 1] === '/') break;
      out += c;
    }
    return out;
  })
  .join('\n');

for (const [open, close, name] of [['{', '}', 'braces'], ['(', ')', 'parens'], ['[', ']', 'brackets']]) {
  let depth = 0;
  let wentNegative = false;
  for (const c of stripped) {
    if (c === open) depth++;
    if (c === close) { depth--; if (depth < 0) wentNegative = true; }
  }
  check(`balanced ${name}`, depth === 0 && !wentNegative);
}

check("rules_version = '2'", src.includes("rules_version = '2'"));
check('default deny present', /match \/\{document=\*\*\} \{\s*allow read, write: if false;/.test(src));
check('no .exists property misuse (exists() function only)',
  !/\)\.exists\b/.test(stripped) && !/\.data\.exists\b/.test(stripped));

// Audit clauses that must not regress.
const required = [
  ['C1 listings public read is active-only', 'allow read: if resource.data.active == true'],
  ['C2 money order validated vs listing', 'validMoneyOrder(request.resource.data)'],
  ['C3 account order create is function-only (money-only clause)', "request.resource.data.get('type', 'money') == 'money'"],
  ['C2 floating price band ±15%', 'storedPrice * 0.85'],
  ['C2 fee is 1% (feeOk)', 'function feeOk('],
  ['C3 reservedOrderId in account key set', "'reservedBy', 'reservedAt', 'reservedOrderId'"],
  ['C3 create forbids reserve stamps', "!('reservedOrderId' in request.resource.data)"],
  ['C3 stamp forgery guard present', 'function reserveStampsGuarded()'],
  ['C3 admin manual release active/sold only', "request.resource.data.status in ['active', 'sold']"],
  ['C3 seller locked while reserved', "resource.data.status != 'reserved'"],
  ['C4 chat isSystem must be false', 'request.resource.data.isSystem == false'],
  ['C4 chat senderName is own name / Admin admin-only', "request.resource.data.senderName in ['Admin', 'Admin Gary']"],
  ['C4 chat fallback label by role', "myTradeRole() == 'agent' ? 'Agent' : 'Buyer'"],
  ['H1 createdAt == request.time used', 'createdAt == request.time'],
  ['H1 updatedAt == request.time used', 'updatedAt == request.time'],
  ['H1 ping keys incl expiresAt', "hasOnly(['orderId', 'senderId', 'createdAt', 'expiresAt'])"],
  ['M1 ping/report expiresAt bounded ~30d', "duration.value(35, 'd')"],
  ['H4 users email == token email', 'd.email == request.auth.token.email'],
  ['H4 reserved-name screen', 'function isReservedName('],
  ['H4 agentName is own name', "isOwnNameOrFallback(d.agentName, 'Agent')"],
  ['H4 sellerName is own name', "isOwnNameOrFallback(request.resource.data.sellerName, 'Seller')"],
  ['M2 fcm token size cap 512', 'request.resource.data.token.size() <= 512'],
  ['M3 reports create closed keys', "match /reports/{reportId}"],
  ['M3 reports reporter is caller', 'request.resource.data.reporterId == request.auth.uid'],
  ['orderFlags admin read only', 'match /orderFlags/{orderId}'],
  ['users role flip allows updatedAt', "hasOnly(['role', 'updatedAt'])"],
  ['applications updatedAt server time', "'status', 'createdAt', 'updatedAt'"],
  ['telegram expiresAt bounded', "duration.value(20, 'm')"],
  ['admin email gate kept', "request.auth.token.email == 'arn0ld190487@gmail.com'"],
  ['admin gate requires email_verified', "request.auth.token.get('email_verified', false) == true"],
  ['dispute only from paid onward', "from in ['paid', 'confirmed', 'agent_sent']"],
  ['reports admin resolve status', "request.resource.data.get('status', 'open')"],
  ['orderFlags admin acknowledgement', "request.resource.data.get('acknowledged', false) is bool"],
  ['order transitions kept', 'function canTransition('],
  ['re-audit2 exotic lookalikes rejected', String.raw`\\x{249C}-\\x{24E9}`],
  ['uppercase Cyrillic confusable screened', String.raw`\\x{410}`],
  ['uppercase Cyrillic I confusable screened', String.raw`\\x{418}`],
  // Emulator rejected the literal-char pattern: reversed IPA
  // range U+0250-U+024F. Escapes only, IPA fixed to 250-2AF.
  ['exotic pattern RE2 escapes', String.raw`\\x{250}-\\x{2AF}`],
  ['re-audit2 listing title screened', 'function isImpersonatingListingTitle('],
  ['re-audit2 listing description screened', 'function isImpersonatingListingText('],
  ['boost chat owner/admin only', 'match /boostChats/{uid}'],
  ['boost chat thread/message bound via getAfter', 'function validBoostLast(d)'],
  ['boost chat unread counters exact', 'function validBoostCountersUpdate(d)'],
];
for (const [label, needle] of required) check(label, src.includes(needle));
check('exotic pattern no reversed IPA range', !src.includes('ɐ-ɏ'));
// Emulator 2026-12-20: layered screens blew the
// 1000-expression limit on listing create. Each screen
// must stay ONE matches() call with a combined pattern.
const screenMatches = (src.match(/\.matches\(/g) || []).length;
check(`screening matches() calls bounded (${screenMatches})`,
  screenMatches <= 8);
check('title screen not layered on description screen',
  !/function isImpersonatingListingTitle\(text\) \{[^}]*isImpersonatingListingText/.test(src));

// Things that must never come back.
const forbidden = [
  ['no client isSystem:true allowance', 'isSystem == true'],
  ['no admin read of fcmTokens', /match \/fcmTokens[\s\S]{0,400}allow read:[^;]*isAdmin/.test(src)],
  // Re-audit: no client path may set a listing reserved, and
  // pre-payment dispute must not come back.
  ['no client active->reserved allowance', "request.resource.data.status == 'reserved'"],
  ['no admin set-reserved allowance', "status in ['active', 'reserved', 'sold']"],
  ['no pre-payment dispute allowance',
    /from in \['pending_agent', 'pending_payment', 'paid',\s*'confirmed', 'agent_sent'\]\s*&& to == 'disputed'/.test(src)],
  ['no direct account-order create validation', 'validAccountOrder('],
];
check(forbidden[0][0], !src.includes(forbidden[0][1]));
check(forbidden[1][0], !forbidden[1][1]);
check(forbidden[2][0], !src.includes(forbidden[2][1]));
check(forbidden[3][0], !src.includes(forbidden[3][1]));
check(forbidden[4][0], !forbidden[4][1]);
check(forbidden[5][0], !src.includes(forbidden[5][1]));

// Display-name edit (2026-12-22): post-batch own-name helper
// and the two narrow name-sync clauses must stay.
check('display-name sync isOwnNameAfter uses getAfter',
  /function isOwnNameAfter\(name\) \{[\s\S]{0,600}getAfter\(/.test(src));
check('listings name-sync clause name-only',
  src.includes("hasOnly(['agentName', 'updatedAt'])"));
check('accountListings name-sync clause name-only',
  src.includes("hasOnly(['sellerName', 'updatedAt'])"));

const serverTimeCount = (src.match(/== request\.time/g) || []).length;
check(`server-time checks present (${serverTimeCount})`, serverTimeCount >= 15);
const hasOnlyCount = (src.match(/hasOnly\(/g) || []).length;
check(`closed key sets present (${hasOnlyCount})`, hasOnlyCount >= 12);

console.log(failures === 0 ? '\nAll sanity checks passed.' : `\n${failures} check(s) FAILED.`);
process.exit(failures === 0 ? 0 : 1);
