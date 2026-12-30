const { randomInt, createHash } = require('crypto');
const { authenticate } = require('../_auth');
const { sql, ensureHouseholdTables, ensureMemberOrClaim } = require('../_db');

const CODE_CHARS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
const INVITE_TTL_MS = 48 * 60 * 60 * 1000;

function generateCode() {
  let code = '';
  for (let i = 0; i < 6; i++) code += CODE_CHARS[randomInt(CODE_CHARS.length)];
  return code;
}
function hashCode(code) {
  return createHash('sha256').update(code).digest('hex');
}

module.exports = async function handler(req, res) {
  if (req.method !== 'POST') {
    res.setHeader('Allow', ['POST']);
    return res.status(405).json({ error: `Method ${req.method} Not Allowed` });
  }
  try {
    const auth = await authenticate(req);
    if (auth.error || auth.status) return res.status(auth.status).json(auth.body);

    const { householdId, email } = req.body || {};
    if (!householdId || typeof householdId !== 'string') {
      return res.status(400).json({ error: 'Missing householdId' });
    }
    if (!email || typeof email !== 'string') {
      return res.status(400).json({ error: 'Missing email' });
    }

    await ensureHouseholdTables();
    const isMember = await ensureMemberOrClaim(householdId, auth.userId);
    if (!isMember) return res.status(403).json({ error: 'Not a member of this household' });

    const now = Date.now();
    await sql`UPDATE household_invites SET used_at = ${now} WHERE household_id = ${householdId} AND used_at IS NULL;`;

    const code = generateCode();
    const expiresAt = now + INVITE_TTL_MS;
    await sql`INSERT INTO household_invites (code_hash, household_id, created_by, expires_at) VALUES (${hashCode(code)}, ${householdId}, ${auth.userId}, ${expiresAt});`;

    const joinUrl = `https://castironapp.vercel.app/join?code=${code}`;

    // Optional email send via Resend
    let emailed = false;
    const apiKey = process.env.RESEND_API_KEY;
    if (apiKey) {
      try {
        const r = await fetch('https://api.resend.com/emails', {
          method: 'POST',
          headers: { Authorization: `Bearer ${apiKey}`, 'Content-Type': 'application/json' },
          body: JSON.stringify({
            from: process.env.INVITE_FROM_EMAIL || 'Castiron <onboarding@resend.dev>',
            to: [email],
            subject: 'You are invited to a Castiron household',
            html: `<p>You've been invited to join a household on Castiron.</p><p>Your invite code: <strong>${code}</strong></p><p>Or join directly: <a href="${joinUrl}">${joinUrl}</a></p><p>This code expires in 48 hours.</p>`,
          }),
        });
        emailed = r.ok;
      } catch (e) {
        emailed = false;
      }
    }

    return res.status(200).json({ code, householdId, expiresAt, joinUrl, emailed });
  } catch (err) {
    console.error('Invite email error:', err);
    return res.status(500).json({ error: 'Internal server error', details: String(err) });
  }
};