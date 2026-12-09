import React, { useEffect, useMemo, useRef, useState } from 'react';
import {
  GripVertical,
  Pause,
  Play,
  RotateCcw,
  Scissors,
  SplitSquareHorizontal,
  Volume2,
} from 'lucide-react';
import type { AudioAsset, CharacterProfile, ScenePlan } from '../types';
import { formatTimecode } from '../lib/credits';
import { MIN_SCENE_SEC, rippleAdjustSceneEnd } from '../lib/timelineSync';

interface AudioWaveformTimelineProps {
  audio: AudioAsset;
  scenes: ScenePlan[];
  characters: CharacterProfile[];
  activeSceneId: string | null;
  onSelectScene: (sceneId: string) => void;
  onReplaceScenes: (nextScenes: ScenePlan[]) => void;
  onRenameScene: (sceneId: string, title: string) => void;
  seekTrigger?: { timeSec: number; nonce: number } | null;
}

export const AudioWaveformTimeline: React.FC<AudioWaveformTimelineProps> = ({
  audio,
  scenes,
  characters,
  activeSceneId,
  onSelectScene,
  onReplaceScenes,
  onRenameScene,
  seekTrigger,
}) => {
  const audioRef = useRef<HTMLAudioElement | null>(null);
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const trackRef = useRef<HTMLDivElement | null>(null);

  const [peaks, setPeaks] = useState<number[]>([]);
  const [isPlaying, setIsPlaying] = useState(false);
  const [currentTime, setCurrentTime] = useState(0);
  const [duration, setDuration] = useState(audio.durationSec || 32);

  // Live drag-resize state (smooth 60fps local preview before committing on pointerup)
  const [draftScenes, setDraftScenes] = useState<ScenePlan[] | null>(null);
  const [draggingBoundaryIdx, setDraggingBoundaryIdx] = useState<number | null>(null);
  const [hoveredBoundaryIdx, setHoveredBoundaryIdx] = useState<number | null>(null);

  // Drag-and-drop scene reorder state
  const [draggedSceneIdx, setDraggedSceneIdx] = useState<number | null>(null);
  const [dropTargetIdx, setDropTargetIdx] = useState<number | null>(null);

  const displayScenes = draftScenes || scenes;
  const totalTimelineSec = useMemo(() => {
    const lastEnd = displayScenes.length > 0 ? displayScenes[displayScenes.length - 1].endSec : 0;
    return Math.max(duration, lastEnd, 1);
  }, [displayScenes, duration]);

  // Decode real audio peaks with Web Audio API
  useEffect(() => {
    let cancelled = false;
    async function decodeWaveform() {
      try {
        const res = await fetch(audio.url);
        const arrayBuffer = await res.arrayBuffer();
        const AudioCtx =
          window.AudioContext ||
          (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext;
        const ctx = new AudioCtx();
        const decoded = await ctx.decodeAudioData(arrayBuffer.slice(0));
        if (cancelled) {
          await ctx.close();
          return;
        }
        setDuration(decoded.duration || audio.durationSec);
        const channel = decoded.getChannelData(0);
        const bars = 150;
        const step = Math.max(1, Math.floor(channel.length / bars));
        const computed: number[] = [];
        for (let i = 0; i < bars; i++) {
          let maxVal = 0;
          const start = i * step;
          const end = Math.min(channel.length, start + step);
          for (let j = start; j < end; j += 4) {
            const amp = Math.abs(channel[j]);
            if (amp > maxVal) maxVal = amp;
          }
          computed.push(Math.max(0.08, Math.min(1, maxVal)));
        }
        setPeaks(computed);
        await ctx.close();
      } catch {
        const fallback = Array.from(
          { length: 130 },
          (_, i) => 0.25 + (Math.sin(i * 0.45) + 1) * 0.3
        );
        if (!cancelled) setPeaks(fallback);
      }
    }
    decodeWaveform();
    return () => {
      cancelled = true;
    };
  }, [audio.url, audio.durationSec]);

  // Respond to external seek triggers (clicking a scene play button)
  useEffect(() => {
    if (!seekTrigger || !audioRef.current) return;
    audioRef.current.currentTime = Math.max(0, Math.min(duration, seekTrigger.timeSec));
    setCurrentTime(seekTrigger.timeSec);
    audioRef.current.play().catch(() => {});
  }, [seekTrigger, duration]);

  // Pointer drag listener for resizing scene boundaries directly on the waveform/timeline
  useEffect(() => {
    if (draggingBoundaryIdx === null) return;

    const handlePointerMove = (e: PointerEvent) => {
      const container = trackRef.current;
      if (!container) return;
      const rect = container.getBoundingClientRect();
      const ratio = Math.max(0, Math.min(1, (e.clientX - rect.left) / rect.width));
      const rawSec = Math.round(ratio * totalTimelineSec);

      setDraftScenes((prev) => {
        const base = prev || scenes;
        if (draggingBoundaryIdx < 0 || draggingBoundaryIdx >= base.length - 1) return base;
        return rippleAdjustSceneEnd(base, draggingBoundaryIdx, rawSec, totalTimelineSec, characters);
      });
    };

    const handlePointerUp = () => {
      setDraftScenes((latest) => {
        if (latest) {
          onReplaceScenes(latest);
        }
        return null;
      });
      setDraggingBoundaryIdx(null);
    };

    window.addEventListener('pointermove', handlePointerMove);
    window.addEventListener('pointerup', handlePointerUp);
    document.body.style.cursor = 'col-resize';
    document.body.style.userSelect = 'none';

    return () => {
      window.removeEventListener('pointermove', handlePointerMove);
      window.removeEventListener('pointerup', handlePointerUp);
      document.body.style.cursor = '';
      document.body.style.userSelect = '';
    };
  }, [draggingBoundaryIdx, scenes, totalTimelineSec, characters, onReplaceScenes]);

  // Draw waveform + scene regions + playhead
  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext('2d');
    if (!ctx) return;

    const dpr = window.devicePixelRatio || 1;
    const width = canvas.clientWidth || 900;
    const height = canvas.clientHeight || 104;
    canvas.width = width * dpr;
    canvas.height = height * dpr;
    ctx.scale(dpr, dpr);

    ctx.clearRect(0, 0, width, height);

    const safeDur = Math.max(1, totalTimelineSec);

    // Draw scene bands
    displayScenes.forEach((sc, idx) => {
      const x1 = (sc.startSec / safeDur) * width;
      const x2 = (sc.endSec / safeDur) * width;
      const isSelected = sc.id === activeSceneId;

      ctx.fillStyle = isSelected
        ? 'rgba(37, 99, 235, 0.11)'
        : sc.includeInShort
          ? 'rgba(217, 119, 6, 0.07)'
          : idx % 2 === 0
            ? 'rgba(241, 245, 249, 0.6)'
            : 'rgba(255, 255, 255, 0.4)';
      ctx.fillRect(x1, 0, Math.max(1, x2 - x1), height);

      // Vertical scene divider
      if (idx > 0) {
        const isBoundaryActive =
          draggingBoundaryIdx === idx - 1 || hoveredBoundaryIdx === idx - 1;
        ctx.strokeStyle = isBoundaryActive ? '#2563EB' : '#CBD5E1';
        ctx.lineWidth = isBoundaryActive ? 2 : 1;
        ctx.beginPath();
        ctx.moveTo(x1, 0);
        ctx.lineTo(x1, height);
        ctx.stroke();
      }

      // Top highlight accent bar for 9:16 Shorts selected segments
      if (sc.includeInShort) {
        ctx.fillStyle = '#D97706';
        ctx.fillRect(x1 + 1, 0, Math.max(2, x2 - x1 - 2), 3);
      }
    });

    // Draw waveform bars (offset slightly below top scene label strip)
    const count = peaks.length || 130;
    const barW = width / count;
    const progressX = (currentTime / safeDur) * width;
    const waveTop = 24;
    const waveHeight = height - waveTop - 10;

    for (let i = 0; i < count; i++) {
      const amp = peaks[i] ?? 0.3;
      const x = i * barW;
      const barH = Math.max(5, amp * waveHeight);
      const y = waveTop + (waveHeight - barH) / 2;
      ctx.fillStyle = x <= progressX ? '#2563EB' : '#94A3B8';
      ctx.fillRect(x + 1, y, Math.max(2, barW - 2), barH);
    }

    // Draw playhead
    ctx.strokeStyle = '#0F172A';
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.moveTo(progressX, 0);
    ctx.lineTo(progressX, height);
    ctx.stroke();
  }, [
    peaks,
    displayScenes,
    activeSceneId,
    currentTime,
    totalTimelineSec,
    draggingBoundaryIdx,
    hoveredBoundaryIdx,
  ]);

  const togglePlay = () => {
    const el = audioRef.current;
    if (!el) return;
    if (el.paused) {
      el.play().catch(() => {});
    } else {
      el.pause();
    }
  };

  const resetAudio = () => {
    const el = audioRef.current;
    if (!el) return;
    el.currentTime = 0;
    setCurrentTime(0);
  };

  const handleCanvasClick = (e: React.MouseEvent<HTMLCanvasElement>) => {
    if (draggingBoundaryIdx !== null) return;
    const rect = e.currentTarget.getBoundingClientRect();
    const ratio = Math.max(0, Math.min(1, (e.clientX - rect.left) / rect.width));
    const targetSec = ratio * totalTimelineSec;
    if (audioRef.current) {
      audioRef.current.currentTime = Math.min(duration, targetSec);
    }
    setCurrentTime(targetSec);
    const matching = displayScenes.find((s) => targetSec >= s.startSec && targetSec < s.endSec);
    if (matching) onSelectScene(matching.id);
  };

  // Split current scene right at the playhead (e.g. scrub to 00:05 -> Split into Opening Music & Hook)
  const splitTargetScene = useMemo(() => {
    const cutSec = Math.round(currentTime);
    return displayScenes.find(
      (sc) => cutSec >= sc.startSec + MIN_SCENE_SEC && cutSec <= sc.endSec - MIN_SCENE_SEC
    );
  }, [displayScenes, currentTime]);

  const handleSplitAtPlayhead = () => {
    if (!splitTargetScene) return;
    const cutSec = Math.round(currentTime);
    const idx = scenes.findIndex((s) => s.id === splitTargetScene.id);
    if (idx === -1) return;

    const firstHalf: ScenePlan = {
      ...splitTargetScene,
      endSec: cutSec,
      durationSec: cutSec - splitTargetScene.startSec,
    };
    const secondHalf: ScenePlan = {
      ...splitTargetScene,
      id: `scene_${Date.now().toString(36)}`,
      title:
        idx === 0 && splitTargetScene.startSec === 0
          ? 'Hook'
          : `${splitTargetScene.title} (Part 2)`,
      sectionType: idx === 0 && splitTargetScene.startSec === 0 ? 'Hook' : splitTargetScene.sectionType,
      startSec: cutSec,
      endSec: splitTargetScene.endSec,
      durationSec: splitTargetScene.endSec - cutSec,
      clip16x9Url: null,
      clip9x16Url: null,
      status16x9: 'pending',
      status9x16: 'pending',
      reuseSourceSceneId: null,
    };

    const next = [...scenes.slice(0, idx), firstHalf, secondHalf, ...scenes.slice(idx + 1)].map(
      (sc, i) => ({ ...sc, index: i + 1 })
    );
    onReplaceScenes(next);
    onSelectScene(secondHalf.id);
  };

  // Drag-and-drop scene reorder (preserves each scene's duration & recalculates contiguous timecodes)
  const handleDropScene = (targetIndex: number) => {
    if (draggedSceneIdx === null || draggedSceneIdx === targetIndex) {
      setDraggedSceneIdx(null);
      setDropTargetIdx(null);
      return;
    }

    const reordered = [...scenes];
    const [moved] = reordered.splice(draggedSceneIdx, 1);
    reordered.splice(targetIndex, 0, moved);

    let cursor = 0;
    const normalized = reordered.map((sc, i) => {
      const dur = Math.max(MIN_SCENE_SEC, Math.round(sc.durationSec || sc.endSec - sc.startSec));
      const startSec = cursor;
      const endSec = cursor + dur;
      cursor = endSec;
      return {
        ...sc,
        index: i + 1,
        startSec,
        endSec,
        durationSec: dur,
      };
    });

    onReplaceScenes(normalized);
    setDraggedSceneIdx(null);
    setDropTargetIdx(null);
  };

  const currentScene =
    displayScenes.find((s) => currentTime >= s.startSec && currentTime < s.endSec) ||
    displayScenes[0];
  const charMap = new Map(characters.map((c) => [c.id, c]));

  return (
    <div className="bg-white border border-slate-200 rounded-xl overflow-hidden">
      <audio
        ref={audioRef}
        src={audio.url}
        onPlay={() => setIsPlaying(true)}
        onPause={() => setIsPlaying(false)}
        onEnded={() => setIsPlaying(false)}
        onTimeUpdate={(e) => {
          const t = e.currentTarget.currentTime;
          setCurrentTime(t);
          const sc = displayScenes.find((s) => t >= s.startSec && t < s.endSec);
          if (sc && sc.id !== activeSceneId && isPlaying) {
            onSelectScene(sc.id);
          }
        }}
        onLoadedMetadata={(e) => {
          if (e.currentTarget.duration && Number.isFinite(e.currentTarget.duration)) {
            setDuration(e.currentTarget.duration);
          }
        }}
      />

      {/* Transport header */}
      <div className="flex flex-wrap items-center justify-between gap-4 px-4 py-3 border-b border-slate-200 bg-slate-50/70">
        <div className="flex items-center gap-3 min-w-0">
          <button
            type="button"
            onClick={togglePlay}
            className="h-9 w-9 rounded-lg bg-[#0F172A] text-white flex items-center justify-center hover:bg-slate-800 transition-colors shrink-0"
            aria-label={isPlaying ? 'Pause audio' : 'Play audio'}
          >
            {isPlaying ? <Pause className="w-4 h-4" /> : <Play className="w-4 h-4 ml-0.5" />}
          </button>
          <button
            type="button"
            onClick={resetAudio}
            className="h-9 w-9 rounded-lg border border-slate-200 bg-white text-slate-600 hover:text-slate-900 hover:bg-slate-50 flex items-center justify-center transition-colors shrink-0"
            aria-label="Restart audio"
          >
            <RotateCcw className="w-4 h-4" />
          </button>
          <div className="min-w-0">
            <div className="text-sm font-semibold text-slate-900 truncate flex items-center gap-2">
              <Volume2 className="w-4 h-4 text-slate-400 shrink-0" />
              <span className="truncate">{audio.originalName}</span>
            </div>
            <div className="text-xs text-slate-500 font-mono tabular-nums">
              {formatTimecode(currentTime)} / {formatTimecode(duration)} · Drag dividers to adjust scene timing
            </div>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-3 text-xs text-slate-600">
          <button
            type="button"
            disabled={!splitTargetScene}
            onClick={handleSplitAtPlayhead}
            className="px-3 py-1.5 text-xs font-medium text-slate-800 bg-white border border-slate-300 hover:border-[#2563EB] hover:text-[#2563EB] disabled:opacity-40 disabled:cursor-not-allowed rounded-lg transition-colors flex items-center gap-1.5 whitespace-nowrap shrink-0"
            title={
              splitTargetScene
                ? `Split "${splitTargetScene.title}" at ${formatTimecode(Math.round(currentTime))}`
                : 'Click on the waveform at least 2s inside a scene to split it'
            }
          >
            <SplitSquareHorizontal className="w-3.5 h-3.5" />
            Split at {formatTimecode(Math.round(currentTime))}
          </button>

          <span className="hidden sm:flex items-center gap-1.5 whitespace-nowrap">
            <span className="inline-block w-3 h-1 bg-[#D97706] rounded-xs" />
            9:16 Shorts highlight
          </span>

          {currentScene && (
            <span className="hidden xl:inline-block text-slate-700 font-medium truncate max-w-[200px]">
              Now: {currentScene.title}
            </span>
          )}
        </div>
      </div>

      {/* Interactive waveform + draggable boundary handles */}
      <div className="px-4 pt-3 pb-3">
        <div ref={trackRef} className="relative select-none">
          <canvas
            ref={canvasRef}
            onClick={handleCanvasClick}
            className="w-full h-[104px] cursor-pointer rounded-lg border border-slate-200/90 block"
            title="Click to scrub audio · Drag vertical scene dividers to resize scene timings"
          />

          {/* Top scene label strip inside waveform */}
          <div className="pointer-events-none absolute inset-x-0 top-1 flex h-5 overflow-hidden">
            {displayScenes.map((sc) => {
              const leftPct = (sc.startSec / totalTimelineSec) * 100;
              const widthPct = (sc.durationSec / totalTimelineSec) * 100;
              return (
                <div
                  key={`lbl_${sc.id}`}
                  style={{ left: `${leftPct}%`, width: `${widthPct}%` }}
                  className="absolute top-0 h-5 px-2 flex items-center gap-1.5 overflow-hidden"
                >
                  <span className="text-[11px] font-semibold text-slate-700 truncate">
                    {sc.title}
                  </span>
                  <span className="text-[10px] font-mono tabular-nums text-slate-500 shrink-0">
                    {sc.durationSec}s
                  </span>
                </div>
              );
            })}
          </div>

          {/* Draggable vertical boundary handles on waveform */}
          {displayScenes.slice(0, -1).map((sc, idx) => {
            const pct = (sc.endSec / totalTimelineSec) * 100;
            const isDragging = draggingBoundaryIdx === idx;
            const isHovered = hoveredBoundaryIdx === idx;

            return (
              <div
                key={`handle_${sc.id}`}
                role="slider"
                tabIndex={0}
                aria-label={`Adjust boundary between ${sc.title} and ${displayScenes[idx + 1]?.title}`}
                aria-valuemin={sc.startSec + MIN_SCENE_SEC}
                aria-valuemax={(displayScenes[idx + 1]?.endSec || totalTimelineSec) - MIN_SCENE_SEC}
                aria-valuenow={sc.endSec}
                style={{ left: `${pct}%` }}
                onPointerDown={(e) => {
                  e.preventDefault();
                  e.stopPropagation();
                  setDraftScenes(scenes);
                  setDraggingBoundaryIdx(idx);
                }}
                onPointerEnter={() => setHoveredBoundaryIdx(idx)}
                onPointerLeave={() => setHoveredBoundaryIdx((prev) => (prev === idx ? null : prev))}
                className="absolute top-0 bottom-0 -translate-x-1/2 w-4 cursor-col-resize z-20 flex items-center justify-center group"
              >
                <div
                  className={`h-full transition-all ${
                    isDragging || isHovered ? 'w-[2px] bg-[#2563EB]' : 'w-[1px] bg-transparent'
                  }`}
                />
                <div
                  className={`absolute top-1/2 -translate-y-1/2 w-3.5 h-7 rounded-sm border flex items-center justify-center transition-all ${
                    isDragging
                      ? 'bg-[#2563EB] border-[#1D4ED8] text-white shadow-sm scale-110'
                      : isHovered
                        ? 'bg-white border-[#2563EB] text-[#2563EB] shadow-xs'
                        : 'bg-white/95 border-slate-300 text-slate-400 group-hover:border-[#2563EB]'
                  }`}
                >
                  <span className="w-[1px] h-3 bg-current opacity-80 mr-[2px]" />
                  <span className="w-[1px] h-3 bg-current opacity-80" />
                </div>

                {/* Live timecode callout on hover/drag */}
                {(isDragging || isHovered) && (
                  <div className="absolute -top-7 left-1/2 -translate-x-1/2 px-1.5 py-0.5 rounded bg-[#0F172A] text-white text-[10px] font-mono tabular-nums whitespace-nowrap shadow-sm pointer-events-none">
                    {formatTimecode(sc.endSec)}
                  </div>
                )}
              </div>
            );
          })}
        </div>

        {/* Interactive Proportional Scene Cards Strip (Inline Rename + Drag to Reorder + Edge Resize) */}
        {displayScenes.length > 0 && (
          <div className="mt-3">
            <div className="flex items-center justify-between text-[11px] text-slate-500 mb-1.5">
              <span>
                Click any scene name to rename · Drag grip to reorder · Drag handles above to adjust start/end times
              </span>
              <span className="font-mono tabular-nums">
                Total {formatTimecode(totalTimelineSec)}
              </span>
            </div>

            <div className="flex gap-1.5 overflow-x-auto pb-1">
              {displayScenes.map((sc, idx) => {
                const widthPct = Math.max(10, (sc.durationSec / totalTimelineSec) * 100);
                const isSelected = sc.id === activeSceneId;
                const isDropTarget = dropTargetIdx === idx && draggedSceneIdx !== idx;
                const singingChar = sc.singingCharacterId ? charMap.get(sc.singingCharacterId) : null;

                return (
                  <div
                    key={sc.id}
                    draggable
                    onDragStart={() => setDraggedSceneIdx(idx)}
                    onDragOver={(e) => {
                      e.preventDefault();
                      setDropTargetIdx(idx);
                    }}
                    onDragLeave={() => setDropTargetIdx((prev) => (prev === idx ? null : prev))}
                    onDrop={(e) => {
                      e.preventDefault();
                      handleDropScene(idx);
                    }}
                    onDragEnd={() => {
                      setDraggedSceneIdx(null);
                      setDropTargetIdx(null);
                    }}
                    onClick={() => {
                      onSelectScene(sc.id);
                      if (audioRef.current) {
                        audioRef.current.currentTime = Math.min(duration, sc.startSec);
                        setCurrentTime(sc.startSec);
                      }
                    }}
                    style={{ flex: `${widthPct} 1 132px` }}
                    className={`relative text-left px-2.5 py-2 rounded-lg border transition-colors min-w-[132px] cursor-pointer ${
                      isDropTarget
                        ? 'border-[#2563EB] bg-blue-50 ring-2 ring-[#2563EB]/25'
                        : isSelected
                          ? 'border-[#2563EB] bg-blue-50/70'
                          : 'border-slate-200 bg-white hover:bg-slate-50'
                    }`}
                  >
                    <div className="flex items-center justify-between gap-1 text-[11px] font-mono tabular-nums text-slate-500">
                      <span className="flex items-center gap-1 font-semibold text-slate-800">
                        <GripVertical className="w-3 h-3 text-slate-400 cursor-grab shrink-0" />
                        S{sc.index}
                      </span>
                      <span>
                        {formatTimecode(sc.startSec)}–{formatTimecode(sc.endSec)}
                      </span>
                    </div>

                    {/* Direct inline scene naming on the timeline */}
                    <input
                      type="text"
                      value={sc.title}
                      onClick={(e) => e.stopPropagation()}
                      onChange={(e) => onRenameScene(sc.id, e.target.value)}
                      placeholder="Name scene (e.g. Opening Music)"
                      className="mt-1 w-full text-xs font-semibold text-slate-900 bg-transparent border-b border-transparent hover:border-slate-300 focus:border-[#2563EB] focus:bg-white focus:outline-none truncate px-0.5 py-0.5 rounded-xs"
                    />

                    <div className="mt-1 flex items-center justify-between gap-1 text-[11px] text-slate-500">
                      <span className="truncate">
                        {sc.durationSec}s ·{' '}
                        {sc.lipSyncIntensity === 'reaction_only' || !singingChar
                          ? 'Instrumental'
                          : sc.characterIds.length > 1
                            ? `${singingChar.name} +${sc.characterIds.length - 1}`
                            : singingChar.name}
                      </span>
                      {sc.includeInShort && (
                        <span className="text-[#D97706] font-medium flex items-center gap-0.5 shrink-0">
                          <Scissors className="w-3 h-3" />
                          9:16
                        </span>
                      )}
                    </div>
                  </div>
                );
              })}
            </div>
          </div>
        )}
      </div>
    </div>
  );
};
