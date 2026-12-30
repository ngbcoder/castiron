'use client';

import { useSession } from '@/lib/auth-client';

export default function AdminPage() {
  const { data: session, isPending } = useSession();

  if (isPending) return <div className="py-12 text-center text-[#78716C]">Loading...</div>;
  if (!session?.user) return <div className="py-12 text-center text-[#78716C]">Sign in required.</div>;

  return (
    <div className="max-w-4xl mx-auto py-6 space-y-6">
      <h1 className="text-3xl font-serif font-bold text-[#1E1B18]">Admin</h1>
      <p className="text-sm text-[#78716C]">Signed in as {session.user.email}</p>
      <div className="bg-white rounded-3xl border border-[#E8E2D9] p-6 shadow-sm">
        <p className="text-sm text-[#78716C]">Admin tools coming soon.</p>
      </div>
    </div>
  );
}