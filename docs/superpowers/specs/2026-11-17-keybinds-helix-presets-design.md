# Design Specification: Helix Editor Comprehensive Presets for Keybinds Plugin

- **Date:** 2026-11-17
- **Author:** Antigravity agent & rigelyon
- **Status:** Approved
- **Topic:** Replace Neovim preset with exhaustive Helix Editor presets in Keybinds plugin

---

## 1. Problem Statement & Motivation

The Noctalia `keybinds` cheatsheet plugin historically shipped with a sparse 7-key preset for Neovim under `keybinds/presets.luau` and seeded into `custom_keybinds.json`. The user requested to completely remove Neovim and replace it with a comprehensive preset for **Helix Editor** (`https://helix-editor.com`).

Helix is a modern modal editor with a selection-first paradigm (selection -> action), rich Tree-sitter and LSP integration, multiple cursors, and structured modal namespaces (`g` for goto, `Space` for pickers/LSP, `m` for match/surround, `z` for view, `CTRL + w` for windows, `:` for commands). A truly useful cheatsheet must cover not just basic motions, but all standard modal operations, multi-cursor actions, shell pipes, registers, pickers, and window splits.

---

## 2. Goals & Scope

### Goals
- **Exhaustive Helix Preset:** Define a rich, categorized preset of ~110 standard Helix keybindings covering all core workflows.
- **Clean Subcategories:** Organize bindings into 10 intuitive subcategories with appropriate Lucide icons:
  1. `Movement & Navigation` (`arrow-right`)
  2. `Changes & Editing` (`edit`)
  3. `Selection & Multi-Cursor` (`layers`)
  4. `Search & Regex` (`search`)
  5. `Goto Mode (g)` (`compass`)
  6. `Space / Picker & LSP` (`sparkles`)
  7. `Match & Text Objects (m)` (`braces`)
  8. `Windows & Splits (Ctrl+w)` (`app-window`)
  9. `View & Scrolling (z)` (`eye`)
  10. `Registers, Shell & Commands (:)` (`terminal`)
- **Preset File Updates:** Replace Neovim with Helix in `keybinds/presets.luau`.
- **Active State Updates:** Update `~/.local/state/noctalia/plugins/data/rigelyon/keybinds/custom_keybinds.json` so the running Noctalia panel reflects Helix immediately without requiring manual configuration wipes.
- **Documentation & Translations:** Update `keybinds/README.md`, `translations/en.json`, and `translations/id.json` references from Neovim to Helix.
- **Test Integrity:** Update unit tests in `tests/test_keybinds_parser.py` to validate Helix sequential keybinding parsing while maintaining 100% test pass rate for all keybinds test suites.

### Non-Goals
- Modifying the underlying parser or Noctalia core runtime logic (the existing chord/sequence parser already handles space-separated and chorded tokens like `"Space f"`, `"g d"`, `"CTRL + w, v"`).
- Altering other app presets (Kitty, Shell / CLI, Tmux).

---

## 3. Detailed Helix Preset Structure

```json
{
  "name": "Helix",
  "icon": "code",
  "subcategories": [
    {
      "name": "Movement & Navigation",
      "icon": "arrow-right",
      "binds": [
        { "keys": "h", "description": "Move Left" },
        { "keys": "j", "description": "Move Down" },
        { "keys": "k", "description": "Move Up" },
        { "keys": "l", "description": "Move Right" },
        { "keys": "w", "description": "Move Next Word Start" },
        { "keys": "b", "description": "Move Previous Word Start" },
        { "keys": "e", "description": "Move Next Word End" },
        { "keys": "W", "description": "Move Next WORD Start" },
        { "keys": "B", "description": "Move Previous WORD Start" },
        { "keys": "E", "description": "Move Next WORD End" },
        { "keys": "t", "description": "Find Till Character Forward" },
        { "keys": "f", "description": "Find Character Forward" },
        { "keys": "T", "description": "Find Till Character Backward" },
        { "keys": "F", "description": "Find Character Backward" },
        { "keys": "CTRL + D", "description": "Scroll Half Page Down" },
        { "keys": "CTRL + U", "description": "Scroll Half Page Up" },
        { "keys": "CTRL + F", "description": "Scroll Full Page Down" },
        { "keys": "CTRL + B", "description": "Scroll Full Page Up" },
        { "keys": "CTRL + O", "description": "Jump Backward in Jump List" },
        { "keys": "CTRL + I", "description": "Jump Forward in Jump List" },
        { "keys": "CTRL + S", "description": "Save Selection to Jump List" },
        { "keys": "v", "description": "Toggle Select / Extend Mode" }
      ]
    },
    {
      "name": "Changes & Editing",
      "icon": "edit",
      "binds": [
        { "keys": "i", "description": "Insert Before Selection" },
        { "keys": "a", "description": "Append After Selection" },
        { "keys": "I", "description": "Insert at Line Start" },
        { "keys": "A", "description": "Append at Line End" },
        { "keys": "o", "description": "Open Line Below" },
        { "keys": "O", "description": "Open Line Above" },
        { "keys": "d", "description": "Delete Selection (Yank to Register)" },
        { "keys": "Alt + d", "description": "Delete Selection Without Yanking" },
        { "keys": "c", "description": "Change Selection (Delete & Insert)" },
        { "keys": "Alt + c", "description": "Change Selection Without Yanking" },
        { "keys": "y", "description": "Yank Selection to Register" },
        { "keys": "p", "description": "Paste After Selection" },
        { "keys": "P", "description": "Paste Before Selection" },
        { "keys": "r", "description": "Replace Single Character" },
        { "keys": "R", "description": "Replace Selection with Yanked Text" },
        { "keys": "~", "description": "Switch Case of Selection" },
        { "keys": "`", "description": "Set Selection to Lowercase" },
        { "keys": "Alt + .", "description": "Repeat Last Insert" },
        { "keys": "u", "description": "Undo Change" },
        { "keys": "U", "description": "Redo Change" },
        { "keys": "Alt + u", "description": "Earlier in Undo History" },
        { "keys": "Alt + U", "description": "Later in Undo History" },
        { "keys": ">", "description": "Indent Selection" },
        { "keys": "<", "description": "Unindent Selection" },
        { "keys": "=", "description": "Format / Auto-Indent Selection" },
        { "keys": "CTRL + C", "description": "Toggle Line Comment" }
      ]
    },
    {
      "name": "Selection & Multi-Cursor",
      "icon": "layers",
      "binds": [
        { "keys": "x", "description": "Select Line / Extend Selection" },
        { "keys": "X", "description": "Extend Line Backward" },
        { "keys": "Alt + x", "description": "Shrink Selection to Line Boundaries" },
        { "keys": "s", "description": "Select Regex Matches in Selection" },
        { "keys": "S", "description": "Split Selection on Regex Matches" },
        { "keys": "Alt + s", "description": "Split Selection on Newlines" },
        { "keys": "C", "description": "Copy Selection to Next Line (Cursor Below)" },
        { "keys": "Alt + C", "description": "Copy Selection to Prev Line (Cursor Above)" },
        { "keys": ",", "description": "Keep Primary Selection (Remove Secondary)" },
        { "keys": "Alt + ,", "description": "Remove Primary Selection" },
        { "keys": ";", "description": "Collapse Selection to Single Cursor" },
        { "keys": "Alt + ;", "description": "Flip Selection Direction" },
        { "keys": "%", "description": "Select Entire Buffer" },
        { "keys": "(", "description": "Rotate Selection Contents Backward" },
        { "keys": ")", "description": "Rotate Selection Contents Forward" },
        { "keys": "Alt + (", "description": "Cycle Main Selection Backward" },
        { "keys": "Alt + )", "description": "Cycle Main Selection Forward" },
        { "keys": "&", "description": "Align Selection Columns" },
        { "keys": "_", "description": "Trim Whitespace from Selections" },
        { "keys": "J", "description": "Join Lines Inside Selection" }
      ]
    },
    {
      "name": "Search & Regex",
      "icon": "search",
      "binds": [
        { "keys": "/", "description": "Search Regex Forward" },
        { "keys": "?", "description": "Search Regex Backward" },
        { "keys": "n", "description": "Next Search Match" },
        { "keys": "N", "description": "Previous Search Match" },
        { "keys": "*", "description": "Search Selection Forward" },
        { "keys": "Alt + *", "description": "Search Selection Backward" }
      ]
    },
    {
      "name": "Goto Mode (g)",
      "icon": "compass",
      "binds": [
        { "keys": "g d", "description": "Go to Definition" },
        { "keys": "g D", "description": "Go to Declaration" },
        { "keys": "g y", "description": "Go to Type Definition" },
        { "keys": "g r", "description": "Go to References" },
        { "keys": "g i", "description": "Go to Implementation" },
        { "keys": "g t", "description": "Go to Top of Buffer" },
        { "keys": "g e", "description": "Go to End of Buffer" },
        { "keys": "g h", "description": "Go to Line Start" },
        { "keys": "g l", "description": "Go to Line End" },
        { "keys": "g s", "description": "Go to First Non-Blank Character" },
        { "keys": "g a", "description": "Go to Alternate Buffer" },
        { "keys": "g m", "description": "Go to Matching Bracket" },
        { "keys": "g .", "description": "Go to Last Modification" },
        { "keys": "g j", "description": "Move Down Visual Line" },
        { "keys": "g k", "description": "Move Up Visual Line" }
      ]
    },
    {
      "name": "Space / Picker & LSP",
      "icon": "sparkles",
      "binds": [
        { "keys": "Space f", "description": "File Picker (Workspace)" },
        { "keys": "Space F", "description": "File Picker (Current Directory)" },
        { "keys": "Space b", "description": "Buffer Picker" },
        { "keys": "Space j", "description": "Jump List Picker" },
        { "keys": "Space g", "description": "Git Changed Files Picker" },
        { "keys": "Space s", "description": "Document Symbol Picker" },
        { "keys": "Space S", "description": "Workspace Symbol Picker" },
        { "keys": "Space d", "description": "Document Diagnostics Picker" },
        { "keys": "Space D", "description": "Workspace Diagnostics Picker" },
        { "keys": "Space /", "description": "Global Search (Live Grep)" },
        { "keys": "Space '", "description": "Resume Last Picker" },
        { "keys": "Space k", "description": "Hover Documentation" },
        { "keys": "Space a", "description": "Code Action" },
        { "keys": "Space r", "description": "Rename Symbol" },
        { "keys": "Space h", "description": "Select Syntax Node (Tree-sitter)" },
        { "keys": "Space y", "description": "Yank to System Clipboard" },
        { "keys": "Space Y", "description": "Yank All Selections to System Clipboard" },
        { "keys": "Space p", "description": "Paste System Clipboard After" },
        { "keys": "Space P", "description": "Paste System Clipboard Before" },
        { "keys": "Space R", "description": "Replace with System Clipboard" },
        { "keys": "Space ?", "description": "Command Palette & Keybind Help" }
      ]
    },
    {
      "name": "Match & Text Objects (m)",
      "icon": "braces",
      "binds": [
        { "keys": "m m", "description": "Jump to Matching Bracket" },
        { "keys": "m s", "description": "Surround Selection (Prompt Char)" },
        { "keys": "m r", "description": "Replace Surrounding Characters" },
        { "keys": "m d", "description": "Delete Surrounding Characters" },
        { "keys": "m i", "description": "Select Inside Text Object (e.g. miw, mi\")" },
        { "keys": "m a", "description": "Select Around Text Object (e.g. maw, ma\")" }
      ]
    },
    {
      "name": "Windows & Splits (Ctrl+w)",
      "icon": "app-window",
      "binds": [
        { "keys": "CTRL + w, v", "description": "Vertical Split" },
        { "keys": "CTRL + w, s", "description": "Horizontal Split" },
        { "keys": "CTRL + w, h", "description": "Focus Left Split" },
        { "keys": "CTRL + w, j", "description": "Focus Down Split" },
        { "keys": "CTRL + w, k", "description": "Focus Up Split" },
        { "keys": "CTRL + w, l", "description": "Focus Right Split" },
        { "keys": "CTRL + w, w", "description": "Focus Next Split" },
        { "keys": "CTRL + w, W", "description": "Focus Previous Split" },
        { "keys": "CTRL + w, H", "description": "Swap Split Left" },
        { "keys": "CTRL + w, J", "description": "Swap Split Down" },
        { "keys": "CTRL + w, K", "description": "Swap Split Up" },
        { "keys": "CTRL + w, L", "description": "Swap Split Right" },
        { "keys": "CTRL + w, q", "description": "Close Current Split" },
        { "keys": "CTRL + w, o", "description": "Close Other Splits (Only)" }
      ]
    },
    {
      "name": "View & Scrolling (z)",
      "icon": "eye",
      "binds": [
        { "keys": "z z", "description": "Center View Around Cursor" },
        { "keys": "z c", "description": "Center View Around Cursor" },
        { "keys": "z t", "description": "Align View to Top" },
        { "keys": "z b", "description": "Align View to Bottom" },
        { "keys": "z j", "description": "Scroll View Down 1 Line" },
        { "keys": "z k", "description": "Scroll View Up 1 Line" },
        { "keys": "CTRL + E", "description": "Scroll View Down" },
        { "keys": "CTRL + Y", "description": "Scroll View Up" }
      ]
    },
    {
      "name": "Registers, Shell & Commands (:)",
      "icon": "terminal",
      "binds": [
        { "keys": "\"", "description": "Select Register (e.g. \"+ or \"_)" },
        { "keys": "|", "description": "Pipe Selection Through Shell Command" },
        { "keys": "!", "description": "Run Shell Command & Insert Output" },
        { "keys": ":w", "description": "Save Buffer" },
        { "keys": ":q", "description": "Quit Window" },
        { "keys": ":wq", "description": "Save Buffer and Quit" },
        { "keys": ":q!", "description": "Force Quit Without Saving" },
        { "keys": ":bc", "description": "Close Current Buffer" },
        { "keys": ":bco", "description": "Close Other Buffers" },
        { "keys": ":bca", "description": "Close All Buffers" },
        { "keys": ":bn", "description": "Next Buffer" },
        { "keys": ":bp", "description": "Previous Buffer" },
        { "keys": ":format", "description": "Format Document via LSP" },
        { "keys": ":reload", "description": "Reload Buffer from Disk" },
        { "keys": ":theme", "description": "Switch Color Theme" },
        { "keys": ":config-open", "description": "Open Helix config.toml" },
        { "keys": ":config-reload", "description": "Reload Configuration" },
        { "keys": ":tutor", "description": "Open Interactive Tutor" }
      ]
    }
  ]
}
```

---

## 4. Verification Plan

1. **Unit Test Verification (`pytest tests/test_keybinds*.py`)**:
   - Verify `tests/test_keybinds_parser.py` passes with Helix sequence parsing.
   - Verify all 31+ keybinds unit tests pass without error.
2. **JSON Validation**:
   - Validate JSON syntax inside `keybinds/presets.luau` using python `json.loads`.
   - Validate JSON syntax in `~/.local/state/noctalia/plugins/data/rigelyon/keybinds/custom_keybinds.json`.
3. **Docs & Translation Check**:
   - Verify `keybinds/README.md` correctly lists Helix.
   - Verify `keybinds/translations/en.json` and `keybinds/translations/id.json` contain Helix references.
