import React, { useEffect, useState } from 'react';
import { Folder, Globe, ImagePlus, Save, Upload, X } from 'lucide-react';
import type { CharacterProfile } from '../types';
import { optimizeImageForUpload, parseJsonResponse } from '../lib/api';

interface EditCharacterModalProps {
  character: CharacterProfile | null;
  isProjectMode: boolean;
  activeProjectId?: string;
  activeProjectTitle?: string;
  onSaved: (updated: CharacterProfile) => Promise<void>;
  onClose: () => void;
  onError: (msg: string) => void;
}

export const EditCharacterModal: React.FC<EditCharacterModalProps> = ({
  character,
  isProjectMode,
  activeProjectId,
  activeProjectTitle = '',
  onSaved,
  onClose,
  onError,
}) => {
  const [name, setName] = useState('');
  const [role, setRole] = useState<CharacterProfile['role']>('Action Performer');
  const [styleDna, setStyleDna] = useState('');
  const [lipSyncStyle, setLipSyncStyle] = useState('');
  const [scope, setScope] = useState<'global' | 'project'>('global');
  const [keptImages, setKeptImages] = useState<string[]>([]);
  const [newFiles, setNewFiles] = useState<File[]>([]);
  const [newPreviewUrls, setNewPreviewUrls] = useState<string[]>([]);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    if (!character) return;
    setName(character.name || '');
    setRole(character.role || 'Action Performer');
    setStyleDna(character.styleDna || '');
    setLipSyncStyle(character.lipSyncStyle || '');
    setScope(character.projectId ? 'project' : 'global');
    setKeptImages(character.referenceImages || []);
    setNewFiles([]);
    setNewPreviewUrls([]);
  }, [character]);

  useEffect(() => {
    return () => {
      newPreviewUrls.forEach((url) => URL.revokeObjectURL(url));
    };
  }, [newPreviewUrls]);

  useEffect(() => {
    if (!character) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && !saving) {
        onClose();
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [character, saving, onClose]);

  if (!character) return null;

  const totalImages = keptImages.length + newFiles.length;
  const remainingSlots = Math.max(0, 4 - totalImages);

  const handleAddFiles = (fileList: FileList | null) => {
    if (!fileList || remainingSlots <= 0) return;
    const picked = Array.from(fileList).slice(0, remainingSlots);
    if (picked.length === 0) return;
    const previews = picked.map((f) => URL.createObjectURL(f));
    setNewFiles((prev) => [...prev, ...picked]);
    setNewPreviewUrls((prev) => [...prev, ...previews]);
  };

  const handleRemoveKeptImage = (idx: number) => {
    setKeptImages((prev) => prev.filter((_, i) => i !== idx));
  };

  const handleRemoveNewFile = (idx: number) => {
    setNewPreviewUrls((prev) => {
      const target = prev[idx];
      if (target) URL.revokeObjectURL(target);
      return prev.filter((_, i) => i !== idx);
    });
    setNewFiles((prev) => prev.filter((_, i) => i !== idx));
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    const trimmedName = name.trim();
    const trimmedDna = styleDna.trim();
    const trimmedLipSync = lipSyncStyle.trim();

    if (!trimmedName) {
      onError('Character name is required.');
      return;
    }
    if (keptImages.length === 0 && newFiles.length === 0 && !trimmedDna) {
      onError('Keep at least one reference image or provide a visual description.');
      return;
    }

    const nextProjectId: string | null = isProjectMode
      ? scope === 'project'
        ? character.projectId || activeProjectId || null
        : null
      : character.projectId ?? null;

    setSaving(true);
    try {
      let updatedChar: CharacterProfile;

      if (newFiles.length > 0) {
        const optimizedFiles = await Promise.all(
          newFiles.map((file) => optimizeImageForUpload(file))
        );
        const formData = new FormData();
        formData.append('name', trimmedName);
        formData.append('role', role);
        formData.append('styleDna', trimmedDna);
        formData.append('lipSyncStyle', trimmedLipSync);
        formData.append('projectId', nextProjectId ?? '');
        formData.append('referenceImages', JSON.stringify(keptImages));
        formData.append('source', character.source);
        formData.append('accentColor', character.accentColor);
        formData.append('createdAt', character.createdAt);
        optimizedFiles.forEach((f) => formData.append('images', f));

        const res = await fetch(`/api/characters/${encodeURIComponent(character.id)}`, {
          method: 'PATCH',
          headers: { Accept: 'application/json' },
          body: formData,
        });
        const data = await parseJsonResponse<{ character?: CharacterProfile }>(res);
        if (!data.character) {
          throw new Error('Server did not return the updated character.');
        }
        updatedChar = data.character;
      } else {
        updatedChar = {
          ...character,
          projectId: nextProjectId,
          name: trimmedName,
          role,
          styleDna:
            trimmedDna ||
            `Consistent storybook character ${trimmedName}, matching the reference image outfit, face proportions, and textures across all scenes.`,
          lipSyncStyle:
            trimmedLipSync ||
            'Expressive actions, playful gestures, and clear reactions responding to the rhyme.',
          referenceImages: keptImages.slice(0, 4),
        };

        // Keep local studio server cache synced (non-blocking if stateless server has fresh disk)
        const res = await fetch(`/api/characters/${encodeURIComponent(character.id)}`, {
          method: 'PATCH',
          headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
          body: JSON.stringify({
            name: updatedChar.name,
            role: updatedChar.role,
            styleDna: updatedChar.styleDna,
            lipSyncStyle: updatedChar.lipSyncStyle,
            projectId: updatedChar.projectId,
            referenceImages: updatedChar.referenceImages,
            source: updatedChar.source,
            accentColor: updatedChar.accentColor,
            usedInProjects: updatedChar.usedInProjects,
            createdAt: updatedChar.createdAt,
          }),
        });
        if (res.ok) {
          const data = await parseJsonResponse<{ character?: CharacterProfile }>(res);
          if (data.character) {
            updatedChar = data.character;
          }
        }
      }

      await onSaved(updatedChar);
      onClose();
    } catch (err) {
      onError(err instanceof Error ? err.message : 'Could not update character.');
    } finally {
      setSaving(false);
    }
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-slate-900/50 backdrop-blur-[1px]"
      role="dialog"
      aria-modal="true"
      aria-labelledby="edit-character-modal-title"
      onClick={() => {
        if (!saving) onClose();
      }}
    >
      <div
        className="w-full max-w-xl max-h-[90vh] bg-white border border-slate-200 rounded-2xl shadow-xl overflow-hidden flex flex-col"
        onClick={(e) => e.stopPropagation()}
      >
        {/* Header */}
        <div className="px-5 py-4 border-b border-slate-200 flex items-center justify-between gap-3 shrink-0">
          <div className="min-w-0">
            <h2
              id="edit-character-modal-title"
              className="text-base font-semibold text-slate-900 truncate"
            >
              Edit Character — {character.name}
            </h2>
            <p className="text-xs text-slate-500 mt-0.5">
              Update portrait references, cast role, visual DNA, or action &amp; performance notes.
            </p>
          </div>
          <button
            type="button"
            disabled={saving}
            onClick={onClose}
            className="min-h-[40px] min-w-[40px] flex items-center justify-center text-slate-400 hover:text-slate-700 hover:bg-slate-100 rounded-xl transition-colors shrink-0 disabled:opacity-40"
            aria-label="Close edit character dialog"
          >
            <X className="w-5 h-5" />
          </button>
        </div>

        {/* Scrollable Form Body */}
        <form id="edit-character-form" onSubmit={handleSubmit} className="overflow-y-auto p-5 space-y-4">
          {isProjectMode && activeProjectId && (
            <div className="space-y-1.5">
              <label className="block text-xs font-medium text-slate-700">Character Scope</label>
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-2">
                <button
                  type="button"
                  onClick={() => setScope('global')}
                  className={`min-h-[44px] px-3 py-2 rounded-xl border text-left transition-colors ${
                    scope === 'global'
                      ? 'border-[#2563EB] bg-blue-50/70 text-slate-900'
                      : 'border-slate-200 hover:bg-slate-50 text-slate-600'
                  }`}
                >
                  <div className="text-xs font-semibold flex items-center gap-1.5">
                    <Globe className="w-3.5 h-3.5 text-[#2563EB]" />
                    Global Vault
                  </div>
                  <div className="text-[11px] text-slate-500 mt-0.5">
                    Reusable across all projects
                  </div>
                </button>
                <button
                  type="button"
                  onClick={() => setScope('project')}
                  className={`min-h-[44px] px-3 py-2 rounded-xl border text-left transition-colors ${
                    scope === 'project'
                      ? 'border-[#2563EB] bg-blue-50/70 text-slate-900'
                      : 'border-slate-200 hover:bg-slate-50 text-slate-600'
                  }`}
                >
                  <div className="text-xs font-semibold flex items-center gap-1.5">
                    <Folder className="w-3.5 h-3.5 text-[#2563EB]" />
                    Project Only
                  </div>
                  <div className="text-[11px] text-slate-500 mt-0.5 truncate">
                    Only in &ldquo;{activeProjectTitle}&rdquo;
                  </div>
                </button>
              </div>
            </div>
          )}

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div>
              <label className="block text-xs font-medium text-slate-700 mb-1">
                Character Name
              </label>
              <input
                type="text"
                value={name}
                maxLength={120}
                onChange={(e) => setName(e.target.value)}
                placeholder="e.g., Sunny the Duckling"
                className="w-full min-h-[44px] px-3.5 py-2 text-base lg:text-sm bg-white border border-slate-300 rounded-xl focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
              />
            </div>

            <div>
              <label className="block text-xs font-medium text-slate-700 mb-1">Cast Role</label>
              <select
                value={role}
                onChange={(e) => setRole(e.target.value as CharacterProfile['role'])}
                className="w-full min-h-[44px] px-3.5 py-2 text-base lg:text-sm bg-white border border-slate-300 rounded-xl focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
              >
                <option value="Action Performer">Action Performer (Acts &amp; Responds)</option>
                <option value="Lead Character">Lead Character</option>
                <option value="Lead Singer">Lead Singer (Sings On-Camera)</option>
                <option value="Co-Star">Co-Star</option>
                <option value="Sidekick">Sidekick</option>
                <option value="Narrator">Narrator</option>
              </select>
            </div>
          </div>

          {/* Reference Images Manager */}
          <div className="space-y-2">
            <div className="flex items-center justify-between gap-2">
              <label className="block text-xs font-medium text-slate-700">
                Reference Images ({totalImages}/4)
              </label>
              <span className="text-[11px] text-slate-500">
                Remove or upload updated character sheets (0 credits)
              </span>
            </div>

            <div className="grid grid-cols-2 sm:grid-cols-4 gap-2.5">
              {keptImages.map((url, idx) => (
                <div
                  key={`${url}-${idx}`}
                  className="relative aspect-square rounded-xl overflow-hidden border border-slate-200 bg-slate-100 group"
                >
                  <img
                    src={url}
                    alt={`${name || 'Character'} reference ${idx + 1}`}
                    referrerPolicy="no-referrer"
                    className="w-full h-full object-cover"
                  />
                  <button
                    type="button"
                    onClick={() => handleRemoveKeptImage(idx)}
                    className="absolute top-1.5 right-1.5 h-8 w-8 rounded-lg bg-slate-900/75 hover:bg-red-600 text-white flex items-center justify-center transition-colors"
                    title="Remove reference image"
                    aria-label={`Remove reference image ${idx + 1}`}
                  >
                    <X className="w-4 h-4" />
                  </button>
                </div>
              ))}

              {newPreviewUrls.map((url, idx) => (
                <div
                  key={`new-${idx}`}
                  className="relative aspect-square rounded-xl overflow-hidden border-2 border-[#2563EB] bg-slate-100"
                >
                  <img
                    src={url}
                    alt={`New reference ${idx + 1}`}
                    className="w-full h-full object-cover"
                  />
                  <span className="absolute bottom-1.5 left-1.5 px-1.5 py-0.5 text-[10px] font-semibold bg-[#2563EB] text-white rounded">
                    New
                  </span>
                  <button
                    type="button"
                    onClick={() => handleRemoveNewFile(idx)}
                    className="absolute top-1.5 right-1.5 h-8 w-8 rounded-lg bg-slate-900/75 hover:bg-red-600 text-white flex items-center justify-center transition-colors"
                    title="Remove new upload"
                    aria-label={`Remove new upload ${idx + 1}`}
                  >
                    <X className="w-4 h-4" />
                  </button>
                </div>
              ))}

              {remainingSlots > 0 && (
                <label className="aspect-square rounded-xl border border-dashed border-slate-300 hover:border-[#2563EB] bg-slate-50/80 hover:bg-blue-50/40 flex flex-col items-center justify-center gap-1 cursor-pointer transition-colors text-center p-2">
                  <Upload className="w-4 h-4 text-slate-400" />
                  <span className="text-[11px] font-medium text-slate-600">Add Image</span>
                  <input
                    type="file"
                    accept="image/*"
                    multiple={remainingSlots > 1}
                    className="hidden"
                    onChange={(e) => {
                      handleAddFiles(e.target.files);
                      e.target.value = '';
                    }}
                  />
                </label>
              )}
            </div>
          </div>

          <div>
            <label className="block text-xs font-medium text-slate-700 mb-1">
              Visual Appearance &amp; Style DNA
            </label>
            <textarea
              rows={4}
              maxLength={2000}
              value={styleDna}
              onChange={(e) => setStyleDna(e.target.value)}
              placeholder="Describe exact outfit, colors, hair/fur, proportions, and animation art style so every scene keeps this character consistent..."
              className="w-full px-3.5 py-2.5 text-base lg:text-sm bg-white border border-slate-300 rounded-xl focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
            />
          </div>

          <div>
            <label className="block text-xs font-medium text-slate-700 mb-1">
              Action, Reaction &amp; Performance Notes
            </label>
            <textarea
              rows={2}
              maxLength={600}
              value={lipSyncStyle}
              onChange={(e) => setLipSyncStyle(e.target.value)}
              placeholder="e.g., Acts out the rhyme with playful gestures and cheerful reactions (or sings cleanly when assigned as singer)."
              className="w-full px-3.5 py-2.5 text-base lg:text-sm bg-white border border-slate-300 rounded-xl focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
            />
          </div>
        </form>

        {/* Footer Actions */}
        <div className="px-5 py-3.5 bg-slate-50 border-t border-slate-200 flex items-center justify-end gap-2.5 shrink-0">
          <button
            type="button"
            disabled={saving}
            onClick={onClose}
            className="min-h-[44px] px-4 py-2 text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-100 rounded-xl transition-colors disabled:opacity-50"
          >
            Cancel
          </button>
          <button
            type="submit"
            form="edit-character-form"
            disabled={saving}
            className="min-h-[44px] px-4 py-2 text-xs font-semibold text-white bg-[#2563EB] hover:bg-blue-700 rounded-xl transition-colors disabled:opacity-50 flex items-center gap-1.5"
          >
            {newFiles.length > 0 ? (
              <ImagePlus className="w-4 h-4" />
            ) : (
              <Save className="w-4 h-4" />
            )}
            {saving ? 'Saving Changes...' : 'Save Character Changes'}
          </button>
        </div>
      </div>
    </div>
  );
};
