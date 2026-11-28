# Implementation Plan: Replace Neovim with Comprehensive Helix Presets

**Goal:** Remove Neovim and replace it with an exhaustive, 10-subcategory preset for Helix Editor in `keybinds/presets.luau`, the active `custom_keybinds.json` state, documentation, translations, and unit tests.

**Architecture:**
- `keybinds/presets.luau`: Luau module exposing `presets.defaultJson`, which contains the default JSON structure with `apps`. The Neovim app entry will be replaced with a 10-subcategory Helix entry (~110 bindings).
- `~/.local/state/noctalia/plugins/data/rigelyon/keybinds/custom_keybinds.json`: The live state file read by Noctalia. Neovim entry will be replaced with Helix so live panels render Helix immediately.
- `keybinds/README.md`, `translations/en.json`, `translations/id.json`: Update documentation and placeholders mentioning Neovim to Helix.
- `tests/test_keybinds_parser.py`: Unit test verifying Helix sequences (`Space f`, `g d`, `CTRL + w, v`, `m s`).

---

### Task 1: Update Tests for Helix Keybinding Sequences

**Files:**
- Modify: `tests/test_keybinds_parser.py`

**Steps:**
1. Add test `test_parse_key_tokens_helix` testing `"Space f"`, `"g d"`, `"CTRL + w, v"`, and `"m s"`.
2. Update/keep `test_parse_key_tokens_neovim` or generalize to sequential tokens.
3. Run `distrobox enter my-distrobox -- pytest tests/test_keybinds_parser.py` to ensure it passes.

---

### Task 2: Replace Neovim with Comprehensive Helix Presets in `presets.luau`

**Files:**
- Modify: `keybinds/presets.luau`

**Steps:**
1. Replace the `"Neovim"` object in `presets.defaultJson` with the comprehensive 10-subcategory `"Helix"` object.
2. Verify JSON validity of `presets.defaultJson` using python snippet `json.loads`.
3. Run `distrobox enter my-distrobox -- pytest tests/test_keybinds*.py`.

---

### Task 3: Update Live User State `custom_keybinds.json`

**Files:**
- Modify: `/home/rigelyon/.local/state/noctalia/plugins/data/rigelyon/keybinds/custom_keybinds.json`

**Steps:**
1. Read existing `custom_keybinds.json` and replace the app entry with `"name": "Neovim"` by the new `"Helix"` structure.
2. Validate JSON syntax and structure.
3. Verify file is formatted cleanly.

---

### Task 4: Update Documentation and Translations

**Files:**
- Modify: `keybinds/README.md`
- Modify: `keybinds/translations/en.json`
- Modify: `keybinds/translations/id.json`

**Steps:**
1. Update `keybinds/README.md` to reference Helix instead of Neovim.
2. Update `keybinds/translations/en.json` and `id.json` placeholder text `modal.app_placeholder` and `modal.key_placeholder`.
3. Run `distrobox enter my-distrobox -- pytest tests/test_keybinds*.py` to verify all tests pass.

---

### Task 5: Final Verification

**Steps:**
1. Run all keybinds unit tests: `distrobox enter my-distrobox -- pytest tests/test_keybinds*.py`.
2. Confirm git diff shows clean replacements with no leftover Neovim references in `keybinds/`.
