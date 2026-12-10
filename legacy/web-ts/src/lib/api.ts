/**
 * Safely parses a JSON response from the backend API and surfaces a clear error
 * if an upstream proxy or server error ever returns HTML or plain text.
 */
export async function parseJsonResponse<T = Record<string, unknown>>(res: Response): Promise<T> {
  const contentType = res.headers.get('content-type') || '';
  const text = await res.text();

  if (contentType.includes('application/json')) {
    try {
      const parsed = JSON.parse(text) as T & { error?: string };
      if (!res.ok) {
        throw new Error(parsed.error || `Request failed with status ${res.status}.`);
      }
      return parsed;
    } catch (err) {
      if (err instanceof SyntaxError) {
        throw new Error(`Server returned invalid JSON (status ${res.status}). Please try again.`);
      }
      throw err;
    }
  }

  // Handle non-JSON responses (HTML error pages, proxy timeouts, etc.)
  const trimmed = text.trim();
  if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
    try {
      const parsed = JSON.parse(trimmed) as T & { error?: string };
      if (!res.ok) {
        throw new Error(parsed.error || `Request failed with status ${res.status}.`);
      }
      return parsed;
    } catch {
      // fall through to clear message
    }
  }

  if (res.status === 413) {
    throw new Error('Uploaded file is too large. Please use a smaller image (under 15 MB).');
  }
  throw new Error(
    `Studio server returned an unexpected response (HTTP ${res.status}). Please refresh the page and try again.`
  );
}

/**
 * Downscales very large images (>2 MB) client-side before upload so reference images
 * upload reliably without hitting proxy payload limits while staying crisp for AI generation.
 */
export async function optimizeImageForUpload(file: File): Promise<File> {
  if (file.size <= 2 * 1024 * 1024 || !file.type.startsWith('image/')) {
    return file;
  }

  try {
    const imgUrl = URL.createObjectURL(file);
    const img = await new Promise<HTMLImageElement>((resolve, reject) => {
      const el = new Image();
      el.onload = () => resolve(el);
      el.onerror = reject;
      el.src = imgUrl;
    });
    URL.revokeObjectURL(imgUrl);

    const maxDim = 1400;
    const scale = Math.min(1, maxDim / Math.max(img.width || 1, img.height || 1));
    const targetW = Math.max(1, Math.round(img.width * scale));
    const targetH = Math.max(1, Math.round(img.height * scale));

    const canvas = document.createElement('canvas');
    canvas.width = targetW;
    canvas.height = targetH;
    const ctx = canvas.getContext('2d');
    if (!ctx) return file;
    ctx.drawImage(img, 0, 0, targetW, targetH);

    const blob = await new Promise<Blob | null>((resolve) =>
      canvas.toBlob(resolve, 'image/jpeg', 0.9)
    );
    if (!blob) return file;

    const baseName = file.name.replace(/\.[^.]+$/, '') || 'character';
    return new File([blob], `${baseName}.jpg`, { type: 'image/jpeg' });
  } catch {
    return file;
  }
}
