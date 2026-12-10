import React from 'react';
import type { User } from 'firebase/auth';
import {
  Clapperboard,
  FolderKanban,
  Lock,
  LogIn,
  LogOut,
  ShieldAlert,
  ShieldCheck,
  SlidersHorizontal,
  Users,
} from 'lucide-react';
import { ADMIN_EMAIL } from '../lib/firestoreStore';

interface AuthGateViewProps {
  authReady: boolean;
  authBusy: boolean;
  checkingAccess: boolean;
  unauthorizedUser: User | null;
  errorMessage: string | null;
  onSignIn: () => void;
  onSignOut: () => void;
}

export const AuthGateView: React.FC<AuthGateViewProps> = ({
  authReady,
  authBusy,
  checkingAccess,
  unauthorizedUser,
  errorMessage,
  onSignIn,
  onSignOut,
}) => {
  if (!authReady || checkingAccess) {
    return (
      <div className="min-h-screen bg-[#F8FAFC] text-[#0F172A] flex items-center justify-center p-6">
        <div className="bg-white border border-slate-200 rounded-2xl px-8 py-7 max-w-sm w-full text-center space-y-3 shadow-sm">
          <div className="w-11 h-11 rounded-xl bg-slate-900 text-white flex items-center justify-center mx-auto">
            <Clapperboard className="w-5 h-5" />
          </div>
          <div className="font-display text-lg font-bold tracking-tight text-slate-900">
            ToneCraft
          </div>
          <p className="text-xs text-slate-500">
            {checkingAccess
              ? 'Verifying studio access permissions...'
              : 'Checking your Firebase session...'}
          </p>
        </div>
      </div>
    );
  }

  // Signed-in Google user is NOT on the private Admin allowlist
  if (unauthorizedUser) {
    return (
      <div className="min-h-screen bg-[#F8FAFC] text-[#0F172A] flex items-center justify-center p-6">
        <div className="bg-white border border-slate-200 rounded-2xl p-8 max-w-md w-full space-y-5 shadow-sm">
          <div className="w-11 h-11 rounded-xl bg-red-50 border border-red-200 text-red-600 flex items-center justify-center">
            <ShieldAlert className="w-5 h-5" />
          </div>

          <div className="space-y-1.5">
            <h1 className="font-display text-xl font-bold text-slate-900">
              Private Studio — Access Restricted
            </h1>
            <p className="text-xs text-slate-600 leading-relaxed">
              <strong>ToneCraft</strong> is restricted to approved Google accounts only because AI
              video generation uses live API credits.
            </p>
          </div>

          <div className="p-3.5 rounded-xl bg-slate-50 border border-slate-200 text-xs space-y-1">
            <div className="text-slate-500">Signed in as:</div>
            <div className="font-semibold text-slate-900">
              {unauthorizedUser.email || unauthorizedUser.displayName}
            </div>
            <div className="text-[11px] text-red-700 pt-1">
              This account is not currently on the approved studio allowlist. Ask the admin (
              {ADMIN_EMAIL}) to approve your Google email in Admin Access.
            </div>
          </div>

          <button
            type="button"
            disabled={authBusy}
            onClick={onSignOut}
            className="w-full px-4 py-2.5 text-sm font-semibold text-white bg-slate-900 hover:bg-slate-800 disabled:opacity-50 rounded-xl transition-colors flex items-center justify-center gap-2 cursor-pointer"
          >
            <LogOut className="w-4 h-4" />
            {authBusy ? 'Signing out...' : 'Sign Out & Switch Google Account'}
          </button>
        </div>
      </div>
    );
  }

  return (
    <div className="min-h-screen bg-[#F8FAFC] text-[#0F172A] flex flex-col justify-between px-5 sm:px-8 py-6 pb-safe">
      <div className="max-w-5xl w-full mx-auto flex flex-wrap items-center justify-between gap-2 py-2">
        <span className="font-display text-xl font-bold tracking-tight text-slate-900">
          ToneCraft
        </span>
        <span className="text-xs text-slate-500">
          Automated YouTube Nursery Rhyme AI Video Studio
        </span>
      </div>

      <main className="flex-1 flex items-center justify-center py-8 sm:py-12">
        <div className="max-w-5xl w-full grid grid-cols-1 lg:grid-cols-12 gap-8 lg:gap-10 items-center">
          {/* Left Studio Value Column */}
          <div className="lg:col-span-7 space-y-6">
            <div className="space-y-3">
              <div className="inline-flex items-center gap-2 text-xs font-semibold text-[#2563EB]">
                <Lock className="w-4 h-4" />
                Private Invite-Only Workspace
              </div>
              <h1 className="font-display text-3xl sm:text-4xl font-bold tracking-tight text-slate-900 leading-tight">
                Sign in to open your ToneCraft studio
              </h1>
              <p className="text-sm sm:text-base text-slate-600 leading-relaxed max-w-xl">
                Manage nursery rhyme video projects in Firebase Firestore, share a global Character
                Vault alongside project-specific casts, and set per-project credit budgets before
                rendering.
              </p>
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-3 gap-3.5">
              <div className="bg-white border border-slate-200 rounded-xl p-4 space-y-1.5">
                <FolderKanban className="w-4 h-4 text-[#2563EB]" />
                <div className="text-xs font-semibold text-slate-900">Project Dashboard</div>
                <p className="text-xs text-slate-500 leading-relaxed">
                  Open any saved video project from Firestore and resume its audio-synced scene
                  timeline.
                </p>
              </div>
              <div className="bg-white border border-slate-200 rounded-xl p-4 space-y-1.5">
                <Users className="w-4 h-4 text-[#2563EB]" />
                <div className="text-xs font-semibold text-slate-900">Global + Project Cast</div>
                <p className="text-xs text-slate-500 leading-relaxed">
                  Reuse global characters across videos or create dedicated characters per project.
                </p>
              </div>
              <div className="bg-white border border-slate-200 rounded-xl p-4 space-y-1.5">
                <SlidersHorizontal className="w-4 h-4 text-[#2563EB]" />
                <div className="text-xs font-semibold text-slate-900">Project Credit Caps</div>
                <p className="text-xs text-slate-500 leading-relaxed">
                  Set an exact credit budget limit on every project before AI video generation runs.
                </p>
              </div>
            </div>
          </div>

          {/* Right Sign-In Card */}
          <div className="lg:col-span-5">
            <div className="bg-white border border-slate-200 rounded-2xl p-6 sm:p-7 shadow-sm space-y-5 max-w-md mx-auto lg:max-w-none">
              <div className="space-y-1.5">
                <div className="w-11 h-11 rounded-xl bg-slate-900 text-white flex items-center justify-center mb-3">
                  <ShieldCheck className="w-5 h-5" />
                </div>
                <h2 className="text-lg font-semibold text-slate-900">Sign in to ToneCraft</h2>
                <p className="text-xs sm:text-sm text-slate-500 leading-relaxed">
                  Only the studio admin and approved Google accounts can sign in.
                </p>
              </div>

              {errorMessage && (
                <div className="p-3.5 rounded-xl bg-red-50 border border-red-200 text-xs text-red-800 leading-relaxed">
                  {errorMessage}
                </div>
              )}

              <button
                type="button"
                disabled={authBusy}
                onClick={onSignIn}
                className="w-full min-h-[48px] px-4 py-3 text-sm font-semibold text-white bg-[#2563EB] hover:bg-blue-700 disabled:opacity-50 rounded-xl transition-colors flex items-center justify-center gap-2 cursor-pointer"
              >
                <LogIn className="w-4 h-4" />
                {authBusy ? 'Opening Google Sign-In...' : 'Continue with Google'}
              </button>

              <p className="text-xs text-slate-500 leading-relaxed pt-2 border-t border-slate-100">
                Protected by Firebase Authentication and invite-only Firestore Security Rules.
              </p>
            </div>
          </div>
        </div>
      </main>

      <footer className="max-w-5xl w-full mx-auto py-2 text-xs text-slate-400 flex flex-wrap items-center justify-between gap-2">
        <span>ToneCraft · Private Firebase Studio</span>
        <span>Audio-Synced AI Video Pipeline</span>
      </footer>
    </div>
  );
};
