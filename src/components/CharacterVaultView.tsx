import React, { useMemo, useState } from 'react';
import {
  Check,
  Download,
  Folder,
  Globe,
  ImagePlus,
  Pencil,
  Sparkles,
  Trash2,
  Upload,
  UserCheck,
  Users,
  X,
} from 'lucide-react';
import type { CharacterProfile, ImageModelId, ImageResolution, StudioStatus } from '../types';
import {
  DEFAULT_IMAGE_MODEL,
  DEFAULT_IMAGE_SIZE,
  getImageModelCredits,
  getImageModelOption,
  IMAGE_MODELS,
} from '../lib/models';
import { optimizeImageForUpload, parseJsonResponse } from '../lib/api';
import {
  exportCharacterVaultBackup,
  importCharacterVaultBackup,
} from '../lib/characterBackup';
import { ConfirmDialog } from './ConfirmDialog';
import { EditCharacterModal } from './EditCharacterModal';

interface CharacterVaultViewProps {
  vaultMode: 'global' | 'project';
  characters: CharacterProfile[];
  activeCastIds?: string[];
  activeProjectId?: string;
  activeProjectTitle?: string;
  studioStatus: StudioStatus | null;
  projectBudgetRemaining?: number | null; // null = no budget cap on active project
  isCloudSignedIn?: boolean;
  selectedImageModel?: ImageModelId;
  selectedImageSize?: ImageResolution;
  onSelectImageModel?: (model: ImageModelId, size?: ImageResolution) => void;
  onSelectImageSize?: (size: ImageResolution) => void;
  onOpenModelsView?: () => void;
  onToggleCast?: (characterId: string) => void;
  onCharactersChanged: () => Promise<void>;
  onCharacterSaved?: (character: CharacterProfile) => Promise<void>;
  onCharacterDeleted?: (characterId: string) => Promise<void>;
  onCharactersImported?: (characters: CharacterProfile[]) => Promise<void>;
  onInfo?: (msg: string) => void;
  onError: (msg: string) => void;
}

export const CharacterVaultView: React.FC<CharacterVaultViewProps> = ({
  vaultMode,
  characters,
  activeCastIds = [],
  activeProjectId,
  activeProjectTitle = '',
  studioStatus,
  projectBudgetRemaining = null,
  isCloudSignedIn = false,
  selectedImageModel,
  selectedImageSize,
  onSelectImageModel,
  onSelectImageSize,
  onOpenModelsView,
  onToggleCast,
  onCharactersChanged,
  onCharacterSaved,
  onCharacterDeleted,
  onCharactersImported,
  onInfo,
  onError,
}) => {
  const isProjectMode = vaultMode === 'project' && Boolean(activeProjectId);

  const [mode, setMode] = useState<'upload' | 'generate'>('upload');
  const [scopeFilter, setScopeFilter] = useState<'all' | 'global' | 'project'>('all');
  const [createScope, setCreateScope] = useState<'global' | 'project'>(
    isProjectMode ? 'project' : 'global'
  );
  const [exportingBackup, setExportingBackup] = useState(false);
  const [importingBackup, setImportingBackup] = useState(false);
  const [busyScopeId, setBusyScopeId] = useState<string | null>(null);
  const [editingChar, setEditingChar] = useState<CharacterProfile | null>(null);
  const [pendingDeleteChar, setPendingDeleteChar] = useState<CharacterProfile | null>(null);
  const [deletingChar, setDeletingChar] = useState(false);

  // Upload Character Image + Written Description form
  const [name, setName] = useState('');
  const [role, setRole] = useState<CharacterProfile['role']>('Action Performer');
  const [styleDna, setStyleDna] = useState('');
  const [lipSyncStyle, setLipSyncStyle] = useState(
    'Expressive actions, playful gestures, and joyful reactions responding to the rhyme (or cheerful lip-sync when singing).'
  );
  const [selectedFiles, setSelectedFiles] = useState<File[]>([]);
  const [previewUrls, setPreviewUrls] = useState<string[]>([]);
  const [submitting, setSubmitting] = useState(false);

  // AI Character Designer form (synced with studio-wide model preference)
  const [genName, setGenName] = useState('');
  const [genRole, setGenRole] = useState<CharacterProfile['role']>('Action Performer');
  const [genPrompt, setGenPrompt] = useState('');
  const [localImageModel, setLocalImageModel] = useState<ImageModelId>(
    selectedImageModel || DEFAULT_IMAGE_MODEL
  );
  const [localImageSize, setLocalImageSize] = useState<ImageResolution>(
    selectedImageSize || DEFAULT_IMAGE_SIZE
  );
  const [generating, setGenerating] = useState(false);

  const activeImageModelId = selectedImageModel || localImageModel;
  const activeImageModelObj = getImageModelOption(activeImageModelId);
  const rawImageSize = selectedImageSize || localImageSize;
  const activeImageSize: ImageResolution = activeImageModelObj.resolutions.includes(rawImageSize)
    ? rawImageSize
    : activeImageModelObj.defaultResolution;

  const handleChooseImageModel = (nextModel: ImageModelId, nextSize?: ImageResolution) => {
    const opt = getImageModelOption(nextModel);
    const resolvedSize =
      nextSize && opt.resolutions.includes(nextSize)
        ? nextSize
        : opt.resolutions.includes(activeImageSize)
          ? activeImageSize
          : opt.defaultResolution;
    setLocalImageModel(nextModel);
    setLocalImageSize(resolvedSize);
    onSelectImageModel?.(nextModel, resolvedSize);
  };

  const handleChooseImageSize = (nextSize: ImageResolution) => {
    setLocalImageSize(nextSize);
    onSelectImageSize?.(nextSize);
  };

  const effectiveCreateScope: 'global' | 'project' = isProjectMode ? createScope : 'global';

  const globalCharacters = useMemo(
    () => characters.filter((c) => !c.projectId),
    [characters]
  );
  const projectCharacters = useMemo(
    () => (activeProjectId ? characters.filter((c) => c.projectId === activeProjectId) : []),
    [characters, activeProjectId]
  );
  const visibleCharacters = useMemo(() => {
    if (!isProjectMode) return globalCharacters;
    if (scopeFilter === 'global') return globalCharacters;
    if (scopeFilter === 'project') return projectCharacters;
    return characters.filter((c) => !c.projectId || c.projectId === activeProjectId);
  }, [isProjectMode, characters, globalCharacters, projectCharacters, scopeFilter, activeProjectId]);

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

    const targetProjectId =
      isProjectMode && effectiveCreateScope === 'project' && activeProjectId
        ? activeProjectId
        : null;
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
      if (isProjectMode && data.character?.id && onToggleCast) {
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

  const requiredAiCredits = getImageModelCredits(activeImageModelId, activeImageSize);
  const exceedsProjectBudget =
    isProjectMode &&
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
    const targetProjectId =
      isProjectMode && effectiveCreateScope === 'project' && activeProjectId
        ? activeProjectId
        : null;
    setGenerating(true);
    try {
      const res = await fetch('/api/characters/generate', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
        body: JSON.stringify({
          name: genName.trim(),
          role: genRole,
          prompt: genPrompt.trim(),
          imageModel: activeImageModelId,
          imageSize: activeImageSize,
          projectId: targetProjectId,
          projectTitle: isProjectMode ? activeProjectTitle : 'Global Character Vault',
        }),
      });
      const data = await parseJsonResponse<{ character?: CharacterProfile }>(res);

      setGenName('');
      setGenPrompt('');
      if (data.character && onCharacterSaved) {
        await onCharacterSaved(data.character);
      }
      await onCharactersChanged();
      if (isProjectMode && data.character?.id && onToggleCast) {
        onToggleCast(data.character.id);
      }
    } catch (err) {
      onError(err instanceof Error ? err.message : 'Character generation failed.');
    } finally {
      setGenerating(false);
    }
  };

  const handleToggleCharacterScope = async (ch: CharacterProfile) => {
    if (!isProjectMode || !activeProjectId) return;
    const nextProjectId = ch.projectId ? null : activeProjectId;
    setBusyScopeId(ch.id);
    try {
      const res = await fetch(`/api/characters/${encodeURIComponent(ch.id)}`, {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
        body: JSON.stringify({
          ...ch,
          projectId: nextProjectId,
        }),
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

  const confirmDeleteCharacter = async () => {
    if (!pendingDeleteChar) return;
    const target = pendingDeleteChar;
    setDeletingChar(true);
    try {
      // Delete from Firestore first (authoritative cloud store), then clean local server cache
      if (onCharacterDeleted) {
        await onCharacterDeleted(target.id);
      }
      await fetch(`/api/characters/${target.id}`, { method: 'DELETE' }).catch(() => undefined);
      await onCharactersChanged();
      setPendingDeleteChar(null);
      onInfo?.(`Permanently deleted character "${target.name}".`);
    } catch (err) {
      onError(err instanceof Error ? err.message : 'Delete failed.');
    } finally {
      setDeletingChar(false);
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
            {isProjectMode ? 'Project Character Vault' : 'Global Character Vault'}
          </h1>
          <p className="text-sm text-slate-600 mt-1 max-w-2xl">
            {isProjectMode ? (
              <>
                Create dedicated characters exclusively for{' '}
                <span className="font-medium text-slate-800">{activeProjectTitle}</span>, or add
                reusable characters from your Global Vault into this video&apos;s cast.
              </>
            ) : (
              <>
                Store reusable characters in the Global Vault so they can be cast across any
                ToneCraft video project.
              </>
            )}
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2.5">
          <span className="text-xs text-slate-500 font-mono tabular-nums mr-1">
            {isProjectMode
              ? `${projectCharacters.length} project · ${globalCharacters.length} global · ${activeCastIds.length} in cast`
              : `${globalCharacters.length} global character${globalCharacters.length === 1 ? '' : 's'}`}
          </span>
          <button
            type="button"
            disabled={exportingBackup || visibleCharacters.length === 0}
            onClick={handleExportBackup}
            className="min-h-[42px] px-3.5 py-2 text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 disabled:opacity-40 rounded-xl transition-colors flex items-center gap-1.5 whitespace-nowrap"
          >
            <Download className="w-4 h-4" />
            {exportingBackup ? 'Exporting...' : 'Export Backup'}
          </button>
          <label
            className={`min-h-[42px] px-3.5 py-2 text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 rounded-xl transition-colors flex items-center gap-1.5 whitespace-nowrap cursor-pointer ${
              importingBackup ? 'opacity-50 pointer-events-none' : ''
            }`}
          >
            <Upload className="w-4 h-4" />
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

      {/* Stacked Character Vault Layout: Saved Characters ABOVE, Save/Add Character Form BELOW */}
      <div className="space-y-8">
        {/* Top: Available Cast & Saved Character Grid */}
        <section className="space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <h2 className="text-base font-semibold text-slate-900 flex items-center gap-2">
              <Users className="w-4 h-4 text-slate-500" />
              {isProjectMode
                ? `Available Cast & Project Characters (${visibleCharacters.length})`
                : `Global Vault Characters (${visibleCharacters.length})`}
            </h2>

            {isProjectMode && (
              <div className="flex items-center gap-1 p-1 bg-slate-100 rounded-xl overflow-x-auto no-scrollbar max-w-full">
                {(
                  [
                    {
                      id: 'all',
                      label: `All (${globalCharacters.length + projectCharacters.length})`,
                    },
                    { id: 'project', label: `This Project (${projectCharacters.length})` },
                    { id: 'global', label: `Global Vault (${globalCharacters.length})` },
                  ] as const
                ).map((tab) => (
                  <button
                    key={tab.id}
                    type="button"
                    onClick={() => setScopeFilter(tab.id)}
                    className={`min-h-[38px] px-3 py-1.5 text-xs font-medium rounded-lg transition-colors whitespace-nowrap shrink-0 ${
                      scopeFilter === tab.id
                        ? 'bg-white text-slate-900 shadow-xs'
                        : 'text-slate-600 hover:text-slate-900'
                    }`}
                  >
                    {tab.label}
                  </button>
                ))}
              </div>
            )}
          </div>

          {visibleCharacters.length === 0 ? (
            <div className="bg-white border border-slate-200 rounded-xl p-10 text-center">
              <p className="text-sm font-medium text-slate-900">
                {isProjectMode && scopeFilter === 'project'
                  ? `No project-only characters for "${activeProjectTitle}" yet`
                  : 'No global characters saved yet'}
              </p>
              <p className="text-xs text-slate-500 mt-1">
                {isProjectMode
                  ? 'Upload or generate a character below to add them to this project or your Global Vault.'
                  : 'Upload or generate a character below to build your reusable Global Character Vault.'}
              </p>
            </div>
          ) : (
            <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-4">
              {visibleCharacters.map((ch) => {
                const isActive = isProjectMode && activeCastIds.includes(ch.id);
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
                    className={`bg-white border rounded-xl overflow-hidden transition-colors flex flex-col justify-between ${
                      isActive ? 'border-[#2563EB]' : 'border-slate-200'
                    }`}
                  >
                    <div className="flex gap-3.5 p-4">
                      <div className="w-20 h-20 rounded-xl overflow-hidden bg-slate-100 border border-slate-200 shrink-0">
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
                          <div className="flex items-center gap-0.5 -mr-2 -mt-1 shrink-0">
                            <button
                              type="button"
                              onClick={() => setEditingChar(ch)}
                              className="h-10 w-10 flex items-center justify-center text-slate-400 hover:text-[#2563EB] hover:bg-blue-50 rounded-xl transition-colors"
                              aria-label={`Edit ${ch.name}`}
                              title="Edit character"
                            >
                              <Pencil className="w-4 h-4" />
                            </button>
                            <button
                              type="button"
                              onClick={() => setPendingDeleteChar(ch)}
                              className="h-10 w-10 flex items-center justify-center text-slate-400 hover:text-red-600 hover:bg-red-50 rounded-xl transition-colors"
                              aria-label={`Remove ${ch.name}`}
                              title="Delete character"
                            >
                              <Trash2 className="w-4 h-4" />
                            </button>
                          </div>
                        </div>

                        <p className="text-xs text-slate-600 mt-2 line-clamp-2 leading-relaxed">
                          {ch.styleDna}
                        </p>
                      </div>
                    </div>

                    <div className="px-4 py-2.5 border-t border-slate-100 bg-slate-50/70 flex flex-wrap items-center justify-between gap-2">
                      {isProjectMode ? (
                        <>
                          <button
                            type="button"
                            disabled={busyScopeId === ch.id}
                            onClick={() => handleToggleCharacterScope(ch)}
                            title={
                              isProjectOnly
                                ? 'Tap to promote to Global Vault (reusable across all projects)'
                                : 'Tap to scope strictly to this project'
                            }
                            className={`min-h-[38px] inline-flex items-center gap-1.5 text-xs font-medium px-3 py-1.5 rounded-lg border transition-colors ${
                              isProjectOnly
                                ? 'bg-amber-50 text-amber-800 border-amber-200 hover:bg-amber-100'
                                : 'bg-white text-slate-600 border-slate-200 hover:bg-slate-100'
                            }`}
                          >
                            {isProjectOnly ? (
                              <>
                                <Folder className="w-3.5 h-3.5" />
                                Project Only
                              </>
                            ) : (
                              <>
                                <Globe className="w-3.5 h-3.5 text-[#2563EB]" />
                                Global Vault
                              </>
                            )}
                          </button>

                          {onToggleCast && (
                            <button
                              type="button"
                              onClick={() => onToggleCast(ch.id)}
                              className={`min-h-[38px] px-3.5 py-1.5 text-xs font-medium rounded-lg transition-colors flex items-center gap-1.5 whitespace-nowrap shrink-0 ${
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
                          )}
                        </>
                      ) : (
                        <>
                          <span className="inline-flex items-center gap-1 text-[11px] font-medium text-slate-600">
                            <Globe className="w-3 h-3 text-[#2563EB]" />
                            Global Vault · Reusable in all projects
                          </span>
                          <span className="text-[11px] text-slate-400 font-mono tabular-nums">
                            {ch.referenceImages.length > 0
                              ? `${ch.referenceImages.length} ref${ch.referenceImages.length === 1 ? '' : 's'}`
                              : 'Text DNA'}
                          </span>
                        </>
                      )}
                    </div>
                  </div>
                );
              })}
            </div>
          )}
        </section>

        {/* Bottom: Save Character To / Creation & Upload Form */}
        <section className="bg-white border border-slate-200 rounded-xl p-5 sm:p-6 space-y-5">
          <div className="flex flex-wrap items-center justify-between gap-3 border-b border-slate-100 pb-4">
            <div>
              <h2 className="text-base font-semibold text-slate-900">
                {isProjectMode ? 'Add or Save Character' : 'Add Character to Global Vault'}
              </h2>
              <p className="text-xs text-slate-500 mt-0.5">
                Upload reference photos (0 credits) or generate a character sheet using any Gemini
                image model.
              </p>
            </div>

            <div className="grid grid-cols-2 gap-1 p-1 bg-slate-100 rounded-xl w-full sm:w-auto sm:min-w-[320px]">
              <button
                type="button"
                onClick={() => setMode('upload')}
                className={`min-h-[40px] px-3 py-2 text-xs font-medium rounded-lg transition-colors truncate ${
                  mode === 'upload'
                    ? 'bg-white text-slate-900 shadow-xs'
                    : 'text-slate-600 hover:text-slate-900'
                }`}
              >
                Upload &amp; Describe (0 cr)
              </button>
              <button
                type="button"
                onClick={() => setMode('generate')}
                className={`min-h-[40px] px-3 py-2 text-xs font-medium rounded-lg transition-colors truncate ${
                  mode === 'generate'
                    ? 'bg-white text-slate-900 shadow-xs'
                    : 'text-slate-600 hover:text-slate-900'
                }`}
              >
                Generate AI ({requiredAiCredits} cr)
              </button>
            </div>
          </div>

          {/* Save Scope Selector — ONLY shown inside a specific project */}
          {isProjectMode && (
            <div>
              <label className="block text-xs font-medium text-slate-700 mb-1.5">
                Save Character To
              </label>
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5 max-w-2xl">
                <button
                  type="button"
                  onClick={() => setCreateScope('project')}
                  className={`p-3 text-left rounded-xl border text-xs transition-colors flex items-start gap-2.5 ${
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
                <button
                  type="button"
                  onClick={() => setCreateScope('global')}
                  className={`p-3 text-left rounded-xl border text-xs transition-colors flex items-start gap-2.5 ${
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
              </div>
            </div>
          )}

          {mode === 'upload' ? (
            <form onSubmit={handleUploadSubmit} className="space-y-4">
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
                <div>
                  <label className="block text-xs font-medium text-slate-700 mb-1">
                    Character Name
                  </label>
                  <input
                    type="text"
                    value={name}
                    onChange={(e) => setName(e.target.value)}
                    placeholder="e.g., Coco the Bunny"
                    className="w-full min-h-[44px] px-3.5 py-2 text-base lg:text-sm bg-white border border-slate-300 rounded-xl focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                  />
                </div>
                <div>
                  <label className="block text-xs font-medium text-slate-700 mb-1">
                    Cast Role
                  </label>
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

              <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
                <div>
                  <label className="block text-xs font-medium text-slate-700 mb-1">
                    Character Reference Image (PNG, JPG, or WebP — up to 3 images)
                  </label>
                  <label className="flex flex-col items-center justify-center border border-dashed border-slate-300 hover:border-[#2563EB] bg-slate-50/70 rounded-xl p-6 cursor-pointer transition-colors text-center">
                    <Upload className="w-5 h-5 text-slate-400 mb-1.5" />
                    <span className="text-xs font-medium text-slate-700">
                      Tap to upload character image(s)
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
                    <div className="mt-3 flex items-center gap-3">
                      {previewUrls.map((url, idx) => (
                        <div key={url} className="relative">
                          <img
                            src={url}
                            alt={`Upload preview ${idx + 1}`}
                            className="w-16 h-16 rounded-xl object-cover border border-slate-200"
                          />
                          <button
                            type="button"
                            onClick={() => handleRemovePreview(idx)}
                            className="absolute -top-2 -right-2 w-7 h-7 rounded-full bg-slate-900 text-white flex items-center justify-center hover:bg-red-600 transition-colors"
                            aria-label="Remove image"
                          >
                            <X className="w-3.5 h-3.5" />
                          </button>
                        </div>
                      ))}
                    </div>
                  )}
                </div>

                <div className="space-y-4">
                  <div>
                    <label className="block text-xs font-medium text-slate-700 mb-1">
                      Character Description (Appearance, outfit, colors, and style)
                    </label>
                    <textarea
                      rows={3}
                      value={styleDna}
                      onChange={(e) => setStyleDna(e.target.value)}
                      placeholder="Write a clear description of the character (age/species, hair or fur, outfit, colors, personality) so the AI keeps them consistent across every scene..."
                      className="w-full px-3.5 py-2.5 text-base lg:text-sm bg-white border border-slate-300 rounded-xl focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                    />
                  </div>

                  <div>
                    <label className="block text-xs font-medium text-slate-700 mb-1">
                      Action, Reaction &amp; Expression Notes
                    </label>
                    <input
                      type="text"
                      value={lipSyncStyle}
                      onChange={(e) => setLipSyncStyle(e.target.value)}
                      placeholder="e.g., Bounces, waves, mimes actions from the rhyme, reacts with bright expressions."
                      className="w-full min-h-[44px] px-3.5 py-2 text-base lg:text-sm bg-white border border-slate-300 rounded-xl focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                    />
                  </div>
                </div>
              </div>

              <div className="flex justify-end">
                <button
                  type="submit"
                  disabled={submitting}
                  className="w-full sm:w-auto sm:min-w-[260px] min-h-[48px] px-6 py-3 text-sm font-semibold text-white bg-[#2563EB] hover:bg-blue-700 disabled:opacity-50 rounded-xl transition-colors flex items-center justify-center gap-2"
                >
                  <ImagePlus className="w-4 h-4" />
                  {submitting
                    ? 'Saving Character...'
                    : effectiveCreateScope === 'project'
                      ? 'Save Character to This Project'
                      : 'Save Character to Global Vault'}
                </button>
              </div>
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

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
                <div>
                  <label className="block text-xs font-medium text-slate-700 mb-1">
                    Character Name
                  </label>
                  <input
                    type="text"
                    value={genName}
                    onChange={(e) => setGenName(e.target.value)}
                    placeholder="e.g., Sunny the Duckling"
                    className="w-full min-h-[44px] px-3.5 py-2 text-base lg:text-sm bg-white border border-slate-300 rounded-xl focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                  />
                </div>
                <div>
                  <label className="block text-xs font-medium text-slate-700 mb-1">
                    Cast Role
                  </label>
                  <select
                    value={genRole}
                    onChange={(e) => setGenRole(e.target.value as CharacterProfile['role'])}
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

              <div>
                <label className="block text-xs font-medium text-slate-700 mb-1">
                  Character Visual Prompt
                </label>
                <textarea
                  rows={3}
                  value={genPrompt}
                  onChange={(e) => setGenPrompt(e.target.value)}
                  placeholder="3D stop-motion felt baby duckling wearing a striped red raincoat and tiny yellow boots, expressive smiling eyes, soft studio lighting..."
                  className="w-full px-3.5 py-2.5 text-base lg:text-sm bg-white border border-slate-300 rounded-xl focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                />
              </div>

              <div className="space-y-2.5">
                <div className="flex items-center justify-between gap-2">
                  <label className="block text-xs font-medium text-slate-700">
                    Image Generation Model &amp; Capabilities
                  </label>
                  {onOpenModelsView && (
                    <button
                      type="button"
                      onClick={onOpenModelsView}
                      className="text-[11px] font-medium text-[#2563EB] hover:text-blue-700 whitespace-nowrap"
                    >
                      Compare all models →
                    </button>
                  )}
                </div>

                <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
                  {IMAGE_MODELS.map((opt) => {
                    const isPicked = activeImageModelId === opt.id;
                    const optSize: ImageResolution =
                      isPicked && opt.resolutions.includes(activeImageSize)
                        ? activeImageSize
                        : opt.defaultResolution;
                    const optCredits = getImageModelCredits(opt.id, optSize);

                    return (
                      <div
                        key={opt.id}
                        role="button"
                        tabIndex={0}
                        onClick={() => handleChooseImageModel(opt.id)}
                        onKeyDown={(e) => {
                          if (e.key === 'Enter' || e.key === ' ') {
                            e.preventDefault();
                            handleChooseImageModel(opt.id);
                          }
                        }}
                        className={`p-3.5 rounded-xl border text-left transition-colors cursor-pointer flex flex-col justify-between ${
                          isPicked
                            ? 'border-[#2563EB] bg-blue-50/70 text-slate-900'
                            : 'border-slate-200 hover:bg-slate-50 text-slate-700'
                        }`}
                      >
                        <div>
                          <div className="flex items-start justify-between gap-2">
                            <div className="min-w-0">
                              <div className="text-xs font-semibold text-slate-900">
                                {opt.name}{' '}
                                <span className="font-normal text-slate-500">· {opt.tierLabel}</span>
                              </div>
                              <div className="text-[11px] font-mono text-slate-500 mt-0.5 truncate">
                                {opt.id}
                              </div>
                            </div>
                            <span className="font-mono tabular-nums text-xs font-semibold text-slate-900 shrink-0">
                              {optCredits} cr
                            </span>
                          </div>
                          <div className="text-[11px] text-slate-600 mt-1.5 leading-snug">
                            {opt.capabilities[0]} · {opt.resolutions.join('/')}
                            {opt.supportsTransparentCutouts ? ' · Cutouts' : ''}
                            {opt.supportsImageSearch
                              ? ' · Web + Image Search'
                              : opt.supportsWebSearch
                                ? ' · Web Search'
                                : ''}
                          </div>
                        </div>

                        {isPicked && opt.resolutions.length > 1 && (
                          <div
                            className="mt-2.5 pt-2 border-t border-blue-200/70 flex flex-wrap items-center gap-1.5"
                            onClick={(e) => e.stopPropagation()}
                          >
                            <span className="text-[11px] text-slate-600 mr-1">Size:</span>
                            {opt.resolutions.map((sz) => (
                              <button
                                key={sz}
                                type="button"
                                onClick={() => handleChooseImageSize(sz)}
                                className={`min-h-[34px] px-2.5 py-1 text-[11px] font-mono font-semibold rounded-lg border transition-colors ${
                                  activeImageSize === sz
                                    ? 'bg-[#0F172A] text-white border-[#0F172A]'
                                    : 'bg-white text-slate-700 border-slate-200 hover:bg-slate-50'
                                }`}
                              >
                                {sz} ({opt.creditsBySize[sz]} cr)
                              </button>
                            ))}
                          </div>
                        )}
                      </div>
                    );
                  })}
                </div>
              </div>

              {exceedsProjectBudget && (
                <div className="p-3 rounded-xl bg-red-50 border border-red-200 text-xs text-red-800">
                  This project&apos;s remaining credit budget ({projectBudgetRemaining} credits) is
                  less than required ({requiredAiCredits} credits). Raise the project credit budget
                  or upload an image for 0 credits.
                </div>
              )}

              <div className="flex justify-end">
                <button
                  type="submit"
                  disabled={generating || exceedsProjectBudget}
                  className="w-full sm:w-auto sm:min-w-[260px] min-h-[48px] px-6 py-3 text-sm font-semibold text-white bg-[#0F172A] hover:bg-slate-800 disabled:opacity-50 rounded-xl transition-colors flex items-center justify-center gap-2"
                >
                  <Sparkles className="w-4 h-4" />
                  {generating
                    ? 'Generating Reference Sheet...'
                    : effectiveCreateScope === 'project'
                      ? 'Generate & Save to Project'
                      : 'Generate & Save to Global Vault'}
                </button>
              </div>
            </form>
          )}
        </section>
      </div>
      <EditCharacterModal
        character={editingChar}
        isProjectMode={isProjectMode}
        activeProjectId={activeProjectId}
        activeProjectTitle={activeProjectTitle}
        onSaved={async (updated) => {
          if (onCharacterSaved) {
            await onCharacterSaved(updated);
          }
          await onCharactersChanged();
          onInfo?.(
            `Updated character "${updated.name}"${isCloudSignedIn ? ' and synced to Firestore' : ''}.`
          );
        }}
        onClose={() => setEditingChar(null)}
        onError={onError}
      />
      <ConfirmDialog
        open={Boolean(pendingDeleteChar)}
        title={`Delete character "${pendingDeleteChar?.name || ''}"?`}
        description={
          pendingDeleteChar?.projectId
            ? `This will permanently remove "${pendingDeleteChar.name}" and its reference data from this project and Firebase Firestore. This action cannot be undone.`
            : `This will permanently remove "${pendingDeleteChar?.name || ''}" from your Global Character Vault and Firebase Firestore. Projects referencing this character will lose its portrait and DNA. This action cannot be undone.`
        }
        confirmLabel="Delete Character"
        busy={deletingChar}
        onConfirm={confirmDeleteCharacter}
        onCancel={() => setPendingDeleteChar(null)}
      />
    </div>
  );
};
