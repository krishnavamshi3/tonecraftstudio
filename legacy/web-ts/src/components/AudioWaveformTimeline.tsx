import React, { useEffect, useMemo, useRef, useState } from 'react';
import {
  CheckCircle2,
  ChevronLeft,
  ChevronRight,
  Copy,
  Film,
  GripVertical,
  Image as ImageIcon,
  Link2,
  Loader2,
  Pause,
  Play,
  RotateCcw,
  Scissors,
  SplitSquareHorizontal,
  Volume2,
} from 'lucide-react';
import type { AudioAsset, CharacterProfile, ScenePlan, VocalMode } from '../types';
import { formatTimecode } from '../lib/credits';
import {
  MIN_SCENE_SEC,
  readjustPromptsForTimelineChange,
  rippleAdjustSceneEnd,
} from '../lib/timelineSync';

interface AudioWaveformTimelineProps {
  audio: AudioAsset;
  scenes: ScenePlan[];
  characters: CharacterProfile[];
  vocalMode?: VocalMode;
  enableChorusReuse?: boolean;
  activeSceneId: string | null;
  generatingFrameSceneId?: string | null;
  generatingSceneId?: string | null;
  onSelectScene: (sceneId: string) => void;
  onReplaceScenes: (nextScenes: ScenePlan[], timelineAdjusted?: boolean) => void;
  onRenameScene: (sceneId: string, title: string) => void;
  seekTrigger?: { timeSec: number; nonce: number } | null;
}

export const AudioWaveformTimeline: React.FC<AudioWaveformTimelineProps> = ({
  audio,
  scenes,
  characters,
  vocalMode = 'mixed',
  enableChorusReuse = true,
  activeSceneId,
  generatingFrameSceneId = null,
  generatingSceneId = null,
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
  const [trackWidth, setTrackWidth] = useState<number>(0);

  useEffect(() => {
    const el = trackRef.current;
    if (!el || typeof ResizeObserver === 'undefined') return;
    const observer = new ResizeObserver((entries) => {
      const nextWidth = Math.round(entries[0]?.contentRect?.width || 0);
      if (nextWidth > 0) setTrackWidth(nextWidth);
    });
    observer.observe(el);
    return () => observer.disconnect();
  }, []);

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
        return rippleAdjustSceneEnd(
          base,
          draggingBoundaryIdx,
          rawSec,
          totalTimelineSec,
          characters,
          vocalMode
        );
      });
    };

    const handlePointerUp = () => {
      setDraftScenes((latest) => {
        if (latest) {
          onReplaceScenes(readjustPromptsForTimelineChange(scenes, latest), true);
        }
        return null;
      });
      setDraggingBoundaryIdx(null);
    };

    window.addEventListener('pointermove', handlePointerMove);
    window.addEventListener('pointerup', handlePointerUp);
    window.addEventListener('pointercancel', handlePointerUp);
    document.body.style.cursor = 'col-resize';
    document.body.style.userSelect = 'none';

    return () => {
      window.removeEventListener('pointermove', handlePointerMove);
      window.removeEventListener('pointerup', handlePointerUp);
      window.removeEventListener('pointercancel', handlePointerUp);
      document.body.style.cursor = '';
      document.body.style.userSelect = '';
    };
  }, [draggingBoundaryIdx, scenes, totalTimelineSec, characters, vocalMode, onReplaceScenes]);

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

    displayScenes.forEach((sc, idx) => {
      const x1 = (sc.startSec / safeDur) * width;
      const x2 = (sc.endSec / safeDur) * width;
      const isSelected = sc.id === activeSceneId;

      ctx.fillStyle = isSelected
        ? 'rgba(37, 99, 235, 0.11)'
        : sc.includeInShort
          ? 'rgba(217, 119, 6, 0.06)'
          : idx % 2 === 0
            ? 'rgba(241, 245, 249, 0.6)'
            : 'rgba(255, 255, 255, 0.4)';
      ctx.fillRect(x1, 0, Math.max(1, x2 - x1), height);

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

      if (sc.includeInShort) {
        ctx.fillStyle = '#D97706';
        ctx.fillRect(x1 + 1, 0, Math.max(2, x2 - x1 - 2), 3);
      }
    });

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
    trackWidth,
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
      sceneApproved: false,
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
      draftFrameUrl: null,
      draftFrameStatus: 'idle',
      finalFrameUrl: null,
      finalFrameStatus: 'idle',
      clip16x9Url: null,
      clip9x16Url: null,
      status16x9: 'pending',
      status9x16: 'pending',
      reuseSourceSceneId: null,
      sceneApproved: false,
    };

    const next = [...scenes.slice(0, idx), firstHalf, secondHalf, ...scenes.slice(idx + 1)].map(
      (sc, i) => ({ ...sc, index: i + 1 })
    );
    onReplaceScenes(readjustPromptsForTimelineChange(scenes, next), true);
    onSelectScene(secondHalf.id);
  };

  const moveSceneToIndex = (fromIndex: number, toIndex: number) => {
    if (
      fromIndex === toIndex ||
      fromIndex < 0 ||
      toIndex < 0 ||
      fromIndex >= scenes.length ||
      toIndex >= scenes.length
    ) {
      return;
    }

    const reordered = [...scenes];
    const [moved] = reordered.splice(fromIndex, 1);
    reordered.splice(toIndex, 0, moved);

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

    onReplaceScenes(readjustPromptsForTimelineChange(scenes, normalized), true);
  };

  const handleDropScene = (targetIndex: number) => {
    if (draggedSceneIdx === null || draggedSceneIdx === targetIndex) {
      setDraggedSceneIdx(null);
      setDropTargetIdx(null);
      return;
    }
    moveSceneToIndex(draggedSceneIdx, targetIndex);
    setDraggedSceneIdx(null);
    setDropTargetIdx(null);
  };

  const handleSelectAndSeek = (sc: ScenePlan) => {
    onSelectScene(sc.id);
    if (audioRef.current) {
      audioRef.current.currentTime = Math.min(duration, sc.startSec);
      setCurrentTime(sc.startSec);
    }
  };

  const charMap = new Map(characters.map((c) => [c.id, c]));

  return (
    <div>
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

      {/* Audio Transport Bar */}
      <div className="flex flex-wrap items-center justify-between gap-3 px-5 py-3 border-b border-slate-200 bg-slate-50/50">
        <div className="flex items-center gap-2.5 min-w-0">
          <button
            type="button"
            onClick={togglePlay}
            className="h-10 w-10 rounded-xl bg-[#0F172A] text-white flex items-center justify-center hover:bg-slate-800 transition-colors shrink-0"
            aria-label={isPlaying ? 'Pause audio' : 'Play audio'}
          >
            {isPlaying ? <Pause className="w-4 h-4" /> : <Play className="w-4 h-4 ml-0.5" />}
          </button>
          <button
            type="button"
            onClick={resetAudio}
            className="h-10 w-10 rounded-xl border border-slate-200 bg-white text-slate-600 hover:text-slate-900 hover:bg-slate-50 flex items-center justify-center transition-colors shrink-0"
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
              {formatTimecode(currentTime)} / {formatTimecode(duration)} · Drag vertical handles to resize scenes
            </div>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-3 text-xs text-slate-600">
          <button
            type="button"
            disabled={!splitTargetScene}
            onClick={handleSplitAtPlayhead}
            className="min-h-[38px] px-3 py-1.5 text-xs font-medium text-slate-800 bg-white border border-slate-300 hover:border-[#2563EB] hover:text-[#2563EB] disabled:opacity-40 disabled:cursor-not-allowed rounded-lg transition-colors flex items-center gap-1.5 whitespace-nowrap shrink-0"
            title={
              splitTargetScene
                ? `Split "${splitTargetScene.title}" at ${formatTimecode(Math.round(currentTime))}`
                : 'Click on the waveform at least 2s inside a scene to split it'
            }
          >
            <SplitSquareHorizontal className="w-3.5 h-3.5" />
            Split at {formatTimecode(Math.round(currentTime))}
          </button>

          <span className="hidden sm:flex items-center gap-1.5 whitespace-nowrap text-slate-500">
            <span className="inline-block w-3 h-1 bg-[#D97706] rounded-xs" />
            9:16 Short
          </span>
        </div>
      </div>

      {/* Waveform + Synchronized 2-Row Aligned Grid (Scenes Row + Starting Frame Cards Row) */}
      <div className="px-5 py-4 space-y-4">
        <div ref={trackRef} className="relative select-none">
          <canvas
            ref={canvasRef}
            onClick={handleCanvasClick}
            className="w-full h-[108px] sm:h-[116px] cursor-pointer rounded-xl border border-slate-200/90 block"
            title="Click to scrub audio · Drag vertical dividers to resize scene timings"
          />

          {/* Top scene label strip inside waveform */}
          <div className="pointer-events-none absolute inset-x-0 top-1.5 flex h-5 overflow-hidden">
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
                    S{sc.index} {sc.title}
                  </span>
                  <span className="text-[10px] font-mono tabular-nums text-slate-500 shrink-0">
                    {sc.durationSec}s
                  </span>
                </div>
              );
            })}
          </div>

          {/* Touch-friendly draggable vertical boundary handles */}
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
                  try {
                    e.currentTarget.setPointerCapture(e.pointerId);
                  } catch {
                    // Pointer capture optional on synthetic events
                  }
                  setDraftScenes(scenes);
                  setDraggingBoundaryIdx(idx);
                }}
                onPointerEnter={() => setHoveredBoundaryIdx(idx)}
                onPointerLeave={() => setHoveredBoundaryIdx((prev) => (prev === idx ? null : prev))}
                className="absolute top-0 bottom-0 -translate-x-1/2 w-10 touch-none cursor-col-resize z-20 flex items-center justify-center group"
              >
                <div
                  className={`h-full transition-all ${
                    isDragging || isHovered ? 'w-[2px] bg-[#2563EB]' : 'w-[1px] bg-transparent'
                  }`}
                />
                <div
                  className={`absolute top-1/2 -translate-y-1/2 w-5 h-8 rounded-md border flex items-center justify-center transition-all ${
                    isDragging
                      ? 'bg-[#2563EB] border-[#1D4ED8] text-white scale-110'
                      : isHovered
                        ? 'bg-white border-[#2563EB] text-[#2563EB]'
                        : 'bg-white/95 border-slate-300 text-slate-400 group-hover:border-[#2563EB]'
                  }`}
                >
                  <span className="w-[1.5px] h-3 bg-current opacity-85 mr-[2px] rounded-full" />
                  <span className="w-[1.5px] h-3 bg-current opacity-85 rounded-full" />
                </div>

                {(isDragging || isHovered) && (
                  <div className="absolute -top-7 left-1/2 -translate-x-1/2 px-2 py-0.5 rounded-md bg-[#0F172A] text-white text-[11px] font-mono tabular-nums whitespace-nowrap pointer-events-none">
                    {formatTimecode(sc.endSec)}
                  </div>
                )}
              </div>
            );
          })}
        </div>

        {/* Synchronized 2-Row Aligned Track: Row 1 = Scenes Cards, Row 2 = Starting Frame Cards */}
        {displayScenes.length > 0 && (
          <div className="overflow-x-auto pb-1">
            <div className="min-w-full space-y-2.5">
              {/* Row 1 Label */}
              <div className="flex items-center justify-between text-xs text-slate-500">
                <span className="font-medium text-slate-700">
                  Scenes Row — Click any scene (e.g. S1) to open details &amp; confirm
                </span>
                <span className="font-mono tabular-nums">
                  Total {formatTimecode(totalTimelineSec)}
                </span>
              </div>

              {/* Row 1: Scenes Cards Row */}
              <div className="flex gap-2.5">
                {displayScenes.map((sc, idx) => {
                  const widthPct = Math.max(14, (sc.durationSec / totalTimelineSec) * 100);
                  const isSelected = sc.id === activeSceneId;
                  const isDropTarget = dropTargetIdx === idx && draggedSceneIdx !== idx;
                  const singingChar = sc.singingCharacterId
                    ? charMap.get(sc.singingCharacterId)
                    : null;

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
                      onClick={() => handleSelectAndSeek(sc)}
                      style={{ flex: `${widthPct} 1 186px` }}
                      className={`relative text-left px-3 py-2.5 rounded-xl border transition-colors min-w-[186px] cursor-pointer ${
                        isDropTarget
                          ? 'border-[#2563EB] bg-blue-50 ring-2 ring-[#2563EB]/20'
                          : isSelected
                            ? 'border-[#2563EB] bg-blue-50/50 ring-1 ring-[#2563EB]/25'
                            : 'border-slate-200 bg-white hover:border-slate-300 hover:bg-slate-50/70'
                      }`}
                    >
                      <div className="flex items-center justify-between gap-1 text-[11px] font-mono tabular-nums text-slate-500">
                        <span className="flex items-center gap-1 font-semibold text-slate-900">
                          <GripVertical className="w-3.5 h-3.5 text-slate-300 cursor-grab shrink-0 hidden xl:block" />
                          S{sc.index}
                        </span>
                        <span>
                          {formatTimecode(sc.startSec)}–{formatTimecode(sc.endSec)} · {sc.durationSec}s
                        </span>
                      </div>

                      <input
                        type="text"
                        value={sc.title}
                        onClick={(e) => e.stopPropagation()}
                        onChange={(e) => onRenameScene(sc.id, e.target.value)}
                        placeholder={`Scene ${sc.index}`}
                        className="mt-1 w-full min-h-[28px] text-xs font-semibold text-slate-900 bg-transparent border-b border-transparent hover:border-slate-300 focus:border-[#2563EB] focus:bg-white focus:outline-none truncate px-0.5 py-0.5"
                      />

                      <div className="mt-1.5 flex items-center justify-between gap-1.5 text-[11px]">
                        <span className="truncate text-slate-500">
                          {sc.lipSyncIntensity === 'reaction_only'
                            ? 'Instrumental'
                            : singingChar
                              ? `${singingChar.name} sings`
                              : (() => {
                                  const firstChar = sc.characterIds[0]
                                    ? charMap.get(sc.characterIds[0])
                                    : null;
                                  if (!firstChar) return 'Off-screen · Action';
                                  return sc.characterIds.length > 1
                                    ? `${firstChar.name} +${sc.characterIds.length - 1}`
                                    : firstChar.name;
                                })()}
                        </span>

                        <div className="flex items-center gap-1 shrink-0">
                          {sc.includeInShort && (
                            <Scissors className="w-3 h-3 text-[#D97706]" aria-label="Included in 9:16 Short" />
                          )}
                          {sc.sceneApproved ? (
                            <span className="inline-flex items-center gap-0.5 text-emerald-700 font-medium">
                              <CheckCircle2 className="w-3.5 h-3.5" />
                              OK
                            </span>
                          ) : (
                            <span className="text-slate-400">Review</span>
                          )}
                          {displayScenes.length > 1 && (
                            <div className="flex items-center gap-0.5 ml-0.5">
                              <button
                                type="button"
                                disabled={idx === 0}
                                onClick={(e) => {
                                  e.stopPropagation();
                                  moveSceneToIndex(idx, idx - 1);
                                }}
                                className="h-6 w-6 rounded border border-slate-200 bg-white hover:bg-slate-100 disabled:opacity-30 flex items-center justify-center text-slate-600"
                                title="Move scene earlier"
                                aria-label={`Move ${sc.title} earlier`}
                              >
                                <ChevronLeft className="w-3 h-3" />
                              </button>
                              <button
                                type="button"
                                disabled={idx === displayScenes.length - 1}
                                onClick={(e) => {
                                  e.stopPropagation();
                                  moveSceneToIndex(idx, idx + 1);
                                }}
                                className="h-6 w-6 rounded border border-slate-200 bg-white hover:bg-slate-100 disabled:opacity-30 flex items-center justify-center text-slate-600"
                                title="Move scene later"
                                aria-label={`Move ${sc.title} later`}
                              >
                                <ChevronRight className="w-3 h-3" />
                              </button>
                            </div>
                          )}
                        </div>
                      </div>
                    </div>
                  );
                })}
              </div>

              {/* Row 2 Label */}
              <div className="pt-1 flex items-center justify-between text-xs text-slate-500">
                <span className="font-medium text-slate-700">
                  Starting Frames Row — Visual preview of how each scene animation begins
                </span>
                <span className="font-mono tabular-nums">
                  {displayScenes.filter((s) => Boolean(s.finalFrameUrl || s.draftFrameUrl)).length}/
                  {displayScenes.length} frames ready
                </span>
              </div>

              {/* Row 2: Strictly Aligned Generated Starting Frame Cards Row */}
              <div className="flex gap-2.5">
                {displayScenes.map((sc) => {
                  const widthPct = Math.max(14, (sc.durationSec / totalTimelineSec) * 100);
                  const isSelected = sc.id === activeSceneId;
                  const frameUrl = sc.finalFrameUrl || sc.draftFrameUrl || null;
                  const isBusyFrame = generatingFrameSceneId === sc.id;
                  const isBusyClip = generatingSceneId === sc.id;
                  const isReused = Boolean(enableChorusReuse && sc.reuseSourceSceneId);
                  const reusedSource = isReused
                    ? displayScenes.find((item) => item.id === sc.reuseSourceSceneId)
                    : null;
                  const reusedFrameUrl =
                    reusedSource?.finalFrameUrl || reusedSource?.draftFrameUrl || null;

                  return (
                    <button
                      key={`frame_${sc.id}`}
                      type="button"
                      onClick={() => handleSelectAndSeek(sc)}
                      style={{ flex: `${widthPct} 1 186px` }}
                      className={`text-left rounded-xl border overflow-hidden transition-colors min-w-[186px] bg-white ${
                        isSelected
                          ? 'border-[#2563EB] ring-1 ring-[#2563EB]/25'
                          : 'border-slate-200 hover:border-slate-300'
                      }`}
                    >
                      <div className="aspect-video w-full bg-slate-100 relative overflow-hidden flex items-center justify-center">
                        {isBusyFrame || isBusyClip ? (
                          <div className="flex flex-col items-center justify-center gap-1.5 text-slate-600 p-2 text-center">
                            <Loader2 className="w-5 h-5 animate-spin text-[#2563EB]" />
                            <span className="text-[11px] font-medium">
                              {isBusyClip ? 'Rendering clip...' : 'Generating frame...'}
                            </span>
                          </div>
                        ) : frameUrl ? (
                          <>
                            <img
                              src={frameUrl}
                              alt={`Scene ${sc.index} starting frame`}
                              referrerPolicy="no-referrer"
                              className="w-full h-full object-cover"
                            />
                            {sc.clip16x9Url && (
                              <div className="absolute bottom-1.5 right-1.5 px-1.5 py-0.5 rounded bg-slate-900/80 text-white text-[10px] font-mono inline-flex items-center gap-1">
                                <Film className="w-2.5 h-2.5" />
                                Clip
                              </div>
                            )}
                          </>
                        ) : sc.extendPreviousScene && sc.index > 1 ? (
                          <div className="flex flex-col items-center justify-center gap-1 text-slate-600 px-3 text-center bg-blue-50/40 w-full h-full">
                            <Link2 className="w-4 h-4 text-[#2563EB]" />
                            <span className="text-[11px] font-medium text-slate-800">
                              Continues from S{sc.index - 1}
                            </span>
                            <span className="text-[10px] text-slate-500">
                              Seamless video extension
                            </span>
                          </div>
                        ) : isReused && reusedFrameUrl ? (
                          <>
                            <img
                              src={reusedFrameUrl}
                              alt={`Reused from Scene ${reusedSource?.index}`}
                              referrerPolicy="no-referrer"
                              className="w-full h-full object-cover opacity-80"
                            />
                            <div className="absolute inset-0 bg-slate-900/35 flex items-center justify-center">
                              <span className="px-2 py-0.5 rounded bg-slate-900/80 text-white text-[10px] font-medium">
                                Reuses S{reusedSource?.index}
                              </span>
                            </div>
                          </>
                        ) : isReused ? (
                          <div className="flex flex-col items-center justify-center gap-1 text-slate-500 px-3 text-center">
                            <Copy className="w-4 h-4 text-slate-400" />
                            <span className="text-[11px] font-medium text-slate-700">
                              Reuses S{reusedSource?.index ?? '?'} clip
                            </span>
                          </div>
                        ) : (
                          <div className="flex flex-col items-center justify-center gap-1 text-slate-400 px-3 text-center">
                            <ImageIcon className="w-4 h-4" />
                            <span className="text-[11px] text-slate-500">No frame yet</span>
                          </div>
                        )}
                      </div>

                      <div className="px-2.5 py-2 flex items-center justify-between gap-2 text-[11px] border-t border-slate-100">
                        <span className="font-mono font-semibold text-slate-800 shrink-0">
                          S{sc.index}
                        </span>
                        <span
                          className={`truncate ${
                            sc.finalFrameUrl
                              ? 'text-emerald-700 font-medium'
                              : sc.draftFrameUrl
                                ? 'text-[#2563EB] font-medium'
                                : sc.extendPreviousScene
                                  ? 'text-slate-600'
                                  : 'text-slate-400'
                          }`}
                        >
                          {sc.finalFrameUrl
                            ? `Final · ${sc.finalFrameSize || '1K'}`
                            : sc.draftFrameUrl
                              ? 'Low-res draft'
                              : sc.extendPreviousScene && sc.index > 1
                                ? `Extends S${sc.index - 1}`
                                : isReused
                                  ? 'Reused chorus'
                                  : 'Pending'}
                        </span>
                      </div>
                    </button>
                  );
                })}
              </div>
            </div>
          </div>
        )}
      </div>
    </div>
  );
};
