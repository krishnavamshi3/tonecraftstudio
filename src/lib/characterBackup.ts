import type { CharacterProfile } from '../types';
import { parseJsonResponse } from './api';

export interface PortableCharacterBackupItem {
  id: string;
  name: string;
  role: CharacterProfile['role'];
  source: CharacterProfile['source'];
  styleDna: string;
  lipSyncStyle: string;
  accentColor: string;
  referenceImages: string[];
  embeddedImages?: string[]; // Portable base64 data URLs for offline/cross-deployment restore
  usedInProjects: number;
  projectId?: string | null;
  createdAt: string;
}

export interface CharacterVaultBackupFile {
  schema: 'tonecraft-character-vault' | 'vamshistudio-character-vault' | 'lullabycut-character-vault';
  version: 1;
  exportedAt: string;
  characters: PortableCharacterBackupItem[];
}

async function urlToCompactDataUrl(url: string): Promise<string | null> {
  try {
    const res = await fetch(url);
    if (!res.ok) return null;
    const blob = await res.blob();
    if (!blob.type.startsWith('image/')) return null;

    // Keep backup file compact (~max 900px JPEG)
    const objUrl = URL.createObjectURL(blob);
    const img = await new Promise<HTMLImageElement>((resolve, reject) => {
      const el = new Image();
      el.onload = () => resolve(el);
      el.onerror = reject;
      el.src = objUrl;
    });
    URL.revokeObjectURL(objUrl);

    const maxDim = 900;
    const scale = Math.min(1, maxDim / Math.max(img.width || 1, img.height || 1));
    const canvas = document.createElement('canvas');
    canvas.width = Math.max(1, Math.round(img.width * scale));
    canvas.height = Math.max(1, Math.round(img.height * scale));
    const ctx = canvas.getContext('2d');
    if (!ctx) return null;
    ctx.drawImage(img, 0, 0, canvas.width, canvas.height);
    return canvas.toDataURL('image/jpeg', 0.85);
  } catch {
    return null;
  }
}

function dataUrlToFile(dataUrl: string, filename: string): File | null {
  try {
    const [meta, base64] = dataUrl.split(',');
    if (!meta || !base64) return null;
    const mimeMatch = meta.match(/data:([^;]+);base64/);
    const mime = mimeMatch ? mimeMatch[1] : 'image/jpeg';
    const binary = atob(base64);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) {
      bytes[i] = binary.charCodeAt(i);
    }
    return new File([bytes], filename, { type: mime });
  } catch {
    return null;
  }
}

/**
 * One-click export of the entire reusable Character Vault to a portable JSON backup file
 * (including compact embedded portraits so it restores cleanly across any deployment).
 */
export async function exportCharacterVaultBackup(characters: CharacterProfile[]): Promise<void> {
  const portable: PortableCharacterBackupItem[] = [];

  for (const ch of characters) {
    const embedded: string[] = [];
    for (const imgUrl of ch.referenceImages.slice(0, 3)) {
      const dataUrl = await urlToCompactDataUrl(imgUrl);
      if (dataUrl) embedded.push(dataUrl);
    }
    portable.push({
      id: ch.id,
      name: ch.name,
      role: ch.role,
      source: ch.source,
      styleDna: ch.styleDna,
      lipSyncStyle: ch.lipSyncStyle,
      accentColor: ch.accentColor,
      referenceImages: ch.referenceImages,
      embeddedImages: embedded,
      usedInProjects: ch.usedInProjects,
      projectId: ch.projectId ?? null,
      createdAt: ch.createdAt,
    });
  }

  const payload: CharacterVaultBackupFile = {
    schema: 'tonecraft-character-vault',
    version: 1,
    exportedAt: new Date().toISOString(),
    characters: portable,
  };

  const blob = new Blob([JSON.stringify(payload, null, 2)], { type: 'application/json' });
  const downloadUrl = URL.createObjectURL(blob);
  const dateStamp = new Date().toISOString().slice(0, 10);
  const link = document.createElement('a');
  link.href = downloadUrl;
  link.download = `tonecraft-character-vault-${dateStamp}.json`;
  document.body.appendChild(link);
  link.click();
  document.body.removeChild(link);
  URL.revokeObjectURL(downloadUrl);
}

/**
 * One-click import of a Character Vault JSON backup file. Re-uploads any embedded portraits
 * to the studio server and returns the newly created/restored CharacterProfiles ready for Firestore sync.
 */
export async function importCharacterVaultBackup(file: File): Promise<CharacterProfile[]> {
  const text = await file.text();
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch {
    throw new Error('Selected file is not valid JSON.');
  }

  const rawItems: PortableCharacterBackupItem[] = Array.isArray(parsed)
    ? parsed
    : typeof parsed === 'object' &&
        parsed !== null &&
        Array.isArray((parsed as CharacterVaultBackupFile).characters)
      ? (parsed as CharacterVaultBackupFile).characters
      : [];

  if (rawItems.length === 0) {
    throw new Error('Backup file does not contain any character profiles.');
  }

  const restored: CharacterProfile[] = [];

  for (let i = 0; i < rawItems.length; i++) {
    const item = rawItems[i];
    if (!item?.name) continue;

    const imageFiles: File[] = [];
    if (Array.isArray(item.embeddedImages)) {
      item.embeddedImages.slice(0, 3).forEach((dataUrl, idx) => {
        const f = dataUrlToFile(dataUrl, `imported_${i}_${idx}.jpg`);
        if (f) imageFiles.push(f);
      });
    }

    let res: Response;
    if (imageFiles.length > 0) {
      const formData = new FormData();
      formData.append('name', String(item.name).slice(0, 120));
      formData.append('role', item.role || 'Co-Star');
      formData.append('styleDna', String(item.styleDna || '').slice(0, 2000));
      formData.append('lipSyncStyle', String(item.lipSyncStyle || '').slice(0, 600));
      formData.append('accentColor', String(item.accentColor || '#2563EB').slice(0, 24));
      formData.append('source', 'uploaded');
      imageFiles.forEach((f) => formData.append('images', f));

      res = await fetch('/api/characters', {
        method: 'POST',
        headers: { Accept: 'application/json' },
        body: formData,
      });
    } else {
      const fallbackUrl =
        Array.isArray(item.referenceImages) && item.referenceImages[0]?.startsWith('/src/assets/')
          ? item.referenceImages[0]
          : undefined;
      res = await fetch('/api/characters', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
        body: JSON.stringify({
          name: String(item.name).slice(0, 120),
          role: item.role || 'Co-Star',
          styleDna: String(item.styleDna || '').slice(0, 2000),
          lipSyncStyle: String(item.lipSyncStyle || '').slice(0, 600),
          accentColor: String(item.accentColor || '#2563EB').slice(0, 24),
          source: 'uploaded',
          existingImageUrl: fallbackUrl,
        }),
      });
    }

    const data = await parseJsonResponse<{ character?: CharacterProfile }>(res);
    if (data.character) {
      restored.push(data.character);
    }
  }

  return restored;
}
