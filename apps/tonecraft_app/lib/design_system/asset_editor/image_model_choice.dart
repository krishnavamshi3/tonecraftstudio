/// An image model the studio can generate character/location art with. Ids and
/// credit costs mirror the server catalog (`infrastructure/ai/models.py`).
class ImageModelChoice {
  const ImageModelChoice(this.id, this.label, this.credits1k);

  final String id;
  final String label;

  /// Credits for a 1K image (shown as a hint; the server is authoritative).
  final int credits1k;

  static const flashLite = ImageModelChoice(
    'gemini-3.1-flash-lite-image',
    'Flash Lite — fast',
    3,
  );
  static const pro = ImageModelChoice(
    'gemini-3-pro-image',
    'Pro — detailed',
    5,
  );
  static const nanoBanana = ImageModelChoice(
    'gemini-nano-banana-3',
    'Nano Banana 3 — best',
    6,
  );

  static const all = [flashLite, pro, nanoBanana];

  static ImageModelChoice byId(String? id) =>
      all.firstWhere((m) => m.id == id, orElse: () => flashLite);
}
