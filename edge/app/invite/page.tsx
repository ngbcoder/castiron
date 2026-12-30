'use client';

import { useState } from 'react';

export default function InvitePage() {
  const [householdId, setHouseholdId] = useState('');
  const [email, setEmail] = useState('');
  const [result, setResult] = useState<{ code: string; joinUrl: string; emailed: boolean } | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);

  async function handleGenerate(e: React.FormEvent) {
    e.preventDefault();
    setError(null);
    setResult(null);
    setLoading(true);
    try {
      const res = await fetch('/api/household/invite-email', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        credentials: 'include',
        body: JSON.stringify({ householdId, email }),
      });
      const data = await res.json();
      if (!res.ok) throw new Error(data.error || 'Failed to generate invite');
      setResult({ code: data.code, joinUrl: data.joinUrl, emailed: data.emailed });
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Failed to generate invite');
    } finally {
      setLoading(false);
    }
  }

  return (
    <div className="max-w-xl mx-auto py-6 space-y-6">
      <div>
        <h1 className="text-3xl font-serif font-bold text-[#1E1B18]">Invite to Household</h1>
        <p className="text-sm text-[#78716C]">Generate a 6-character code or email an invite link.</p>
      </div>

      <form onSubmit={handleGenerate} className="bg-white rounded-3xl border border-[#E8E2D9] p-6 shadow-sm space-y-4">
        <div>
          <label className="block text-xs font-semibold text-[#78716C] mb-1 uppercase tracking-wider">Household ID</label>
          <input type="text" required value={householdId} onChange={(e) => setHouseholdId(e.target.value)} className="w-full px-4 py-2.5 rounded-xl border border-[#E8E2D9] bg-[#FAF7F2] text-sm" />
        </div>
        <div>
          <label className="block text-xs font-semibold text-[#78716C] mb-1 uppercase tracking-wider">Invitee Email (optional, sends email if configured)</label>
          <input type="email" value={email} onChange={(e) => setEmail(e.target.value)} className="w-full px-4 py-2.5 rounded-xl border border-[#E8E2D9] bg-[#FAF7F2] text-sm" />
        </div>
        <button type="submit" disabled={loading} className="w-full py-2.5 rounded-xl bg-[#C85A32] text-white font-semibold hover:bg-[#b04d27] transition-colors text-sm shadow-sm cursor-pointer disabled:opacity-50">
          {loading ? 'Generating...' : 'Generate Invite'}
        </button>
      </form>

      {error && <div className="p-4 rounded-2xl bg-amber-50 text-amber-800 border border-amber-200 text-sm">{error}</div>}

      {result && (
        <div className="bg-white rounded-3xl border border-[#E8E2D9] p-6 shadow-sm space-y-3">
          <div className="text-center">
            <p className="text-xs text-[#78716C] uppercase tracking-wider">Invite Code</p>
            <p className="text-3xl font-mono font-bold text-[#1E1B18] tracking-widest">{result.code}</p>
          </div>
          <p className="text-sm text-[#78716C] break-all">{result.joinUrl}</p>
          {result.emailed && <p className="text-sm text-green-700">Email sent.</p>}
          {!result.emailed && email && <p className="text-sm text-amber-700">Email not sent (provider not configured). Share the code/link manually.</p>}
        </div>
      )}
    </div>
  );
}