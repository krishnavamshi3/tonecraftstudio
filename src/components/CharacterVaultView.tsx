import React, { useMemo, useState } from 'react';
import {
  Check,
  Download,
  Folder,
  Globe,
  ImagePlus,
  Sparkles,
  Trash2,
  Upload,
  UserCheck,
  Users,
  X,
} from 'lucide-react';
import type { CharacterProfile, StudioStatus } from '../types';
import { CREDIT_RATES } from '../lib/credits';
import { optimizeImageForUpload, parseJsonResponse } from '../lib/api';
import {
  exportCharacterVaultBackup,
  importCharacterVaultBackup,
} from '../lib/characterBackup';

interface CharacterVaultViewProps {
  characters: CharacterProfile[];
  activeCastIds: string[];
  activeProjectId: string;
  activeProjectTitle: string;
  studioStatus: StudioStatus | null;
  projectBudgetRemaining: number | null; // null = no budget cap on active project
  isCloudSignedIn?: boolean;
  onToggleCast: (characterId: string) => void;
  onCharactersChanged: () => Promise<void>;
  onCharacterSaved?: (character: CharacterProfile) => Promise<void>;
  onCharacterDeleted?: (characterId: string) => Promise<void>;
  onCharactersImported?: (characters: CharacterProfile[]) => Promise<void>;
  onInfo?: (msg: string) => void;
  onError: (msg: string) => void;
}

export const CharacterVaultView: React.FC<CharacterVaultViewProps> = ({
  characters,
  activeCastIds,
  activeProjectId,
  activeProjectTitle,
  studioStatus,
  projectBudgetRemaining,
  isCloudSignedIn = false,
  onToggleCast,
  onCharactersChanged,
  onCharacterSaved,
  onCharacterDeleted,
  onCharactersImported,
  onInfo,
  onError,
}) => {
  const [mode, setMode] = useState<'upload' | 'generate'>('upload');
  const [scopeFilter, setScopeFilter] = useState<'all' | 'global' | 'project'>('all');
  const [createScope, setCreateScope] = useState<'global' | 'project'>('global');
  const [exportingBackup, setExportingBackup] = useState(false);
  const [importingBackup, setImportingBackup] = useState(false);
  const [busyScopeId, setBusyScopeId] = useState<string | null>(null);

  // Upload Character Image + Written Description form
  const [name, setName] = useState('');
  const [role, setRole] = useState<CharacterProfile['role']>('Lead Singer');
  const [styleDna, setStyleDna] = useState('');
  const [lipSyncStyle, setLipSyncStyle] = useState(
    'Expressive cheerful singing mouth shapes aligned cleanly to nursery rhyme lyrics.'
  );
  const [selectedFiles, setSelectedFiles] = useState<File[]>([]);
  const [previewUrls, setPreviewUrls] = useState<string[]>([]);
  const [submitting, setSubmitting] = useState(false);

  // AI Character Designer form
  const [genName, setGenName] = useState('');
  const [genRole, setGenRole] = useState<CharacterProfile['role']>('Lead Singer');
  const [genPrompt, setGenPrompt] = useState('');
  const [genQuality, setGenQuality] = useState<'fast' | 'pro'>('fast');
  const [generating, setGenerating] = useState(false);

  const globalCharacters = useMemo(
    () => characters.filter((c) => !c.projectId),
    [characters]
  );
  const projectCharacters = useMemo(
    () => characters.filter((c) => c.projectId === activeProjectId),
    [characters, activeProjectId]
  );
  const visibleCharacters = useMemo(() => {
    if (scopeFilter === 'global') return globalCharacters;
    if (scopeFilter === 'project') return projectCharacters;
    // Show Global Vault + Current Project's dedicated characters
    return characters.filter((c) => !c.projectId || c.projectId === activeProjectId);
  }, [characters, globalCharacters, projectCharacters, scopeFilter, activeProjectId]);

  const handleFileChange = (files: FileList | null) => {
    if (!files) return;
    const arr = Array.from(files).slice(0, 3);
    setSelectedFiles(arr);
    const urls = arr.map((f) => URL.createObjectURL(f));
    setPreviewUrls(urls);
  };

  const handleRemovePreview = (index: number) => {
    setSelectedFiles((prev) => prev.filter((_, idx) => idx !== index));
    setPreviewUrls((prev) => prev.filter((_, idx) => idx !== index));
  };

  const handleUploadSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!name.trim()) {
      onError('Enter a character name before saving.');
      return;
    }
    if (selectedFiles.length === 0 && !styleDna.trim()) {
      onError('Upload a character image, write a character description, or provide both.');
      return;
    }

    const targetProjectId = createScope === 'project' ? activeProjectId : null;
    setSubmitting(true);
    try {
      let res: Response;
      if (selectedFiles.length > 0) {
        const optimizedFiles = await Promise.all(selectedFiles.map(optimizeImageForUpload));
        const formData = new FormData();
        formData.append('name', name.trim());
        formData.append('role', role);
        formData.append('styleDna', styleDna.trim());
        formData.append('lipSyncStyle', lipSyncStyle.trim());
        formData.append('source', 'uploaded');
        if (targetProjectId) formData.append('projectId', targetProjectId);
        optimizedFiles.forEach((f) => formData.append('images', f));

        res = await fetch('/api/characters', {
          method: 'POST',
          headers: { Accept: 'application/json' },
          body: formData,
        });
      } else {
        res = await fetch('/api/characters', {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            Accept: 'application/json',
          },
          body: JSON.stringify({
            name: name.trim(),
            role,
            styleDna: styleDna.trim(),
            lipSyncStyle: lipSyncStyle.trim(),
            source: 'uploaded',
            projectId: targetProjectId,
          }),
        });
      }

      const data = await parseJsonResponse<{ character?: CharacterProfile }>(res);

      setName('');
      setStyleDna('');
      setSelectedFiles([]);
      setPreviewUrls([]);
      if (data.character && onCharacterSaved) {
        await onCharacterSaved(data.character);
      }
      await onCharactersChanged();
      if (data.character?.id) {
        onToggleCast(data.character.id);
      }
      if (onInfo && data.character) {
        onInfo(
          targetProjectId
            ? `Saved "${data.character.name}" exclusively for "${activeProjectTitle}"${isCloudSignedIn ? ' and synced to Firestore' : ''}.`
            : `Saved "${data.character.name}" to your Global Character Vault${isCloudSignedIn ? ' and synced to Firestore' : ''}.`
        );
      }
    } catch (err) {
      onError(err instanceof Error ? err.message : 'Could not save character.');
    } finally {
      setSubmitting(false);
    }
  };

  const requiredAiCredits =
    genQuality === 'pro' ? CREDIT_RATES.characterGenPro : CREDIT_RATES.characterGenFast;
  const exceedsProjectBudget =
    createScope === 'project' &&
    projectBudgetRemaining !== null &&
    requiredAiCredits > projectBudgetRemaining;

  const handleAiGenerateSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (exceedsProjectBudget) {
      onError(
        `Project credit budget exceeded: AI character generation requires ${requiredAiCredits} credits, but "${activeProjectTitle}" has ${projectBudgetRemaining} credits remaining in its budget.`
      );
      return;
    }
    if (!genName.trim() || !genPrompt.trim()) {
      onError('Provide both a character name and a detailed visual description.');
      return;
    }
    const targetProjectId = createScope === 'project' ? activeProjectId : null;
    setGenerating(true);
    try {
      const res = await fetch('/api/characters/generate', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
        body: JSON.stringify({
          name: genName.trim(),
          role: genRole,
          prompt: genPrompt.trim(),
          quality: genQuality,
          projectId: targetProjectId,
          projectTitle: activeProjectTitle,
        }),
      });
      const data = await parseJsonResponse<{ character?: CharacterProfile }>(res);

      setGenName('');
      setGenPrompt('');
      if (data.character && onCharacterSaved) {
        await onCharacterSaved(data.character);
      }
      await onCharactersChanged();
      if (data.character?.id) {
        onToggleCast(data.character.id);
      }
    } catch (err) {
      onError(err instanceof Error ? err.message : 'Character generation failed.');
    } finally {
      setGenerating(false);
    }
  };

  const handleToggleCharacterScope = async (ch: CharacterProfile) => {
    const nextProjectId = ch.projectId ? null : activeProjectId;
    setBusyScopeId(ch.id);
    try {
      const res = await fetch(`/api/characters/${ch.id}`, {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
        body: JSON.stringify({ projectId: nextProjectId }),
      });
      let updated: CharacterProfile = { ...ch, projectId: nextProjectId };
      if (res.ok) {
        const data = await parseJsonResponse<{ character?: CharacterProfile }>(res);
        if (data.character) updated = data.character;
      }
      if (onCharacterSaved) {
        await onCharacterSaved(updated);
      }
      await onCharactersChanged();
      onInfo?.(
        nextProjectId
          ? `Moved "${ch.name}" to "${activeProjectTitle}" only.`
          : `Promoted "${ch.name}" to the Global Character Vault for reuse across all projects.`
      );
    } catch (err) {
      onError(err instanceof Error ? err.message : 'Could not update character scope.');
    } finally {
      setBusyScopeId(null);
    }
  };

  const handleDelete = async (charId: string) => {
    try {
      const res = await fetch(`/api/characters/${charId}`, { method: 'DELETE' });
      if (!res.ok) throw new Error('Failed to delete character.');
      if (onCharacterDeleted) {
        await onCharacterDeleted(charId);
      }
      await onCharactersChanged();
    } catch (err) {
      onError(err instanceof Error ? err.message : 'Delete failed.');
    }
  };

  const handleExportBackup = async () => {
    if (visibleCharacters.length === 0) {
      onError('Add at least one character before exporting a backup.');
      return;
    }
    setExportingBackup(true);
    try {
      await exportCharacterVaultBackup(visibleCharacters);
      onInfo?.(
        `Exported ${visibleCharacters.length} character${visibleCharacters.length === 1 ? '' : 's'} with embedded portraits to a portable JSON backup file.`
      );
    } catch (err) {
      onError(err instanceof Error ? err.message : 'Could not export Character Vault backup.');
    } finally {
      setExportingBackup(false);
    }
  };

  const handleImportBackup = async (file: File | null) => {
    if (!file) return;
    setImportingBackup(true);
    try {
      const restored = await importCharacterVaultBackup(file);
      if (restored.length > 0 && onCharactersImported) {
        await onCharactersImported(restored);
      }
      await onCharactersChanged();
      onInfo?.(
        isCloudSignedIn
          ? `Imported ${restored.length} character${restored.length === 1 ? '' : 's'} from backup and synced to Firestore.`
          : `Imported ${restored.length} character${restored.length === 1 ? '' : 's'} from backup.`
      );
    } catch (err) {
      onError(err instanceof Error ? err.message : 'Could not import Character Vault backup.');
    } finally {
      setImportingBackup(false);
    }
  };

  return (
    <div className="space-y-8">
      {/* Header summary + One-click Portable Backup */}
      <div className="flex flex-wrap items-end justify-between gap-4 border-b border-slate-200 pb-5">
        <div>
          <h1 className="text-2xl font-semibold text-slate-900 tracking-tight">
            Global &amp; Project Character Vault
          </h1>
          <p className="text-sm text-slate-600 mt-1 max-w-2xl">
            Keep reusable characters in the <strong>Global Vault</strong> for all ToneCraft videos,
            or create dedicated <strong>Project Characters</strong> exclusively for{' '}
            <span className="font-medium text-slate-800">{activeProjectTitle}</span>.
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2.5">
          <span className="text-xs text-slate-500 font-mono tabular-nums mr-1">
            {globalCharacters.length} global · {projectCharacters.length} project ·{' '}
            {activeCastIds.length} in cast
          </span>
          <button
            type="button"
            disabled={exportingBackup || visibleCharacters.length === 0}
            onClick={handleExportBackup}
            className="px-3 py-2 text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 disabled:opacity-40 rounded-lg transition-colors flex items-center gap-1.5 whitespace-nowrap"
          >
            <Download className="w-3.5 h-3.5" />
            {exportingBackup ? 'Exporting...' : 'Export Backup (.json)'}
          </button>
          <label
            className={`px-3 py-2 text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 rounded-lg transition-colors flex items-center gap-1.5 whitespace-nowrap cursor-pointer ${
              importingBackup ? 'opacity-50 pointer-events-none' : ''
            }`}
          >
            <Upload className="w-3.5 h-3.5" />
            {importingBackup ? 'Importing...' : 'Import Backup'}
            <input
              type="file"
              accept=".json,application/json"
              className="hidden"
              onChange={(e) => {
                const f = e.target.files?.[0] || null;
                e.currentTarget.value = '';
                handleImportBackup(f);
              }}
            />
          </label>
        </div>
      </div>

      {/* Add Character Workspace: 2-column split */}
      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6 items-start">
        {/* Left: Creation / Upload Form */}
        <div className="lg:col-span-5 bg-white border border-slate-200 rounded-xl p-5 space-y-4">
          {/* Save Scope Selector: Global Vault vs Current Project Only */}
          <div>
            <label className="block text-xs font-medium text-slate-700 mb-1.5">
              Save Character To
            </label>
            <div className="grid grid-cols-2 gap-2">
              <button
                type="button"
                onClick={() => setCreateScope('global')}
                className={`p-2.5 text-left rounded-lg border text-xs transition-colors flex items-start gap-2 ${
                  createScope === 'global'
                    ? 'border-[#2563EB] bg-blue-50/70 text-slate-900'
                    : 'border-slate-200 hover:bg-slate-50 text-slate-600'
                }`}
              >
                <Globe className="w-4 h-4 text-[#2563EB] shrink-0 mt-0.5" />
                <div className="min-w-0">
                  <div className="font-semibold">Global Vault</div>
                  <div className="text-[11px] text-slate-500">Shared across all projects</div>
                </div>
              </button>
              <button
                type="button"
                onClick={() => setCreateScope('project')}
                className={`p-2.5 text-left rounded-lg border text-xs transition-colors flex items-start gap-2 ${
                  createScope === 'project'
                    ? 'border-[#2563EB] bg-blue-50/70 text-slate-900'
                    : 'border-slate-200 hover:bg-slate-50 text-slate-600'
                }`}
              >
                <Folder className="w-4 h-4 text-amber-600 shrink-0 mt-0.5" />
                <div className="min-w-0">
                  <div className="font-semibold">This Project Only</div>
                  <div className="text-[11px] text-slate-500 truncate">{activeProjectTitle}</div>
                </div>
              </button>
            </div>
          </div>

          <div className="flex items-center gap-1 p-1 bg-slate-100 rounded-lg">
            <button
              type="button"
              onClick={() => setMode('upload')}
              className={`flex-1 px-3 py-2 text-xs font-medium rounded-md transition-colors whitespace-nowrap ${
                mode === 'upload'
                  ? 'bg-white text-slate-900 shadow-xs'
                  : 'text-slate-600 hover:text-slate-900'
              }`}
            >
              Upload Image &amp; Description (0 credits)
            </button>
            <button
              type="button"
              onClick={() => setMode('generate')}
              className={`flex-1 px-3 py-2 text-xs font-medium rounded-md transition-colors whitespace-nowrap ${
                mode === 'generate'
                  ? 'bg-white text-slate-900 shadow-xs'
                  : 'text-slate-600 hover:text-slate-900'
              }`}
            >
              Generate with AI ({requiredAiCredits} credits)
            </button>
          </div>

          {mode === 'upload' ? (
            <form onSubmit={handleUploadSubmit} className="space-y-4">
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <div>
                  <label className="block text-xs font-medium text-slate-700 mb-1">
                    Character Name
                  </label>
                  <input
                    type="text"
                    value={name}
                    onChange={(e) => setName(e.target.value)}
                    placeholder="e.g., Coco the Bunny"
                    className="w-full px-3 py-2 text-sm bg-white border border-slate-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                  />
                </div>
                <div>
                  <label className="block text-xs font-medium text-slate-700 mb-1">
                    Cast Role
                  </label>
                  <select
                    value={role}
                    onChange={(e) => setRole(e.target.value as CharacterProfile['role'])}
                    className="w-full px-3 py-2 text-sm bg-white border border-slate-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                  >
                    <option value="Lead Singer">Lead Singer</option>
                    <option value="Co-Star">Co-Star</option>
                    <option value="Sidekick">Sidekick</option>
                    <option value="Narrator">Narrator</option>
                  </select>
                </div>
              </div>

              <div>
                <label className="block text-xs font-medium text-slate-700 mb-1">
                  Character Reference Image (Upload PNG, JPG, or WebP — up to 3 images)
                </label>
                <label className="flex flex-col items-center justify-center border border-dashed border-slate-300 hover:border-[#2563EB] bg-slate-50/70 rounded-lg p-5 cursor-pointer transition-colors">
                  <Upload className="w-5 h-5 text-slate-400 mb-1.5" />
                  <span className="text-xs font-medium text-slate-700">
                    Click to upload character image(s)
                  </span>
                  <span className="text-[11px] text-slate-500 mt-0.5">
                    Optional if writing a description · 0 credits
                  </span>
                  <input
                    type="file"
                    accept="image/*"
                    multiple
                    className="hidden"
                    onChange={(e) => handleFileChange(e.target.files)}
                  />
                </label>

                {previewUrls.length > 0 && (
                  <div className="mt-3 flex items-center gap-2.5">
                    {previewUrls.map((url, idx) => (
                      <div key={url} className="relative">
                        <img
                          src={url}
                          alt={`Upload preview ${idx + 1}`}
                          className="w-16 h-16 rounded-lg object-cover border border-slate-200"
                        />
                        <button
                          type="button"
                          onClick={() => handleRemovePreview(idx)}
                          className="absolute -top-1.5 -right-1.5 w-5 h-5 rounded-full bg-slate-900 text-white flex items-center justify-center hover:bg-red-600 transition-colors"
                          aria-label="Remove image"
                        >
                          <X className="w-3 h-3" />
                        </button>
                      </div>
                    ))}
                  </div>
                )}
              </div>

              <div>
                <label className="block text-xs font-medium text-slate-700 mb-1">
                  Character Description (Appearance, outfit, colors, and style)
                </label>
                <textarea
                  rows={3}
                  value={styleDna}
                  onChange={(e) => setStyleDna(e.target.value)}
                  placeholder="Write a clear description of the character (age/species, hair or fur, outfit, colors, personality) so the AI keeps them consistent across every scene..."
                  className="w-full px-3 py-2 text-sm bg-white border border-slate-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                />
              </div>

              <div>
                <label className="block text-xs font-medium text-slate-700 mb-1">
                  Lip-Sync &amp; Singing Expression Notes
                </label>
                <input
                  type="text"
                  value={lipSyncStyle}
                  onChange={(e) => setLipSyncStyle(e.target.value)}
                  className="w-full px-3 py-2 text-sm bg-white border border-slate-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                />
              </div>

              <button
                type="submit"
                disabled={submitting}
                className="w-full px-4 py-2.5 text-sm font-medium text-white bg-[#2563EB] hover:bg-blue-700 disabled:opacity-50 rounded-lg transition-colors flex items-center justify-center gap-2"
              >
                <ImagePlus className="w-4 h-4" />
                {submitting
                  ? 'Saving Character...'
                  : createScope === 'project'
                    ? 'Save Character to This Project'
                    : 'Save Character to Global Vault'}
              </button>
            </form>
          ) : (
            <form onSubmit={handleAiGenerateSubmit} className="space-y-4">
              {!studioStatus?.geminiConfigured && (
                <div className="p-3 rounded-lg bg-amber-50 border border-amber-200 text-xs text-amber-900">
                  Live AI character image generation requires your GEMINI_API_KEY in .env or Settings
                  &gt; Secrets. You can upload a character image and description right now for 0
                  credits.
                </div>
              )}

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <div>
                  <label className="block text-xs font-medium text-slate-700 mb-1">
                    Character Name
                  </label>
                  <input
                    type="text"
                    value={genName}
                    onChange={(e) => setGenName(e.target.value)}
                    placeholder="e.g., Sunny the Duckling"
                    className="w-full px-3 py-2 text-sm bg-white border border-slate-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                  />
                </div>
                <div>
                  <label className="block text-xs font-medium text-slate-700 mb-1">
                    Cast Role
                  </label>
                  <select
                    value={genRole}
                    onChange={(e) => setGenRole(e.target.value as CharacterProfile['role'])}
                    className="w-full px-3 py-2 text-sm bg-white border border-slate-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                  >
                    <option value="Lead Singer">Lead Singer</option>
                    <option value="Co-Star">Co-Star</option>
                    <option value="Sidekick">Sidekick</option>
                    <option value="Narrator">Narrator</option>
                  </select>
                </div>
              </div>

              <div>
                <label className="block text-xs font-medium text-slate-700 mb-1">
                  Character Visual Prompt
                </label>
                <textarea
                  rows={3}
                  value={genPrompt}
                  onChange={(e) => setGenPrompt(e.target.value)}
                  placeholder="3D stop-motion felt baby duckling wearing a striped red raincoat and tiny yellow boots, expressive smiling eyes, soft studio lighting..."
                  className="w-full px-3 py-2 text-sm bg-white border border-slate-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                />
              </div>

              <div>
                <label className="block text-xs font-medium text-slate-700 mb-1.5">
                  Image Generation Quality
                </label>
                <div className="grid grid-cols-2 gap-2">
                  <button
                    type="button"
                    onClick={() => setGenQuality('fast')}
                    className={`p-2.5 text-left rounded-lg border text-xs transition-colors ${
                      genQuality === 'fast'
                        ? 'border-[#2563EB] bg-blue-50/70 text-slate-900'
                        : 'border-slate-200 hover:bg-slate-50 text-slate-600'
                    }`}
                  >
                    <div className="font-semibold">Standard Sheet</div>
                    <div className="font-mono tabular-nums text-[11px] text-slate-500 mt-0.5">
                      {CREDIT_RATES.characterGenFast} credits
                    </div>
                  </button>
                  <button
                    type="button"
                    onClick={() => setGenQuality('pro')}
                    className={`p-2.5 text-left rounded-lg border text-xs transition-colors ${
                      genQuality === 'pro'
                        ? 'border-[#2563EB] bg-blue-50/70 text-slate-900'
                        : 'border-slate-200 hover:bg-slate-50 text-slate-600'
                    }`}
                  >
                    <div className="font-semibold">Pro Reference 1K</div>
                    <div className="font-mono tabular-nums text-[11px] text-slate-500 mt-0.5">
                      {CREDIT_RATES.characterGenPro} credits
                    </div>
                  </button>
                </div>
              </div>

              {exceedsProjectBudget && (
                <div className="p-2.5 rounded-lg bg-red-50 border border-red-200 text-xs text-red-800">
                  This project&apos;s remaining credit budget ({projectBudgetRemaining} credits) is
                  less than required ({requiredAiCredits} credits). Raise the project credit budget
                  or upload an image for 0 credits.
                </div>
              )}

              <button
                type="submit"
                disabled={generating || exceedsProjectBudget}
                className="w-full px-4 py-2.5 text-sm font-medium text-white bg-[#0F172A] hover:bg-slate-800 disabled:opacity-50 rounded-lg transition-colors flex items-center justify-center gap-2"
              >
                <Sparkles className="w-4 h-4" />
                {generating
                  ? 'Generating Reference Sheet...'
                  : createScope === 'project'
                    ? 'Generate & Save to Project'
                    : 'Generate & Save to Global Vault'}
              </button>
            </form>
          )}
        </div>

        {/* Right: Saved Character Grid with Scope Tabs */}
        <div className="lg:col-span-7 space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <h2 className="text-base font-semibold text-slate-900 flex items-center gap-2">
              <Users className="w-4 h-4 text-slate-500" />
              Characters ({visibleCharacters.length})
            </h2>

            <div className="flex items-center gap-1 p-1 bg-slate-100 rounded-lg">
              {(
                [
                  { id: 'all', label: `All (${globalCharacters.length + projectCharacters.length})` },
                  { id: 'global', label: `Global Vault (${globalCharacters.length})` },
                  { id: 'project', label: `This Project (${projectCharacters.length})` },
                ] as const
              ).map((tab) => (
                <button
                  key={tab.id}
                  type="button"
                  onClick={() => setScopeFilter(tab.id)}
                  className={`px-2.5 py-1 text-xs font-medium rounded-md transition-colors whitespace-nowrap ${
                    scopeFilter === tab.id
                      ? 'bg-white text-slate-900 shadow-xs'
                      : 'text-slate-600 hover:text-slate-900'
                  }`}
                >
                  {tab.label}
                </button>
              ))}
            </div>
          </div>

          {visibleCharacters.length === 0 ? (
            <div className="bg-white border border-slate-200 rounded-xl p-10 text-center">
              <p className="text-sm font-medium text-slate-900">
                {scopeFilter === 'project'
                  ? `No project-only characters for "${activeProjectTitle}" yet`
                  : 'No characters saved yet'}
              </p>
              <p className="text-xs text-slate-500 mt-1">
                Upload a character image and description on the left to add them to your Global
                Vault or exclusively to this project.
              </p>
            </div>
          ) : (
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
              {visibleCharacters.map((ch) => {
                const isActive = activeCastIds.includes(ch.id);
                const isProjectOnly = Boolean(ch.projectId);
                const sourceLabel =
                  ch.source === 'uploaded' || ch.source === 'google_flow'
                    ? ch.referenceImages.length > 0
                      ? 'Uploaded Image'
                      : 'Written Description'
                    : ch.source === 'ai_generated'
                      ? 'AI Sheet'
                      : 'Starter Cast';

                return (
                  <div
                    key={ch.id}
                    className={`bg-white border rounded-xl overflow-hidden transition-colors ${
                      isActive ? 'border-[#2563EB]' : 'border-slate-200'
                    }`}
                  >
                    <div className="flex gap-3.5 p-4">
                      <div className="w-20 h-20 rounded-lg overflow-hidden bg-slate-100 border border-slate-200 shrink-0">
                        {ch.referenceImages[0] ? (
                          <img
                            src={ch.referenceImages[0]}
                            alt={ch.name}
                            referrerPolicy="no-referrer"
                            className="w-full h-full object-cover"
                          />
                        ) : (
                          <div className="w-full h-full flex items-center justify-center text-xs font-semibold text-slate-500">
                            {ch.name.slice(0, 2).toUpperCase()}
                          </div>
                        )}
                      </div>

                      <div className="min-w-0 flex-1">
                        <div className="flex items-start justify-between gap-2">
                          <div className="min-w-0">
                            <div className="flex items-center gap-1.5">
                              <h3 className="text-sm font-semibold text-slate-900 truncate">
                                {ch.name}
                              </h3>
                            </div>
                            <div className="text-xs text-slate-500 mt-0.5">
                              {ch.role} · {sourceLabel}
                            </div>
                          </div>
                          <button
                            type="button"
                            onClick={() => handleDelete(ch.id)}
                            className="p-1.5 text-slate-400 hover:text-red-600 rounded-md transition-colors"
                            aria-label={`Remove ${ch.name}`}
                            title="Delete character"
                          >
                            <Trash2 className="w-3.5 h-3.5" />
                          </button>
                        </div>

                        <p className="text-xs text-slate-600 mt-2 line-clamp-2 leading-relaxed">
                          {ch.styleDna}
                        </p>
                      </div>
                    </div>

                    <div className="px-4 py-2.5 border-t border-slate-100 bg-slate-50/70 flex items-center justify-between gap-2">
                      <button
                        type="button"
                        disabled={busyScopeId === ch.id}
                        onClick={() => handleToggleCharacterScope(ch)}
                        title={
                          isProjectOnly
                            ? 'Click to promote to Global Vault (reusable across all projects)'
                            : 'Click to scope strictly to the current project'
                        }
                        className={`inline-flex items-center gap-1 text-[11px] font-medium px-2 py-1 rounded-md border transition-colors ${
                          isProjectOnly
                            ? 'bg-amber-50 text-amber-800 border-amber-200 hover:bg-amber-100'
                            : 'bg-white text-slate-600 border-slate-200 hover:bg-slate-100'
                        }`}
                      >
                        {isProjectOnly ? (
                          <>
                            <Folder className="w-3 h-3" />
                            Project Only
                          </>
                        ) : (
                          <>
                            <Globe className="w-3 h-3 text-[#2563EB]" />
                            Global Vault
                          </>
                        )}
                      </button>

                      <button
                        type="button"
                        onClick={() => onToggleCast(ch.id)}
                        className={`px-3 py-1.5 text-xs font-medium rounded-md transition-colors flex items-center gap-1.5 whitespace-nowrap shrink-0 ${
                          isActive
                            ? 'bg-[#2563EB] text-white hover:bg-blue-700'
                            : 'bg-white border border-slate-300 text-slate-700 hover:bg-slate-50'
                        }`}
                      >
                        {isActive ? (
                          <>
                            <Check className="w-3.5 h-3.5" />
                            In Cast
                          </>
                        ) : (
                          <>
                            <UserCheck className="w-3.5 h-3.5" />
                            Add to Cast
                          </>
                        )}
                      </button>
                    </div>
                  </div>
                );
              })}
            </div>
          )}
        </div>
      </div>
    </div>
  );
};
