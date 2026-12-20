// Offline sanity check for ../firestore.rules — NOT a substitute
// for the Firestore emulator (see README.md). No dependencies:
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
  ['C2 account order validated vs listing', 'validAccountOrder(request.resource.data)'],
  ['C2 floating price band ±15%', 'storedPrice * 0.85'],
  ['C2 fee is 1% (feeOk)', 'function feeOk('],
  ['C3 reserve stamps reservedBy', 'request.resource.data.reservedBy == request.auth.uid'],
  ['C3 reserve stamps reservedAt server time', 'request.resource.data.reservedAt == request.time'],
  ['C3 seller locked while reserved', "resource.data.status != 'reserved'"],
  ['C4 chat isSystem must be false', 'request.resource.data.isSystem == false'],
  ['C4 chat senderName is own name / Admin Gary admin-only', "request.resource.data.senderName == 'Admin Gary'"],
  ['C4 chat fallback label by role', "myTradeRole() == 'agent' ? 'Agent' : 'Buyer'"],
  ['H1 createdAt == request.time used', 'createdAt == request.time'],
  ['H1 updatedAt == request.time used', 'updatedAt == request.time'],
  ['H1 ping createdAt == request.time', "hasOnly(['orderId', 'senderId', 'createdAt'])"],
  ['H4 users email == token email', 'd.email == request.auth.token.email'],
  ['H4 reserved-name screen', 'function isReservedName('],
  ['H4 agentName is own name', "isOwnNameOrFallback(d.agentName, 'Agent')"],
  ['H4 sellerName is own name', "isOwnNameOrFallback(request.resource.data.sellerName, 'Seller')"],
  ['M2 fcm token size cap', 'request.resource.data.token.size() <= 1000'],
  ['M3 reports create closed keys', "match /reports/{reportId}"],
  ['M3 reports reporter is caller', 'request.resource.data.reporterId == request.auth.uid'],
  ['orderFlags admin read only', 'match /orderFlags/{orderId}'],
  ['users role flip allows updatedAt', "hasOnly(['role', 'updatedAt'])"],
  ['applications updatedAt server time', "'status', 'createdAt', 'updatedAt'"],
  ['telegram expiresAt bounded', "duration.value(20, 'm')"],
  ['admin email gate kept', "request.auth.token.email == 'arn0ld190487@gmail.com'"],
  ['order transitions kept', 'function canTransition('],
];
for (const [label, needle] of required) check(label, src.includes(needle));

// Things that must never come back.
const forbidden = [
  ['no client isSystem:true allowance', 'isSystem == true'],
  ['no admin read of fcmTokens', /match \/fcmTokens[\s\S]{0,400}allow read:[^;]*isAdmin/.test(src)],
];
check(forbidden[0][0], !src.includes(forbidden[0][1]));
check(forbidden[1][0], !forbidden[1][1]);

const serverTimeCount = (src.match(/== request\.time/g) || []).length;
check(`server-time checks present (${serverTimeCount})`, serverTimeCount >= 15);
const hasOnlyCount = (src.match(/hasOnly\(/g) || []).length;
check(`closed key sets present (${hasOnlyCount})`, hasOnlyCount >= 12);

console.log(failures === 0 ? '\nAll sanity checks passed.' : `\n${failures} check(s) FAILED.`);
process.exit(failures === 0 ? 0 : 1);
