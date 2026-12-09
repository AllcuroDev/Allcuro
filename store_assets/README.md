# Store assets

## Google Play (`play/`)
| App | Feature graphic (1024×500) | Phone screenshots (1080×1920) |
|---|---|---|
| Customer — Allcuro | `play/customer/feature_graphic_1024x500.png` | `play/customer/01…08_*.png` (framed with captions) |
| Partner — Allcuro Partner | `play/partner/feature_graphic_1024x500.png` | `play/partner/01…08_*.png` (framed with captions) |

- `plain/` — the same screens without the caption frame (1080×1920), if you prefer plain screenshots.
- `raw/` — the rendered screens (1080×2100) the frames and feature graphics are built from.
- Upload order in Play Console: 01 → 08. Play needs 2–8 phone screenshots; all 8 are within its limits (9:16, PNG).

All screens are the real app UI rendered with fake demo data (invented names, no real patients or numbers). Medicines is switched off in the customer app (`AppFeatures.medicines`) and doesn't appear.

## Regenerate
- Customer screenshots: `cd allcuro && test_store/run_store_screenshots.sh`
- Partner screenshots: `cd allcuro_partner && flutter test test_store/store_screenshots_test.dart --dart-define-from-file=test_store/store_defines.json && python3 test_store/make_store_images.py`
- Feature graphics (needs Python + Pillow):
  ```
  python3 store_assets/tools/feature_graphic.py store_assets/play/customer/raw/01_home.png store_assets/play/customer/feature_graphic_1024x500.png customer
  python3 store_assets/tools/feature_graphic.py store_assets/play/partner/raw/02_nurse_home.png store_assets/play/partner/feature_graphic_1024x500.png partner
  ```
