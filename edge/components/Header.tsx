'use client';

import Image from 'next/image';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { signOut, useSession } from '@/lib/auth-client';
import { clearAccessTokenCache } from '@/lib/sync';

export default function Header() {
  const router = useRouter();
  const { data: session, isPending } = useSession();
  const user = session?.user;

  async function handleSignOut() {
    await signOut();
    clearAccessTokenCache();
    router.push('/login');
    router.refresh();
  }

  return (
    <header className="sticky top-0 z-40 bg-white/80 backdrop-blur-md border-b border-[#E8E2D9]">
      <div className="max-w-6xl mx-auto px-4 h-16 flex items-center justify-between">
        <Link href="/" className="flex items-center" aria-label="Castiron home">
          <Image
            src="/branding/castiron-wordmark.png"
            alt="Castiron"
            width={1176}
            height={390}
            className="h-7 w-auto"
            priority
          />
        </Link>

        <nav className="flex items-center gap-6 font-medium text-sm">
          <Link
            href="/recipes"
            className="hover:text-[#C85A32] transition-colors"
          >
            Recipe Box
          </Link>
          <Link
            href="/grocery"
            className="hover:text-[#C85A32] transition-colors"
          >
            Grocery
          </Link>
          <Link
            href="/pantry"
            className="hover:text-[#C85A32] transition-colors"
          >
            Pantry
          </Link>
          <Link
            href="/invite"
            className="hover:text-[#C85A32] transition-colors"
          >
            Invite
          </Link>
          <Link
            href="/admin"
            className="hover:text-[#C85A32] transition-colors"
          >
            Admin
          </Link>
          {!isPending &&
            (user ? (
              <>
                <span className="hidden sm:inline text-[#78716C]">
                  {user.email}
                </span>
                <button
                  type="button"
                  onClick={handleSignOut}
                  className="px-4 py-2 rounded-full bg-[#C85A32] text-white hover:bg-[#b04d27] transition-colors font-medium shadow-sm cursor-pointer"
                >
                  Sign Out
                </button>
              </>
            ) : (
              <Link
                href="/login"
                className="px-4 py-2 rounded-full bg-[#C85A32] text-white hover:bg-[#b04d27] transition-colors font-medium shadow-sm"
              >
                Sign In
              </Link>
            ))}
        </nav>
      </div>
    </header>
  );
}
