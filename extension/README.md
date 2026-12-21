# Castiron Recipe Clipper — Browser Extension

A Manifest V3 browser extension for Chrome, Edge, Firefox, and Brave that extracts recipes directly from any web page and syncs them to your Castiron Recipe Box.

---

## Features

- **Schema.org / JSON-LD / Microdata DOM Extractor:** Parses Schema.org `@type: "Recipe"` graph structures, HowToStep / HowToSection headings, ingredients, timings, and metadata directly from the active tab.
- **OpenGraph & DOM Fallback:** Gracefully falls back to OpenGraph meta tags and recipe DOM selector heuristics if microdata is missing.
- **Interactive Preview & Edit Form:** Preview extracted title, servings, prep time, cook time, ingredients, and instructions before saving.
- **Direct Edge Sync Dispatch:** Sends structured recipe mutations directly to the Castiron Edge API (`POST /api/sync`) using your household ID and session JWT token.

---

## Installation & Setup

### Chrome / Edge / Brave

1. Open extension manager (`chrome://extensions` or `edge://extensions`).
2. Enable **Developer mode** toggle in the top right.
3. Click **Load unpacked** and select the `extension/` directory in this repository.

### Firefox

1. Open `about:debugging#/runtime/this-firefox`.
2. Click **Load Temporary Add-on…**.
3. Select `extension/manifest.json`.

---

## Configuration

1. Click the **Castiron Clipper** icon in your browser toolbar.
2. Tap the **⚙️ Settings** icon in the popup header.
3. Enter your **Sync API Endpoint** (`https://castironapp.vercel.app/api/sync`), **Session Auth Token** (if sync authentication is configured), and **Household ID** (defaults to `default-household`).
4. Click **Save Settings**.
