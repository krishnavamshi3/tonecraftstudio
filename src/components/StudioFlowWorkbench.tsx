import React, { useMemo, useRef, useState } from 'react';
import {
  BookOpen,
  Check,
  Copy,
  Download,
  FileAudio,
  FileText,
  Loader2,
  Mic,
  Music,
  Sparkles,
  Upload,
  Wand2,
} from 'lucide-react';
import type {
  AgentModelId,
  AudioAsset,
  CharacterProfile,
  EntryMethod,
  ProductionFlow,
  ScriptDocType,
} from '../types';
import { formatTimecode } from '../lib/credits';
import { DEFAULT_AGENT_MODEL, getAgentModelCredits } from '../lib/models';
import {
  detectScriptDocType,
  docTypeFromFlow,
  flowFromDocType,
  parseDurationFreeScript,
  SAMPLE_LYRICS_SCRIPT,
  SAMPLE_STORY_SCRIPT,
} from '../lib/scriptParser';

const TTS_VOICES = [
  { id: 'Kore', label: 'Kore (Warm Storyteller)' },
  { id: 'Puck', label: 'Puck (Playful & Bright)' },
  { id: 'Zephyr', label: 'Zephyr (Gentle & Calm)' },
  { id: 'Charon', label: 'Charon (Deep & Cozy)' },
  { id: 'Fenrir', label: 'Fenrir (Bold & Expressive)' },
] as const;

interface StudioFlowWorkbenchProps {
  productionFlow: ProductionFlow;
  entryMethod: EntryMethod;
  scriptText: string;
  transcriptText: string;
  audio: AudioAsset | null;
  castCharacters: CharacterProfile[];
  agentModel?: AgentModelId;
  uploadingAudio: boolean;
  isGeneratingScript: boolean;
  isGeneratingAudio: boolean;
  isTranscribingSong: boolean;
  onChangeEntryMethod: (method: EntryMethod) => void;
  onChangeProductionFlow: (flow: ProductionFlow) => void;
  onChangeScriptText: (text: string, detectedFlow?: ProductionFlow) => void;
  onChangeTranscriptText: (text: string) => void;
  onUploadSongFile: (file: File | null) => Promise<void>;
  onGenerateScriptWithAI: (docType: ScriptDocType, userNotes?: string) => Promise<void>;
  onGenerateSongFromLyrics: (options: {
    songLength: 'clip_30s' | 'full_track';
    musicStyle?: string;
  }) => Promise<void>;
  onGenerateVoiceOverFromScript: (options: {
    voiceName: string;
    secondaryVoiceName: string;
    narrationStyle?: string;
    multiSpeaker: boolean;
  }) => Promise<void>;
  onTranscribeUploadedSong: () => Promise<void>;
  inlineNotice?: { type: 'error' | 'info' | 'success'; message: string } | null;
}

export const StudioFlowWorkbench: React.FC<StudioFlowWorkbenchProps> = ({
  productionFlow,
  entryMethod,
  scriptText,
  transcriptText,
  audio,
  castCharacters,
  agentModel = DEFAULT_AGENT_MODEL,
  uploadingAudio,
  isGeneratingScript,
  isGeneratingAudio,
  isTranscribingSong,
  onChangeEntryMethod,
  onChangeProductionFlow,
  onChangeScriptText,
  onChangeTranscriptText,
  onUploadSongFile,
  onGenerateScriptWithAI,
  onGenerateSongFromLyrics,
  onGenerateVoiceOverFromScript,
  onTranscribeUploadedSong,
  inlineNotice,
}) => {
  const scriptFileInputRef = useRef<HTMLInputElement | null>(null);
  const [aiNotes, setAiNotes] = useState('');
  const [showSample, setShowSample] = useState(false);
  const [copiedSample, setCopiedSample] = useState(false);
  const [uploadNotice, setUploadNotice] = useState<string | null>(null);

  // Flow 1 (Song & Lyrics) generation controls
  const [songLength, setSongLength] = useState<'clip_30s' | 'full_track'>('clip_30s');
  const [musicStyleOverride, setMusicStyleOverride] = useState('');

  // Flow 2 (Story Script & Voice-Over) generation controls
  const [primaryVoice, setPrimaryVoice] = useState<string>('Kore');
  const [secondaryVoice, setSecondaryVoice] = useState<string>('Puck');
  const [multiSpeaker, setMultiSpeaker] = useState<boolean>(true);
  const [narrationStyleOverride, setNarrationStyleOverride] = useState('');

  const isStoryFlow = productionFlow === 'story_voiceover';
  const activeDocType: ScriptDocType = docTypeFromFlow(productionFlow);
  const activeSample = isStoryFlow ? SAMPLE_STORY_SCRIPT : SAMPLE_LYRICS_SCRIPT;
  const scriptCredits = getAgentModelCredits(agentModel, 'all');

  const parsedSummary = useMemo(() => {
    if (!scriptText.trim()) return null;
    const parsed = parseDurationFreeScript(scriptText);
    const charNames = Array.from(
      new Set(parsed.blocks.flatMap((b) => b.characters).filter(Boolean))
    );
    const performers = Array.from(
      new Set(parsed.blocks.map((b) => b.performer).filter(Boolean))
    );
    return {
      docType: parsed.docType,
      sectionCount: parsed.blocks.length,
      charNames,
      performers,
    };
  }, [scriptText]);

  const handleScriptTextEdit = (nextText: string) => {
    const trimmed = nextText.slice(0, 12000);
    const detected = detectScriptDocType(trimmed);
    onChangeScriptText(trimmed, detected ? flowFromDocType(detected) : undefined);
  };

  const handleScriptFileUpload = async (file: File | null) => {
    if (!file) return;
    try {
      const content = await file.text();
      if (!content.trim()) {
        setUploadNotice('Uploaded file was empty.');
        return;
      }
      const detected = detectScriptDocType(content);
      const nextFlow = detected ? flowFromDocType(detected) : productionFlow;
      onChangeScriptText(content.slice(0, 12000), nextFlow);
      setUploadNotice(
        detected
          ? `Loaded "${file.name}" — detected Type: ${detected} (${
              detected === 'storyscript' ? 'Story Script & Voice-Over' : 'Song & Lyrics'
            } flow).`
          : `Loaded "${file.name}". Add "Type: lyric" or "Type: storyscript" on line 1 or choose the flow tab above.`
      );
    } catch {
      setUploadNotice('Could not read file. Upload a plain text (.txt or .md) script.');
    }
  };

  const handleCopySample = async () => {
    try {
      await navigator.clipboard.writeText(activeSample);
      setCopiedSample(true);
      window.setTimeout(() => setCopiedSample(false), 1800);
    } catch {
      // Ignore clipboard errors
    }
  };

  const handleDownloadSample = () => {
    const blob = new Blob([activeSample], { type: 'text/plain;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = isStoryFlow ? 'tonecraft-sample-storyscript.txt' : 'tonecraft-sample-lyrics.txt';
    document.body.appendChild(a);
    a.click();
    a.remove();
    URL.revokeObjectURL(url);
  };

  return (
    <div className="space-y-5">
      {/* 1. Entry Method Selector */}
      <div className="bg-white border border-slate-200 rounded-xl p-5 sm:p-6 space-y-4">
        <div>
          <h2 className="text-base font-semibold text-slate-900">
            1. Choose How to Start
          </h2>
          <p className="text-xs text-slate-500 mt-0.5">
            Start by uploading or writing song lyrics / a story script to generate audio, or upload a finished song to transcribe with timestamps.
          </p>
        </div>

        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
          <button
            type="button"
            onClick={() => onChangeEntryMethod('from_script')}
            className={`p-4 rounded-xl border text-left transition-colors ${
              entryMethod === 'from_script'
                ? 'border-[#2563EB] bg-blue-50/70'
                : 'border-slate-200 bg-white hover:bg-slate-50'
            }`}
          >
            <div className="flex items-center gap-2 text-sm font-semibold text-slate-900">
              <FileText
                className={`w-4 h-4 shrink-0 ${
                  entryMethod === 'from_script' ? 'text-[#2563EB]' : 'text-slate-500'
                }`}
              />
              <span>Upload Lyrics or Story Script</span>
            </div>
            <p className="text-xs text-slate-500 mt-1.5 leading-relaxed">
              Provide duration-free lyrics (<span className="font-mono text-slate-700">Type: lyric</span>) or a story script (<span className="font-mono text-slate-700">Type: storyscript</span>) — ToneCraft generates the song or voice-over for you.
            </p>
          </button>

          <button
            type="button"
            onClick={() => onChangeEntryMethod('from_song')}
            className={`p-4 rounded-xl border text-left transition-colors ${
              entryMethod === 'from_song'
                ? 'border-[#2563EB] bg-blue-50/70'
                : 'border-slate-200 bg-white hover:bg-slate-50'
            }`}
          >
            <div className="flex items-center gap-2 text-sm font-semibold text-slate-900">
              <Music
                className={`w-4 h-4 shrink-0 ${
                  entryMethod === 'from_song' ? 'text-[#2563EB]' : 'text-slate-500'
                }`}
              />
              <span>Upload Existing Song</span>
            </div>
            <p className="text-xs text-slate-500 mt-1.5 leading-relaxed">
              Upload an MP3/WAV song and transcribe lyrics with exact durations automatically. <span className="text-slate-600 font-medium">Song &amp; Lyrics flow only</span> (story script from voice-over is not supported here).
            </p>
          </button>
        </div>
      </div>

      {/* ===================================================================== */}
      {/* ENTRY 1: UPLOAD / WRITE LYRICS OR STORY SCRIPT -> GENERATE SONG / VO  */}
      {/* ===================================================================== */}
      {entryMethod === 'from_script' && (
        <>
          <div className="bg-white border border-slate-200 rounded-xl p-5 sm:p-6 space-y-4">
            <div className="flex flex-wrap items-start justify-between gap-3">
              <div>
                <h2 className="text-base font-semibold text-slate-900">
                  2. {isStoryFlow ? 'Story Script' : 'Song Lyrics'} (No Durations Needed)
                </h2>
                <p className="text-xs text-slate-500 mt-0.5">
                  Define <span className="font-mono text-slate-700">Type: lyric</span> or{' '}
                  <span className="font-mono text-slate-700">Type: storyscript</span>, plus optional characters present and who is singing or speaking.
                </p>
              </div>

              {/* Dual-Flow Switcher */}
              <div className="inline-flex rounded-lg border border-slate-200 bg-slate-50 p-1 shrink-0">
                <button
                  type="button"
                  onClick={() => onChangeProductionFlow('song_lyrics')}
                  className={`min-h-[34px] px-3 py-1 text-xs font-semibold rounded-md transition-colors inline-flex items-center gap-1.5 ${
                    !isStoryFlow
                      ? 'bg-[#2563EB] text-white'
                      : 'text-slate-600 hover:text-slate-900'
                  }`}
                >
                  <Music className="w-3.5 h-3.5" />
                  Song &amp; Lyrics
                </button>
                <button
                  type="button"
                  onClick={() => onChangeProductionFlow('story_voiceover')}
                  className={`min-h-[34px] px-3 py-1 text-xs font-semibold rounded-md transition-colors inline-flex items-center gap-1.5 ${
                    isStoryFlow
                      ? 'bg-[#0F172A] text-white'
                      : 'text-slate-600 hover:text-slate-900'
                  }`}
                >
                  <BookOpen className="w-3.5 h-3.5" />
                  Story Script &amp; Voice-Over
                </button>
              </div>
            </div>

            {/* Action Bar */}
            <div className="flex flex-wrap items-center gap-2">
              <input
                ref={scriptFileInputRef}
                type="file"
                accept=".txt,.md,text/plain,text/markdown"
                className="hidden"
                onChange={(e) => {
                  void handleScriptFileUpload(e.target.files?.[0] || null);
                  e.target.value = '';
                }}
              />
              <button
                type="button"
                onClick={() => scriptFileInputRef.current?.click()}
                className="min-h-[38px] px-3.5 py-1.5 text-xs font-medium text-slate-800 bg-white border border-slate-300 hover:bg-slate-50 rounded-lg transition-colors inline-flex items-center gap-1.5 whitespace-nowrap"
              >
                <Upload className="w-3.5 h-3.5" />
                Upload {isStoryFlow ? 'Story Script' : 'Lyrics'} File (.txt / .md)
              </button>

              <button
                type="button"
                onClick={() => setShowSample((prev) => !prev)}
                className="min-h-[38px] px-3.5 py-1.5 text-xs font-medium text-slate-700 bg-white border border-slate-200 hover:bg-slate-50 rounded-lg transition-colors inline-flex items-center gap-1.5 whitespace-nowrap"
              >
                <FileText className="w-3.5 h-3.5" />
                {showSample
                  ? 'Hide Sample Format'
                  : `View Sample (${isStoryFlow ? 'Type: storyscript' : 'Type: lyric'})`}
              </button>

              <button
                type="button"
                onClick={handleDownloadSample}
                className="min-h-[38px] px-3 py-1.5 text-xs font-medium text-slate-600 hover:text-slate-900 hover:bg-slate-100 rounded-lg transition-colors inline-flex items-center gap-1.5 whitespace-nowrap"
              >
                <Download className="w-3.5 h-3.5" />
                Download Sample (.txt)
              </button>
            </div>

            {/* Collapsible Sample Format */}
            {showSample && (
              <div className="bg-slate-50 border border-slate-200 rounded-xl p-4 space-y-2.5">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div className="text-xs font-semibold text-slate-900">
                    Sample Format — {isStoryFlow ? 'Story Script (Type: storyscript)' : 'Song Lyrics (Type: lyric)'}
                  </div>
                  <div className="flex items-center gap-2">
                    <button
                      type="button"
                      onClick={handleCopySample}
                      className="min-h-[32px] px-2.5 py-1 text-xs font-medium text-slate-700 bg-white border border-slate-200 hover:bg-slate-100 rounded-lg transition-colors inline-flex items-center gap-1"
                    >
                      {copiedSample ? (
                        <Check className="w-3.5 h-3.5 text-emerald-600" />
                      ) : (
                        <Copy className="w-3.5 h-3.5" />
                      )}
                      {copiedSample ? 'Copied' : 'Copy'}
                    </button>
                    <button
                      type="button"
                      onClick={() => {
                        handleScriptTextEdit(activeSample);
                        setShowSample(false);
                      }}
                      className="min-h-[32px] px-2.5 py-1 text-xs font-medium text-[#2563EB] bg-blue-50 hover:bg-blue-100 rounded-lg transition-colors"
                    >
                      Use Sample in Editor
                    </button>
                  </div>
                </div>
                <pre className="text-[11px] font-mono text-slate-700 bg-white border border-slate-200 rounded-lg p-3 overflow-x-auto max-h-64 leading-relaxed whitespace-pre-wrap">
                  {activeSample}
                </pre>
              </div>
            )}

            {/* Optional AI Script Writer */}
            <div className="flex flex-col sm:flex-row items-stretch sm:items-center gap-2">
              <input
                type="text"
                value={aiNotes}
                onChange={(e) => setAiNotes(e.target.value)}
                placeholder={
                  isStoryFlow
                    ? 'Optional story idea for AI writer (e.g., sleepy forest bedtime adventure, learning to share)...'
                    : 'Optional rhyme idea for AI lyricist (e.g., counting 1 to 5, brushing teeth, rainy day)...'
                }
                className="flex-1 min-h-[40px] px-3 py-2 text-xs bg-white border border-slate-200 rounded-lg focus:outline-none focus:border-[#2563EB]"
              />
              <button
                type="button"
                disabled={isGeneratingScript}
                onClick={async () => {
                  await onGenerateScriptWithAI(activeDocType, aiNotes.trim() || undefined);
                  setAiNotes('');
                }}
                className="min-h-[40px] px-4 py-2 text-xs font-semibold text-white bg-[#0F172A] hover:bg-slate-800 disabled:opacity-45 rounded-lg transition-colors inline-flex items-center justify-center gap-1.5 whitespace-nowrap shrink-0"
              >
                {isGeneratingScript ? (
                  <Loader2 className="w-3.5 h-3.5 animate-spin" />
                ) : (
                  <Sparkles className="w-3.5 h-3.5" />
                )}
                {isGeneratingScript
                  ? 'Writing...'
                  : `Draft ${isStoryFlow ? 'Story Script' : 'Lyrics'} with AI (${scriptCredits} cr)`}
              </button>
            </div>

            {uploadNotice && <p className="text-xs text-slate-600">{uploadNotice}</p>}

            {/* Script Editor */}
            <div className="space-y-1.5">
              <div className="flex flex-wrap items-center justify-between gap-2 text-[11px] text-slate-500">
                <span>
                  {isStoryFlow
                    ? 'Story Script Editor — include Type: storyscript, Characters, Speaker (Narrator or character), and Dialogue'
                    : 'Song Lyrics Editor — include Type: lyric, Characters, Singer (Off-Screen or character), and Lyrics'}
                </span>
                <span className="font-mono tabular-nums">{scriptText.length} / 12000</span>
              </div>
              <textarea
                rows={8}
                value={scriptText}
                onChange={(e) => handleScriptTextEdit(e.target.value)}
                placeholder={
                  isStoryFlow
                    ? 'Type: storyscript\n\n[Scene 1]\nCharacters: Luna, Milo\nSpeaker: Narrator\nDialogue:\nOnce upon a time...'
                    : 'Type: lyric\n\n[Hook]\nCharacters: Luna, Milo\nSinger: Off-Screen\nLyrics:\nClap your hands and spin around...'
                }
                className="w-full px-3.5 py-2.5 text-xs font-mono text-slate-800 bg-white border border-slate-200 rounded-xl focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB] leading-relaxed"
              />
            </div>

            {/* Live Parsed Summary Strip */}
            {parsedSummary && parsedSummary.sectionCount > 0 && (
              <div className="flex flex-wrap items-center gap-x-4 gap-y-1 text-xs text-slate-600 bg-slate-50 border border-slate-200 rounded-lg px-3.5 py-2">
                <span>
                  Detected:{' '}
                  <strong className="text-slate-900 font-mono">
                    {parsedSummary.docType || activeDocType}
                  </strong>
                </span>
                <span>
                  Blocks: <strong className="text-slate-900">{parsedSummary.sectionCount}</strong>
                </span>
                {parsedSummary.charNames.length > 0 && (
                  <span>
                    Characters:{' '}
                    <strong className="text-slate-900">
                      {parsedSummary.charNames.join(', ')}
                    </strong>
                  </span>
                )}
                {parsedSummary.performers.length > 0 && (
                  <span>
                    {isStoryFlow ? 'Speakers' : 'Singers'}:{' '}
                    <strong className="text-slate-900">
                      {parsedSummary.performers.join(', ')}
                    </strong>
                  </span>
                )}
              </div>
            )}
          </div>

          {/* 3. FLOW-SPECIFIC AUDIO GENERATOR CARD */}
          {!isStoryFlow ? (
            /* SONG & LYRICS FLOW -> GENERATE SONG VIA LYRIA */
            <div className="bg-white border border-slate-200 rounded-xl p-5 sm:p-6 space-y-4">
              <div className="flex flex-wrap items-start justify-between gap-2">
                <div>
                  <h2 className="text-base font-semibold text-slate-900 flex items-center gap-2">
                    <Music className="w-4 h-4 text-[#2563EB]" />
                    <span>3. Generate Song from Lyrics (Song &amp; Lyrics Flow)</span>
                  </h2>
                  <p className="text-xs text-slate-500 mt-0.5">
                    Compose and sing your lyrics into a master audio track using Lyria. Exact duration is measured automatically for scene timing.
                  </p>
                </div>
                {audio && (
                  <span className="text-xs font-mono tabular-nums text-emerald-700 font-medium whitespace-nowrap">
                    {formatTimecode(audio.durationSec)} song ready
                  </span>
                )}
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <div>
                  <label className="block text-xs font-medium text-slate-700 mb-1.5">
                    Song Duration Tier
                  </label>
                  <div className="grid grid-cols-2 gap-2">
                    <button
                      type="button"
                      onClick={() => setSongLength('clip_30s')}
                      className={`min-h-[42px] px-3 py-2 text-xs font-medium rounded-lg border text-left transition-colors ${
                        songLength === 'clip_30s'
                          ? 'border-[#2563EB] bg-blue-50/70 text-slate-900'
                          : 'border-slate-200 bg-white text-slate-700 hover:bg-slate-50'
                      }`}
                    >
                      <div className="font-semibold">30s Clip</div>
                      <div className="text-[11px] text-slate-500">Lyria Clip · 6 cr</div>
                    </button>
                    <button
                      type="button"
                      onClick={() => setSongLength('full_track')}
                      className={`min-h-[42px] px-3 py-2 text-xs font-medium rounded-lg border text-left transition-colors ${
                        songLength === 'full_track'
                          ? 'border-[#2563EB] bg-blue-50/70 text-slate-900'
                          : 'border-slate-200 bg-white text-slate-700 hover:bg-slate-50'
                      }`}
                    >
                      <div className="font-semibold">Full Song</div>
                      <div className="text-[11px] text-slate-500">Lyria Pro · 12 cr</div>
                    </button>
                  </div>
                </div>

                <div>
                  <label className="block text-xs font-medium text-slate-700 mb-1.5">
                    Musical Style Override (Optional)
                  </label>
                  <input
                    type="text"
                    value={musicStyleOverride}
                    onChange={(e) => setMusicStyleOverride(e.target.value)}
                    placeholder="e.g., Upbeat ukulele, soft xylophone, cheerful kids vocals..."
                    className="w-full min-h-[42px] px-3 py-2 text-xs bg-white border border-slate-200 rounded-lg focus:outline-none focus:border-[#2563EB]"
                  />
                </div>
              </div>

              <button
                type="button"
                disabled={isGeneratingAudio || !scriptText.trim()}
                onClick={() =>
                  onGenerateSongFromLyrics({
                    songLength,
                    musicStyle: musicStyleOverride.trim() || undefined,
                  })
                }
                className="w-full min-h-[46px] px-5 py-2.5 text-sm font-semibold text-white bg-[#0F172A] hover:bg-slate-800 disabled:bg-slate-300 rounded-xl transition-colors flex items-center justify-center gap-2"
              >
                {isGeneratingAudio ? (
                  <Loader2 className="w-4 h-4 animate-spin" />
                ) : (
                  <Wand2 className="w-4 h-4" />
                )}
                <span>
                  {isGeneratingAudio
                    ? 'Composing Song with Lyria...'
                    : audio
                      ? `Regenerate Song from Lyrics (${songLength === 'full_track' ? 12 : 6} cr)`
                      : `Generate Song from Lyrics (${songLength === 'full_track' ? 12 : 6} cr)`}
                </span>
              </button>

              {audio && (
                <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3 px-4 py-3 rounded-xl bg-slate-50 border border-slate-200">
                  <div className="flex items-center gap-2.5 min-w-0">
                    <FileAudio className="w-4 h-4 text-[#2563EB] shrink-0" />
                    <div className="min-w-0">
                      <div className="text-xs font-semibold text-slate-900 truncate">
                        {audio.originalName}
                      </div>
                      <div className="text-[11px] text-slate-500 font-mono tabular-nums">
                        Duration {formatTimecode(audio.durationSec)} · {audio.sampleRate || 44100} Hz
                      </div>
                    </div>
                  </div>
                  <audio src={audio.url} controls className="h-10 w-full sm:w-[250px]" />
                </div>
              )}
            </div>
          ) : (
            /* STORY SCRIPT & VOICE-OVER FLOW -> GENERATE VOICE-OVER VIA GEMINI 3.8 TTS */
            <div className="bg-white border border-slate-200 rounded-xl p-5 sm:p-6 space-y-4">
              <div className="flex flex-wrap items-start justify-between gap-2">
                <div>
                  <h2 className="text-base font-semibold text-slate-900 flex items-center gap-2">
                    <Mic className="w-4 h-4 text-[#2563EB]" />
                    <span>3. Generate Voice-Over from Story Script (Story Flow)</span>
                  </h2>
                  <p className="text-xs text-slate-500 mt-0.5">
                    Convert your story script into a warm narrated or multi-speaker voice-over using Gemini 3.8 TTS. Exact spoken duration drives scene timings.
                  </p>
                </div>
                {audio && (
                  <span className="text-xs font-mono tabular-nums text-emerald-700 font-medium whitespace-nowrap">
                    {formatTimecode(audio.durationSec)} voice-over ready
                  </span>
                )}
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
                <div>
                  <label className="block text-xs font-medium text-slate-700 mb-1.5">
                    Narrator / Lead Voice
                  </label>
                  <select
                    value={primaryVoice}
                    onChange={(e) => setPrimaryVoice(e.target.value)}
                    className="w-full min-h-[40px] px-3 py-2 text-xs bg-white border border-slate-200 rounded-lg focus:outline-none focus:border-[#2563EB]"
                  >
                    {TTS_VOICES.map((v) => (
                      <option key={v.id} value={v.id}>
                        {v.label}
                      </option>
                    ))}
                  </select>
                </div>

                <div>
                  <label className="block text-xs font-medium text-slate-700 mb-1.5">
                    Character Dialogue Voice
                  </label>
                  <select
                    value={secondaryVoice}
                    disabled={!multiSpeaker}
                    onChange={(e) => setSecondaryVoice(e.target.value)}
                    className="w-full min-h-[40px] px-3 py-2 text-xs bg-white border border-slate-200 rounded-lg focus:outline-none focus:border-[#2563EB] disabled:bg-slate-50 disabled:text-slate-400"
                  >
                    {TTS_VOICES.map((v) => (
                      <option key={v.id} value={v.id}>
                        {v.label}
                      </option>
                    ))}
                  </select>
                </div>

                <div>
                  <label className="block text-xs font-medium text-slate-700 mb-1.5">
                    Speaker Mode
                  </label>
                  <button
                    type="button"
                    onClick={() => setMultiSpeaker((prev) => !prev)}
                    className={`w-full min-h-[40px] px-3 py-2 text-xs font-medium rounded-lg border text-left transition-colors ${
                      multiSpeaker
                        ? 'border-[#2563EB] bg-blue-50/70 text-slate-900'
                        : 'border-slate-200 bg-white text-slate-700 hover:bg-slate-50'
                    }`}
                  >
                    {multiSpeaker
                      ? 'Multi-Speaker (Narrator + Character · 4 cr)'
                      : 'Single Narrator Voice (2 cr)'}
                  </button>
                </div>
              </div>

              <div>
                <label className="block text-xs font-medium text-slate-700 mb-1.5">
                  Narration Tone &amp; Pacing (Optional)
                </label>
                <input
                  type="text"
                  value={narrationStyleOverride}
                  onChange={(e) => setNarrationStyleOverride(e.target.value)}
                  placeholder="e.g., Gentle bedtime storybook narrator, warm wonder, unhurried pauses between scenes..."
                  className="w-full min-h-[40px] px-3 py-2 text-xs bg-white border border-slate-200 rounded-lg focus:outline-none focus:border-[#2563EB]"
                />
              </div>

              <button
                type="button"
                disabled={isGeneratingAudio || !scriptText.trim()}
                onClick={() =>
                  onGenerateVoiceOverFromScript({
                    voiceName: primaryVoice,
                    secondaryVoiceName: secondaryVoice,
                    narrationStyle: narrationStyleOverride.trim() || undefined,
                    multiSpeaker,
                  })
                }
                className="w-full min-h-[46px] px-5 py-2.5 text-sm font-semibold text-white bg-[#0F172A] hover:bg-slate-800 disabled:bg-slate-300 rounded-xl transition-colors flex items-center justify-center gap-2"
              >
                {isGeneratingAudio ? (
                  <Loader2 className="w-4 h-4 animate-spin" />
                ) : (
                  <Mic className="w-4 h-4" />
                )}
                <span>
                  {isGeneratingAudio
                    ? 'Generating Voice-Over with Gemini TTS...'
                    : audio
                      ? `Regenerate Voice-Over (${multiSpeaker ? 4 : 2} cr)`
                      : `Generate Voice-Over from Story Script (${multiSpeaker ? 4 : 2} cr)`}
                </span>
              </button>

              {audio && (
                <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3 px-4 py-3 rounded-xl bg-slate-50 border border-slate-200">
                  <div className="flex items-center gap-2.5 min-w-0">
                    <FileAudio className="w-4 h-4 text-[#2563EB] shrink-0" />
                    <div className="min-w-0">
                      <div className="text-xs font-semibold text-slate-900 truncate">
                        {audio.originalName}
                      </div>
                      <div className="text-[11px] text-slate-500 font-mono tabular-nums">
                        Duration {formatTimecode(audio.durationSec)} · {audio.sampleRate || 24000} Hz
                      </div>
                    </div>
                  </div>
                  <audio src={audio.url} controls className="h-10 w-full sm:w-[250px]" />
                </div>
              )}
            </div>
          )}
        </>
      )}

      {/* ===================================================================== */}
      {/* ENTRY 2: UPLOAD EXISTING SONG -> TRANSCRIBE WITH DURATIONS (SONG ONLY)*/}
      {/* ===================================================================== */}
      {entryMethod === 'from_song' && (
        <div className="bg-white border border-slate-200 rounded-xl p-5 sm:p-6 space-y-4">
          <div className="flex flex-wrap items-start justify-between gap-2">
            <div>
              <h2 className="text-base font-semibold text-slate-900 flex items-center gap-2">
                <Music className="w-4 h-4 text-[#2563EB]" />
                <span>2. Upload Song &amp; Transcribe with Durations (Song &amp; Lyrics Flow)</span>
              </h2>
              <p className="text-xs text-slate-500 mt-0.5">
                Upload your finished song to transcribe lyrics with exact timestamps and durations. Story script extraction from voice-over is not supported in this flow.
              </p>
            </div>
            {audio && (
              <span className="text-xs font-mono tabular-nums text-emerald-700 font-medium whitespace-nowrap">
                {formatTimecode(audio.durationSec)} ready
              </span>
            )}
          </div>

          <label className="flex flex-col items-center justify-center border border-dashed border-slate-300 hover:border-[#2563EB] bg-slate-50/70 rounded-xl p-6 sm:p-7 cursor-pointer transition-colors text-center">
            <Upload className="w-6 h-6 text-slate-400 mb-2" />
            <span className="text-sm font-semibold text-slate-800">
              {uploadingAudio
                ? 'Inspecting song duration via FFprobe...'
                : audio
                  ? `Replace Song (${audio.originalName})`
                  : 'Upload Song Audio (MP3, WAV, M4A, OGG)'}
            </span>
            <span className="text-xs text-slate-500 mt-1">
              Exact song duration analyzed locally on upload (0 credits)
            </span>
            <input
              type="file"
              accept="audio/*"
              className="hidden"
              onChange={(e) => void onUploadSongFile(e.target.files?.[0] || null)}
            />
          </label>

          {audio && (
            <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3 px-4 py-3 rounded-xl bg-slate-50 border border-slate-200">
              <div className="flex items-center gap-2.5 min-w-0">
                <FileAudio className="w-4 h-4 text-[#2563EB] shrink-0" />
                <div className="min-w-0">
                  <div className="text-xs font-semibold text-slate-900 truncate">
                    {audio.originalName}
                  </div>
                  <div className="text-[11px] text-slate-500 font-mono tabular-nums">
                    Duration {formatTimecode(audio.durationSec)} · {audio.sampleRate || 44100} Hz
                  </div>
                </div>
              </div>
              <audio src={audio.url} controls className="h-10 w-full sm:w-[250px]" />
            </div>
          )}

          <button
            type="button"
            disabled={isTranscribingSong || !audio}
            onClick={onTranscribeUploadedSong}
            className="w-full min-h-[46px] px-5 py-2.5 text-sm font-semibold text-white bg-[#0F172A] hover:bg-slate-800 disabled:bg-slate-300 rounded-xl transition-colors flex items-center justify-center gap-2"
          >
            {isTranscribingSong ? (
              <Loader2 className="w-4 h-4 animate-spin" />
            ) : (
              <Sparkles className="w-4 h-4" />
            )}
            <span>
              {isTranscribingSong
                ? 'Transcribing Song & Aligning Durations...'
                : transcriptText.trim()
                  ? 'Re-Transcribe Song with Durations (2 cr)'
                  : 'Transcribe Song with Durations (2 cr)'}
            </span>
          </button>

          {inlineNotice && (
            <div
              className={`rounded-lg border px-3.5 py-2.5 text-xs leading-relaxed ${
                inlineNotice.type === 'error'
                  ? 'bg-red-50 border-red-200 text-red-700'
                  : inlineNotice.type === 'success'
                    ? 'bg-emerald-50 border-emerald-200 text-emerald-800'
                    : 'bg-blue-50 border-blue-200 text-blue-800'
              }`}
            >
              {inlineNotice.message}
            </div>
          )}

          {/* Editable Timed Lyrics Transcript */}
          <div className="space-y-1.5">
            <div className="flex items-center justify-between text-[11px] text-slate-500">
              <span>Timestamped Lyrics Transcription (editable before recommending scenes)</span>
              <span className="font-mono tabular-nums">{transcriptText.length} / 12000</span>
            </div>
            <textarea
              rows={7}
              value={transcriptText}
              onChange={(e) => onChangeTranscriptText(e.target.value.slice(0, 12000))}
              placeholder="Click 'Transcribe Song with Durations' above to extract timed lyrics [MM:SS - MM:SS] from your song..."
              className="w-full px-3.5 py-2.5 text-xs font-mono text-slate-800 bg-white border border-slate-200 rounded-xl focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB] leading-relaxed"
            />
          </div>

          {castCharacters.length > 0 && (
            <p className="text-xs text-slate-500">
              Your selected cast ({castCharacters.map((c) => c.name).join(', ')}) will be paired with this timed song transcription when recommending scenes below.
            </p>
          )}
        </div>
      )}
    </div>
  );
};
