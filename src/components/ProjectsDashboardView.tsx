import React, { useMemo, useState } from 'react';
import type { User } from 'firebase/auth';
import {
  ArrowRight,
  Check,
  CheckCircle2,
  Clock,
  Cloud,
  Film,
  FolderPlus,
  HardDrive,
  Pencil,
  RefreshCw,
  Search,
  ShieldCheck,
  Trash2,
  Users,
  X,
} from 'lucide-react';
import type { CharacterProfile, CreditLedgerEntry, StudioProject } from '../types';
import { formatTimecode } from '../lib/credits';

interface ProjectsDashboardViewProps {
  user: User;
  isAdmin: boolean;
  projects: StudioProject[];
  cloudProjectIds: Set<string>;
  activeProjectId: string | null;
  characters: CharacterProfile[];
  ledger: CreditLedgerEntry[];
  cloudLoading: boolean;
  loadingProjectId: string | null;
  onOpenProject: (project: StudioProject) => void;
  onCreateProject: () => void;
  onRenameProject: (project: StudioProject, newTitle: string) => Promise<void>;
  onDeleteProject: (e: React.MouseEvent, project: StudioProject) => void;
  onRefreshCloud: () => void;
  onSyncProjectToCloud: (project: StudioProject) => void;
  onOpenGlobalCharacters: () => void;
  onOpenAdmin?: () => void;
}

function formatDateShort(iso: string): string {
  if (!iso) return 'Just now';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return 'Recently';
  return d.toLocaleDateString(undefined, {
    month: 'short',
    day: 'numeric',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  });
}

export const ProjectsDashboardView: React.FC<ProjectsDashboardViewProps> = ({
  user,
  isAdmin,
  projects,
  cloudProjectIds,
  activeProjectId,
  characters,
  ledger,
  cloudLoading,
  loadingProjectId,
  onOpenProject,
  onCreateProject,
  onRenameProject,
  onDeleteProject,
  onRefreshCloud,
  onSyncProjectToCloud,
  onOpenGlobalCharacters,
  onOpenAdmin,
}) => {
  const [searchQuery, setSearchQuery] = useState('');
  const [renamingId, setRenamingId] = useState<string | null>(null);
  const [renameDraft, setRenameDraft] = useState('');
  const [savingRename, setSavingRename] = useState(false);

  const startRename = (e: React.MouseEvent, target: StudioProject) => {
    e.stopPropagation();
    setRenamingId(target.id);
    setRenameDraft(target.title);
  };

  const cancelRename = () => {
    setRenamingId(null);
    setRenameDraft('');
  };

  const commitRename = async (target: StudioProject) => {
    const clean = renameDraft.trim();
    if (!clean || clean === target.title) {
      cancelRename();
      return;
    }
    setSavingRename(true);
    try {
      await onRenameProject(target, clean);
      cancelRename();
    } finally {
      setSavingRename(false);
    }
  };

  const charById = useMemo(() => {
    const map = new Map<string, CharacterProfile>();
    characters.forEach((c) => map.set(c.id, c));
    return map;
  }, [characters]);

  const filteredProjects = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    if (!q) return projects;
    return projects.filter(
      (p) =>
        p.title.toLowerCase().includes(q) ||
        p.concept.toLowerCase().includes(q) ||
        p.visualStyle.toLowerCase().includes(q)
    );
  }, [projects, searchQuery]);

  const cloudProjectsCount = useMemo(
    () => projects.filter((p) => cloudProjectIds.has(p.id)).length,
    [projects, cloudProjectIds]
  );

  const globalCharCount = useMemo(
    () => characters.filter((c) => !c.projectId).length,
    [characters]
  );

  const projectSpecificCharCount = characters.length - globalCharCount;

  const totalSpentCredits = useMemo(
    () => ledger.reduce((sum, entry) => sum + entry.credits, 0),
    [ledger]
  );

  const spentByProject = useMemo(() => {
    const map = new Map<string, number>();
    ledger.forEach((entry) => {
      map.set(entry.projectId, (map.get(entry.projectId) || 0) + entry.credits);
    });
    return map;
  }, [ledger]);

  return (
    <div className="space-y-7">
      {/* Workspace Header */}
      <div className="flex flex-col lg:flex-row lg:items-end justify-between gap-4 border-b border-slate-200 pb-5">
        <div>
          <div className="flex flex-wrap items-center gap-2 text-xs text-slate-500 mb-1">
            <span className="inline-flex items-center gap-1 font-medium text-emerald-700">
              <Cloud className="w-3.5 h-3.5" />
              Firestore Synced
            </span>
            {isAdmin && (
              <>
                <span aria-hidden="true">·</span>
                <span className="inline-flex items-center gap-1 font-semibold text-[#2563EB]">
                  <ShieldCheck className="w-3.5 h-3.5" />
                  Studio Admin
                </span>
              </>
            )}
          </div>
          <h1 className="text-2xl sm:text-3xl font-semibold text-slate-900 tracking-tight">
            Welcome back, {user.displayName?.split(' ')[0] || 'Creator'}
          </h1>
          <p className="text-sm text-slate-600 mt-1 max-w-2xl">
            Manage your ToneCraft projects in Firebase Firestore, configure per-project credit
            budgets, and assign global or project-specific characters.
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2.5 shrink-0">
          {isAdmin && onOpenAdmin && (
            <button
              type="button"
              onClick={onOpenAdmin}
              className="min-h-[44px] px-3.5 py-2 text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 rounded-xl transition-colors flex items-center gap-1.5 whitespace-nowrap"
            >
              <ShieldCheck className="w-4 h-4 text-[#2563EB]" />
              Manage Access
            </button>
          )}
          <button
            type="button"
            disabled={cloudLoading}
            onClick={onRefreshCloud}
            className="min-h-[44px] px-3.5 py-2 text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 disabled:opacity-50 rounded-xl transition-colors flex items-center gap-1.5 whitespace-nowrap"
          >
            <RefreshCw className={`w-4 h-4 ${cloudLoading ? 'animate-spin' : ''}`} />
            {cloudLoading ? 'Syncing...' : 'Refresh Firestore'}
          </button>
          <button
            type="button"
            onClick={onCreateProject}
            className="min-h-[44px] px-4 py-2 text-xs font-semibold text-white bg-[#2563EB] hover:bg-blue-700 rounded-xl transition-colors flex items-center gap-1.5 whitespace-nowrap"
          >
            <FolderPlus className="w-4 h-4" />
            New Video Project
          </button>
        </div>
      </div>

      {/* Workspace KPI Row (3 clean studio metrics — no global available credits) */}
      <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
        <div className="bg-white border border-slate-200 rounded-xl p-4">
          <div className="text-xs text-slate-500 flex items-center gap-1.5">
            <Cloud className="w-3.5 h-3.5 text-[#2563EB]" />
            Firestore Projects
          </div>
          <div className="text-2xl font-semibold text-slate-900 font-mono tabular-nums mt-1">
            {cloudProjectsCount}
          </div>
          <div className="text-xs text-slate-500 mt-0.5">
            {projects.length} total project{projects.length === 1 ? '' : 's'} in workspace
          </div>
        </div>

        <button
          type="button"
          onClick={onOpenGlobalCharacters}
          className="bg-white border border-slate-200 hover:border-slate-300 rounded-xl p-4 text-left transition-colors"
        >
          <div className="text-xs text-slate-500 flex items-center gap-1.5">
            <Users className="w-3.5 h-3.5 text-[#2563EB]" />
            Global Character Vault
          </div>
          <div className="text-2xl font-semibold text-slate-900 font-mono tabular-nums mt-1">
            {globalCharCount} global
          </div>
          <div className="text-xs text-[#2563EB] mt-0.5">
            {projectSpecificCharCount > 0
              ? `${projectSpecificCharCount} project-only · Open Global Vault →`
              : 'Manage reusable characters →'}
          </div>
        </button>

        <div className="bg-white border border-slate-200 rounded-xl p-4">
          <div className="text-xs text-slate-500 flex items-center gap-1.5">
            <Film className="w-3.5 h-3.5 text-slate-500" />
            Total Logged AI Spend
          </div>
          <div className="text-2xl font-semibold text-slate-900 font-mono tabular-nums mt-1">
            {totalSpentCredits} credits
          </div>
          <div className="text-xs text-slate-500 mt-0.5">
            Across {ledger.length} completed job{ledger.length === 1 ? '' : 's'} · Set budgets inside each project
          </div>
        </div>
      </div>

      {/* Projects Section Header & Search */}
      <div className="space-y-4">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div>
            <h2 className="text-base font-semibold text-slate-900">Your Studio Projects</h2>
            <p className="text-xs text-slate-500 mt-0.5">
              Click any project to edit its audio, cast, credit budget limit, scenes, and exports.
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-2.5 w-full sm:w-auto">
            <div className="relative flex-1 sm:flex-initial">
              <Search className="w-4 h-4 text-slate-400 absolute left-3 top-1/2 -translate-y-1/2" />
              <input
                type="text"
                value={searchQuery}
                onChange={(e) => setSearchQuery(e.target.value)}
                placeholder="Search projects..."
                className="w-full sm:w-64 min-h-[42px] pl-9 pr-3 py-2 text-base lg:text-xs bg-white border border-slate-300 rounded-xl focus:outline-none focus:border-[#2563EB]"
              />
            </div>
          </div>
        </div>

        {/* Projects Grid */}
        {filteredProjects.length === 0 ? (
          <div className="bg-white border border-dashed border-slate-300 rounded-2xl p-10 text-center space-y-3">
            <div className="w-11 h-11 rounded-xl bg-slate-100 text-slate-500 flex items-center justify-center mx-auto">
              <Film className="w-5 h-5" />
            </div>
            <div className="space-y-1">
              <h3 className="text-sm font-semibold text-slate-900">
                {searchQuery.trim()
                  ? 'No projects match your search'
                  : 'No projects saved in Firebase Firestore yet'}
              </h3>
              <p className="text-xs text-slate-500 max-w-md mx-auto">
                {searchQuery.trim()
                  ? 'Try clearing your search filter or start a new nursery rhyme video project.'
                  : 'Create your first nursery rhyme project to upload audio, manage cast, edit timelines, and set per-project credit budgets.'}
              </p>
            </div>
            <div className="flex items-center justify-center gap-2.5 pt-2">
              <button
                type="button"
                onClick={onCreateProject}
                className="px-4 py-2 text-xs font-semibold text-white bg-[#2563EB] hover:bg-blue-700 rounded-lg transition-colors flex items-center gap-1.5"
              >
                <FolderPlus className="w-3.5 h-3.5" />
                Create New Project
              </button>
            </div>
          </div>
        ) : (
          <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-4 sm:gap-5">
            {filteredProjects.map((p) => {
              const isInCloud = cloudProjectIds.has(p.id);
              const isActive = p.id === activeProjectId;
              const isLoadingThis = loadingProjectId === p.id;
              const sceneCount = p.scenes.length || p.sceneCount || 0;
              const hasRendered16 = Boolean(p.outputs?.long16x9?.url);
              const hasRendered9 = Boolean(p.outputs?.short9x16?.url);
              const spent = spentByProject.get(p.id) || 0;
              const budgetLabel =
                p.creditBudget && p.creditBudget > 0 ? `${p.creditBudget} credits` : 'No cap';
              const castProfiles = (p.castCharacterIds || [])
                .map((id) => charById.get(id))
                .filter((c): c is CharacterProfile => Boolean(c));

              return (
                <div
                  key={p.id}
                  className={`bg-white border rounded-xl p-5 flex flex-col justify-between gap-4 transition-colors ${
                    isActive
                      ? 'border-[#2563EB] ring-1 ring-[#2563EB]/20'
                      : 'border-slate-200 hover:border-slate-300'
                  }`}
                >
                  <div className="space-y-3">
                    {/* Top Meta Row */}
                    <div className="flex items-center justify-between gap-2">
                      <span
                        className={`inline-flex items-center gap-1.5 text-xs font-medium ${
                          isInCloud ? 'text-emerald-700' : 'text-amber-700'
                        }`}
                      >
                        {isInCloud ? (
                          <>
                            <Cloud className="w-3.5 h-3.5" />
                            Firestore Cloud
                          </>
                        ) : (
                          <>
                            <HardDrive className="w-3.5 h-3.5" />
                            Local Draft
                          </>
                        )}
                      </span>

                      <div className="flex items-center gap-0.5 -mr-2">
                        {isActive && (
                          <span className="text-xs font-semibold text-[#2563EB] mr-1">
                            Active
                          </span>
                        )}
                        <button
                          type="button"
                          onClick={(e) => startRename(e, p)}
                          className="h-10 w-10 flex items-center justify-center text-slate-400 hover:text-[#2563EB] hover:bg-blue-50 rounded-xl transition-colors"
                          title={`Rename ${p.title}`}
                          aria-label={`Rename ${p.title}`}
                        >
                          <Pencil className="w-4 h-4" />
                        </button>
                        <button
                          type="button"
                          onClick={(e) => onDeleteProject(e, p)}
                          className="h-10 w-10 flex items-center justify-center text-slate-400 hover:text-red-600 hover:bg-red-50 rounded-xl transition-colors"
                          title={`Delete ${p.title}`}
                          aria-label={`Delete ${p.title}`}
                        >
                          <Trash2 className="w-4 h-4" />
                        </button>
                      </div>
                    </div>

                    {/* Title & Concept */}
                    <div>
                      {renamingId === p.id ? (
                        <form
                          onSubmit={(e) => {
                            e.preventDefault();
                            void commitRename(p);
                          }}
                          className="flex items-center gap-1.5"
                        >
                          <input
                            type="text"
                            autoFocus
                            maxLength={200}
                            value={renameDraft}
                            disabled={savingRename}
                            onChange={(e) => setRenameDraft(e.target.value)}
                            onKeyDown={(e) => {
                              if (e.key === 'Escape') cancelRename();
                            }}
                            placeholder="Project name"
                            className="flex-1 min-w-0 min-h-[40px] px-3 py-1.5 text-sm font-semibold text-slate-900 bg-white border border-[#2563EB] rounded-lg focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20"
                          />
                          <button
                            type="submit"
                            disabled={savingRename || !renameDraft.trim()}
                            className="h-10 w-10 flex items-center justify-center bg-[#2563EB] hover:bg-blue-700 disabled:opacity-40 text-white rounded-lg transition-colors shrink-0"
                            title="Save project name"
                            aria-label="Save project name"
                          >
                            <Check className="w-4 h-4" />
                          </button>
                          <button
                            type="button"
                            disabled={savingRename}
                            onClick={cancelRename}
                            className="h-10 w-10 flex items-center justify-center bg-slate-100 hover:bg-slate-200 text-slate-600 rounded-lg transition-colors shrink-0"
                            title="Cancel rename"
                            aria-label="Cancel rename"
                          >
                            <X className="w-4 h-4" />
                          </button>
                        </form>
                      ) : (
                        <h3 className="text-sm font-semibold text-slate-900 line-clamp-1">
                          {p.title}
                        </h3>
                      )}
                      <p className="text-xs text-slate-500 mt-1 line-clamp-2 leading-relaxed">
                        {p.concept || 'No concept description added yet.'}
                      </p>
                    </div>

                    {/* Stats Strip */}
                    <div className="grid grid-cols-3 gap-2 pt-2 border-t border-slate-100 text-[11px] text-slate-600 font-mono tabular-nums">
                      <div>
                        <span className="text-slate-400 block font-sans text-[10px]">Audio</span>
                        {p.audio ? formatTimecode(p.audio.durationSec) : 'None'}
                      </div>
                      <div>
                        <span className="text-slate-400 block font-sans text-[10px]">Scenes</span>
                        {sceneCount}
                      </div>
                      <div>
                        <span className="text-slate-400 block font-sans text-[10px]">Budget</span>
                        {budgetLabel}
                      </div>
                    </div>

                    {/* Cast Avatars & Export Badges */}
                    <div className="flex items-center justify-between gap-2 pt-1">
                      <div className="flex items-center -space-x-1.5">
                        {castProfiles.slice(0, 4).map((ch) =>
                          ch.referenceImages[0] ? (
                            <img
                              key={ch.id}
                              src={ch.referenceImages[0]}
                              alt={ch.name}
                              title={ch.name}
                              referrerPolicy="no-referrer"
                              className="w-6 h-6 rounded-full object-cover border-2 border-white"
                            />
                          ) : (
                            <span
                              key={ch.id}
                              title={ch.name}
                              className="w-6 h-6 rounded-full bg-slate-200 border-2 border-white text-[9px] font-bold text-slate-700 flex items-center justify-center"
                            >
                              {ch.name.slice(0, 2).toUpperCase()}
                            </span>
                          )
                        )}
                        {castProfiles.length === 0 && (
                          <span className="text-[11px] text-slate-400">No cast selected</span>
                        )}
                      </div>

                      <div className="flex items-center gap-1.5 text-[11px]">
                        {spent > 0 && (
                          <span className="font-mono tabular-nums text-slate-500">
                            {spent} used
                          </span>
                        )}
                        {hasRendered16 && (
                          <span className="inline-flex items-center gap-0.5 text-emerald-700 font-medium">
                            <CheckCircle2 className="w-3 h-3" />
                            16:9
                          </span>
                        )}
                        {hasRendered9 && (
                          <span className="inline-flex items-center gap-0.5 text-amber-700 font-medium">
                            <CheckCircle2 className="w-3 h-3" />
                            9:16
                          </span>
                        )}
                      </div>
                    </div>
                  </div>

                  {/* Card Footer Actions */}
                  <div className="pt-3 border-t border-slate-100 flex items-center justify-between gap-2">
                    <span className="text-[11px] text-slate-400 flex items-center gap-1 truncate">
                      <Clock className="w-3 h-3 shrink-0" />
                      {formatDateShort(p.updatedAt)}
                    </span>

                    <div className="flex items-center gap-2 shrink-0">
                      {!isInCloud && (
                        <button
                          type="button"
                          onClick={() => onSyncProjectToCloud(p)}
                          className="min-h-[42px] px-3 py-2 text-xs font-medium text-slate-700 bg-slate-100 hover:bg-slate-200 rounded-xl transition-colors whitespace-nowrap"
                        >
                          Save to Cloud
                        </button>
                      )}
                      <button
                        type="button"
                        disabled={isLoadingThis}
                        onClick={() => onOpenProject(p)}
                        className="min-h-[42px] px-4 py-2 text-xs font-semibold text-white bg-[#0F172A] hover:bg-slate-800 disabled:opacity-50 rounded-xl transition-colors flex items-center gap-1.5 whitespace-nowrap"
                      >
                        {isLoadingThis ? 'Opening...' : 'Open'}
                        <ArrowRight className="w-3.5 h-3.5" />
                      </button>
                    </div>
                  </div>
                </div>
              );
            })}
          </div>
        )}
      </div>
    </div>
  );
};
