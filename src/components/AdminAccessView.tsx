import React, { useCallback, useEffect, useState } from 'react';
import {
  Check,
  Copy,
  Lock,
  MailPlus,
  PauseCircle,
  PlayCircle,
  RefreshCw,
  ShieldCheck,
  Trash2,
  UserCheck,
} from 'lucide-react';
import type { AllowedUserEntry } from '../types';
import {
  ADMIN_EMAIL,
  fetchAllowedUsers,
  removeAllowedUserInFirestore,
  upsertAllowedUserInFirestore,
} from '../lib/firestoreStore';
import { ConfirmDialog } from './ConfirmDialog';

interface AdminAccessViewProps {
  adminUid: string;
  adminEmail: string;
  onInfo: (msg: string) => void;
  onError: (msg: string) => void;
}

export const AdminAccessView: React.FC<AdminAccessViewProps> = ({
  adminUid,
  adminEmail,
  onInfo,
  onError,
}) => {
  const [entries, setEntries] = useState<AllowedUserEntry[]>([]);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [busyEmail, setBusyEmail] = useState<string | null>(null);
  const [pendingRevokeEntry, setPendingRevokeEntry] = useState<AllowedUserEntry | null>(null);
  const [copiedLink, setCopiedLink] = useState(false);

  const [emailInput, setEmailInput] = useState('');
  const [nameInput, setNameInput] = useState('');
  const [roleInput, setRoleInput] = useState<'creator' | 'viewer'>('creator');

  const loadAllowlist = useCallback(async () => {
    setLoading(true);
    try {
      const list = await fetchAllowedUsers();
      setEntries(list);
    } catch (err) {
      onError(err instanceof Error ? err.message : 'Could not load approved Google accounts.');
    } finally {
      setLoading(false);
    }
  }, [onError]);

  useEffect(() => {
    loadAllowlist();
  }, [loadAllowlist]);

  const handleAddAccount = async (e: React.FormEvent) => {
    e.preventDefault();
    const cleaned = emailInput.trim().toLowerCase();
    if (!cleaned) {
      onError('Enter the Google email address you want to authorize.');
      return;
    }
    if (cleaned === ADMIN_EMAIL) {
      onInfo(`${ADMIN_EMAIL} is already the permanent studio Admin.`);
      return;
    }

    setSaving(true);
    try {
      await upsertAllowedUserInFirestore(adminUid, {
        email: cleaned,
        displayName: nameInput.trim() || cleaned.split('@')[0],
        role: roleInput,
        active: true,
      });
      setEmailInput('');
      setNameInput('');
      setRoleInput('creator');
      await loadAllowlist();
      onInfo(`Authorized ${cleaned} to sign in to ToneCraft.`);
    } catch (err) {
      onError(err instanceof Error ? err.message : 'Could not add Google account.');
    } finally {
      setSaving(false);
    }
  };

  const handleToggleActive = async (entry: AllowedUserEntry) => {
    setBusyEmail(entry.email);
    try {
      await upsertAllowedUserInFirestore(adminUid, {
        email: entry.email,
        displayName: entry.displayName,
        role: entry.role,
        active: !entry.active,
      });
      await loadAllowlist();
      onInfo(
        entry.active
          ? `Paused access for ${entry.email}. Their next session and Firestore reads are blocked.`
          : `Re-activated access for ${entry.email}.`
      );
    } catch (err) {
      onError(err instanceof Error ? err.message : 'Could not update account status.');
    } finally {
      setBusyEmail(null);
    }
  };

  const confirmRevoke = async () => {
    if (!pendingRevokeEntry) return;
    const entry = pendingRevokeEntry;
    setBusyEmail(entry.email);
    try {
      await removeAllowedUserInFirestore(entry.email);
      await loadAllowlist();
      setPendingRevokeEntry(null);
      onInfo(`Revoked access for ${entry.email}.`);
    } catch (err) {
      onError(err instanceof Error ? err.message : 'Could not revoke account.');
    } finally {
      setBusyEmail(null);
    }
  };

  const shareUrl = typeof window !== 'undefined' ? window.location.origin : '';

  const handleCopyShareUrl = async () => {
    if (!shareUrl) return;
    try {
      await navigator.clipboard.writeText(shareUrl);
      setCopiedLink(true);
      window.setTimeout(() => setCopiedLink(false), 2000);
    } catch {
      onError('Could not copy link automatically. Copy the URL from your browser bar.');
    }
  };

  return (
    <div className="space-y-7">
      {/* Header */}
      <div className="flex flex-wrap items-end justify-between gap-4 border-b border-slate-200 pb-5">
        <div>
          <div className="inline-flex items-center gap-1.5 text-xs font-semibold text-[#2563EB] mb-1">
            <ShieldCheck className="w-4 h-4" />
            Admin Only · Invite-Only Security
          </div>
          <h1 className="text-2xl font-semibold text-slate-900 tracking-tight">
            Private Access &amp; Google Account Permissions
          </h1>
          <p className="text-sm text-slate-600 mt-1 max-w-2xl">
            Only your Admin account and the verified Google accounts approved below can enter
            ToneCraft or read/write Firestore data. Any other Google login is blocked automatically.
          </p>
        </div>

        <button
          type="button"
          disabled={loading}
          onClick={loadAllowlist}
          className="min-h-[44px] px-4 py-2 text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 disabled:opacity-50 rounded-xl transition-colors flex items-center gap-1.5 whitespace-nowrap"
        >
          <RefreshCw className={`w-4 h-4 ${loading ? 'animate-spin' : ''}`} />
          Refresh Allowlist
        </button>
      </div>

      {/* Private Link + Admin Identity Strip */}
      <div className="grid grid-cols-1 lg:grid-cols-12 gap-5">
        <div className="lg:col-span-5 bg-white border border-slate-200 rounded-xl p-5 space-y-3">
          <div className="flex items-center gap-2 text-xs font-semibold text-slate-900">
            <Lock className="w-4 h-4 text-emerald-600" />
            Permanent Studio Admin
          </div>
          <div className="p-3 rounded-lg bg-slate-50 border border-slate-200">
            <div className="text-xs font-semibold text-slate-900">{adminEmail}</div>
            <div className="text-[11px] text-slate-500 mt-0.5">
              Enforced in Firestore Security Rules (`isAdmin()`). Cannot be locked out.
            </div>
          </div>
          <div className="pt-1 space-y-1.5">
            <div className="text-xs font-medium text-slate-700">Private Studio Share Link</div>
            <div className="flex items-center gap-2">
              <input
                type="text"
                readOnly
                value={shareUrl}
                className="flex-1 min-w-0 min-h-[42px] px-3 py-2 text-xs font-mono bg-slate-50 border border-slate-200 rounded-xl text-slate-600"
              />
              <button
                type="button"
                onClick={handleCopyShareUrl}
                className="min-h-[42px] px-3.5 py-2 text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 rounded-xl transition-colors flex items-center gap-1.5 whitespace-nowrap shrink-0"
              >
                {copiedLink ? (
                  <>
                    <Check className="w-4 h-4 text-emerald-600" />
                    Copied
                  </>
                ) : (
                  <>
                    <Copy className="w-4 h-4" />
                    Copy Link
                  </>
                )}
              </button>
            </div>
          </div>
        </div>

        {/* Add Approved Google Account Form */}
        <form
          onSubmit={handleAddAccount}
          className="lg:col-span-7 bg-white border border-slate-200 rounded-xl p-5 space-y-4"
        >
          <div className="flex items-center gap-2 text-sm font-semibold text-slate-900">
            <MailPlus className="w-4 h-4 text-[#2563EB]" />
            Authorize a Google Account
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3.5">
            <div>
              <label className="block text-xs font-medium text-slate-700 mb-1">
                Google Email Address *
              </label>
              <input
                type="email"
                required
                value={emailInput}
                onChange={(e) => setEmailInput(e.target.value)}
                placeholder="collaborator@gmail.com"
                className="w-full min-h-[44px] px-3.5 py-2 text-base lg:text-xs bg-white border border-slate-300 rounded-xl focus:outline-none focus:border-[#2563EB]"
              />
            </div>
            <div>
              <label className="block text-xs font-medium text-slate-700 mb-1">
                Name / Label
              </label>
              <input
                type="text"
                value={nameInput}
                onChange={(e) => setNameInput(e.target.value)}
                placeholder="e.g., Video Editor"
                className="w-full min-h-[44px] px-3.5 py-2 text-base lg:text-xs bg-white border border-slate-300 rounded-xl focus:outline-none focus:border-[#2563EB]"
              />
            </div>
          </div>

          <div className="flex flex-wrap items-center justify-between gap-3 pt-1">
            <div className="flex items-center gap-2">
              <label className="text-xs font-medium text-slate-700">Access Role:</label>
              <select
                value={roleInput}
                onChange={(e) => setRoleInput(e.target.value as 'creator' | 'viewer')}
                className="min-h-[42px] px-3 py-2 text-base lg:text-xs bg-white border border-slate-300 rounded-xl focus:outline-none focus:border-[#2563EB]"
              >
                <option value="creator">Creator (Full Studio Access)</option>
                <option value="viewer">Viewer (Review &amp; Preview)</option>
              </select>
            </div>

            <button
              type="submit"
              disabled={saving}
              className="min-h-[44px] px-4 py-2 text-xs font-semibold text-white bg-[#2563EB] hover:bg-blue-700 disabled:opacity-50 rounded-xl transition-colors flex items-center gap-1.5 whitespace-nowrap"
            >
              <UserCheck className="w-4 h-4" />
              {saving ? 'Authorizing...' : 'Approve Google Account'}
            </button>
          </div>
        </form>
      </div>

      {/* Approved Accounts Table */}
      <div className="bg-white border border-slate-200 rounded-xl overflow-hidden">
        <div className="px-5 py-3.5 border-b border-slate-200 flex items-center justify-between">
          <h2 className="text-sm font-semibold text-slate-900">
            Approved Google Accounts ({entries.length})
          </h2>
          <span className="text-[11px] text-slate-500">
            Stored in Firestore `/allowedUsers` · Checked on login &amp; every database request
          </span>
        </div>

        {loading ? (
          <div className="p-8 text-center text-xs text-slate-500">
            Loading approved Google accounts...
          </div>
        ) : entries.length === 0 ? (
          <div className="p-8 text-center text-xs text-slate-500 space-y-1">
            <div className="font-medium text-slate-700">
              Private Mode — Only your Admin account ({adminEmail}) currently has access.
            </div>
            <div>Add a trusted Google email above whenever you want to share ToneCraft.</div>
          </div>
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-left border-collapse text-xs">
              <thead>
                <tr className="border-b border-slate-200 bg-slate-50/70 text-[11px] font-semibold text-slate-500">
                  <th className="py-2.5 px-4">Google Account</th>
                  <th className="py-2.5 px-4">Role</th>
                  <th className="py-2.5 px-4">Status</th>
                  <th className="py-2.5 px-4 text-right">Actions</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {entries.map((entry) => {
                  const busy = busyEmail === entry.email;
                  return (
                    <tr key={entry.email}>
                      <td className="py-3 px-4">
                        <div className="font-medium text-slate-900">{entry.email}</div>
                        {entry.displayName && (
                          <div className="text-[11px] text-slate-500">{entry.displayName}</div>
                        )}
                      </td>
                      <td className="py-3 px-4 capitalize text-slate-700">{entry.role}</td>
                      <td className="py-3 px-4">
                        <span
                          className={`inline-flex items-center gap-1 text-[11px] font-medium px-2 py-0.5 rounded-md ${
                            entry.active
                              ? 'bg-emerald-50 text-emerald-700 border border-emerald-200'
                              : 'bg-amber-50 text-amber-800 border border-amber-200'
                          }`}
                        >
                          {entry.active ? 'Active' : 'Paused'}
                        </span>
                      </td>
                      <td className="py-3 px-4 text-right">
                        <div className="inline-flex items-center gap-2">
                          <button
                            type="button"
                            disabled={busy}
                            onClick={() => handleToggleActive(entry)}
                            className="min-h-[40px] px-3 py-1.5 text-xs font-medium text-slate-700 bg-slate-100 hover:bg-slate-200 disabled:opacity-40 rounded-lg transition-colors inline-flex items-center gap-1.5"
                          >
                            {entry.active ? (
                              <>
                                <PauseCircle className="w-4 h-4" />
                                Pause
                              </>
                            ) : (
                              <>
                                <PlayCircle className="w-4 h-4" />
                                Resume
                              </>
                            )}
                          </button>
                          <button
                            type="button"
                            disabled={busy}
                            onClick={() => setPendingRevokeEntry(entry)}
                            className="min-h-[40px] px-3 py-1.5 text-xs font-medium text-red-700 bg-red-50 hover:bg-red-100 disabled:opacity-40 rounded-lg transition-colors inline-flex items-center gap-1.5"
                          >
                            <Trash2 className="w-4 h-4" />
                            Revoke
                          </button>
                        </div>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
      </div>

      <ConfirmDialog
        open={Boolean(pendingRevokeEntry)}
        title={`Revoke access for ${pendingRevokeEntry?.email || ''}?`}
        description="This Google account will immediately lose access to ToneCraft and all Firestore database operations. You can re-approve the email later if needed."
        confirmLabel="Revoke Access"
        busy={Boolean(pendingRevokeEntry && busyEmail === pendingRevokeEntry.email)}
        onConfirm={confirmRevoke}
        onCancel={() => setPendingRevokeEntry(null)}
      />
    </div>
  );
};
