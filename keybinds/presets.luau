--!nonstrict
-- Default presets and starter template for custom keybinds.

local presets = {}

presets.defaultJson = [=[{
  "apps": [
    {
      "name": "Kitty Terminal",
      "icon": "terminal",
      "subcategories": [
        {
          "name": "Tabs & Windows",
          "icon": "app-window",
          "binds": [
            { "keys": ["CTRL", "SHIFT", "Enter"], "description": "New Window" },
            { "keys": ["CTRL", "SHIFT", "N"], "description": "New OS Window" },
            { "keys": ["CTRL", "SHIFT", "W"], "description": "Close Window" },
            { "keys": ["CTRL", "SHIFT", "]"], "description": "Next Window" },
            { "keys": ["CTRL", "SHIFT", "["], "description": "Previous Window" },
            { "keys": ["CTRL", "SHIFT", "F"], "description": "Move Window Forward" },
            { "keys": ["CTRL", "SHIFT", "B"], "description": "Move Window Backward" },
            { "keys": ["CTRL", "SHIFT", "`"], "description": "Move Window to Top" },
            { "keys": ["CTRL", "SHIFT", "R"], "description": "Resize Window" },
            { "keys": ["CTRL", "SHIFT", "F7"], "description": "Visually Focus Window" },
            { "keys": ["CTRL", "SHIFT", "F8"], "description": "Visually Swap Window" },
            { "keys": ["CTRL", "SHIFT", "1"], "description": "Focus Window 1" },
            { "keys": ["CTRL", "SHIFT", "2"], "description": "Focus Window 2" },
            { "keys": ["CTRL", "SHIFT", "T"], "description": "New Tab" },
            { "keys": ["CTRL", "SHIFT", "Q"], "description": "Close Tab" },
            { "keys": ["CTRL", "SHIFT", "Right"], "description": "Next Tab" },
            { "keys": ["CTRL", "SHIFT", "Left"], "description": "Previous Tab" },
            { "keys": ["CTRL", "SHIFT", "."], "description": "Move Tab Forward" },
            { "keys": ["CTRL", "SHIFT", ","], "description": "Move Tab Backward" },
            { "keys": ["CTRL", "SHIFT", "ALT", "T"], "description": "Set Tab Title" },
            { "keys": ["CTRL", "SHIFT", "L"], "description": "Next Layout" }
          ]
        },
        {
          "name": "Scrolling",
          "icon": "history",
          "binds": [
            { "keys": ["CTRL", "SHIFT", "Up"], "description": "Scroll Line Up" },
            { "keys": ["CTRL", "SHIFT", "Down"], "description": "Scroll Line Down" },
            { "keys": ["CTRL", "SHIFT", "Page_Up"], "description": "Scroll Page Up" },
            { "keys": ["CTRL", "SHIFT", "Page_Down"], "description": "Scroll Page Down" },
            { "keys": ["CTRL", "SHIFT", "Home"], "description": "Scroll to Top" },
            { "keys": ["CTRL", "SHIFT", "End"], "description": "Scroll to Bottom" },
            { "keys": ["CTRL", "SHIFT", "Z"], "description": "Previous Shell Prompt" },
            { "keys": ["CTRL", "SHIFT", "X"], "description": "Next Shell Prompt" },
            { "keys": ["CTRL", "SHIFT", "H"], "description": "Browse Scrollback in Less" },
            { "keys": ["CTRL", "SHIFT", "G"], "description": "Browse Last Command Output" },
            { "keys": ["CTRL", "SHIFT", "/"], "description": "Search Scrollback in Less" }
          ]
        },
        {
          "name": "Clipboard",
          "icon": "clipboard",
          "binds": [
            { "keys": ["CTRL", "SHIFT", "C"], "description": "Copy to Clipboard" },
            { "keys": ["CTRL", "SHIFT", "V"], "description": "Paste from Clipboard" },
            { "keys": ["CTRL", "SHIFT", "S"], "description": "Paste from Selection" },
            { "keys": ["CTRL", "SHIFT", "O"], "description": "Pass Selection to Program" }
          ]
        },
        {
          "name": "Font & Layout",
          "icon": "typography",
          "binds": [
            { "keys": ["CTRL", "SHIFT", "Equal"], "description": "Increase Font Size" },
            { "keys": ["CTRL", "SHIFT", "Minus"], "description": "Decrease Font Size" },
            { "keys": ["CTRL", "SHIFT", "Backspace"], "description": "Restore Font Size" },
            { "keys": ["CTRL", "SHIFT", "F11"], "description": "Toggle Fullscreen" },
            { "keys": ["CTRL", "SHIFT", "F10"], "description": "Toggle Maximized" },
            { "keys": ["CTRL", "SHIFT", "A > M"], "description": "Increase Background Opacity" },
            { "keys": ["CTRL", "SHIFT", "A > L"], "description": "Decrease Background Opacity" },
            { "keys": ["CTRL", "SHIFT", "A > 1"], "description": "Full Background Opacity" },
            { "keys": ["CTRL", "SHIFT", "A > D"], "description": "Reset Background Opacity" }
          ]
        },
        {
          "name": "Configuration & Tools",
          "icon": "settings",
          "binds": [
            { "keys": ["CTRL", "SHIFT", "F1"], "description": "Show Documentation" },
            { "keys": ["CTRL", "SHIFT", "F2"], "description": "Edit kitty.conf" },
            { "keys": ["CTRL", "SHIFT", "F3"], "description": "Open Command Palette" },
            { "keys": ["CTRL", "SHIFT", "F5"], "description": "Reload kitty.conf" },
            { "keys": ["CTRL", "SHIFT", "F6"], "description": "Debug kitty.conf" },
            { "keys": ["CTRL", "SHIFT", "Escape"], "description": "Open Kitty Shell" },
            { "keys": ["CTRL", "SHIFT", "U"], "description": "Input Unicode Character" },
            { "keys": ["CTRL", "SHIFT", "E"], "description": "Open URL in Web Browser" },
            { "keys": ["CTRL", "SHIFT", "Delete"], "description": "Reset Terminal" }
          ]
        }
      ]
    },
    {
      "name": "Shell / CLI",
      "icon": "terminal",
      "subcategories": [
        {
          "name": "Navigation",
          "icon": "arrow-right",
          "binds": [
            { "keys": ["CTRL", "A"], "description": "Move to Start of Line" },
            { "keys": ["CTRL", "E"], "description": "Move to End of Line" },
            { "keys": ["CTRL", "F"], "description": "Move Forward 1 Character" },
            { "keys": ["CTRL", "B"], "description": "Move Backward 1 Character" },
            { "keys": ["ALT", "F"], "description": "Move Forward 1 Word" },
            { "keys": ["ALT", "B"], "description": "Move Backward 1 Word" },
            { "keys": ["CTRL", "X", "X"], "description": "Toggle Cursor & Line Start" }
          ]
        },
        {
          "name": "History & Search",
          "icon": "history",
          "binds": [
            { "keys": ["CTRL", "R"], "description": "Search History (Reverse)" },
            { "keys": ["CTRL", "S"], "description": "Search History Forward" },
            { "keys": ["CTRL", "G"], "description": "Abort History Search" },
            { "keys": ["CTRL", "P"], "description": "Previous Command (History Up)" },
            { "keys": ["CTRL", "N"], "description": "Next Command (History Down)" },
            { "keys": ["ALT", "."], "description": "Insert Last Argument of Prev Command" }
          ]
        },
        {
          "name": "Line Editing",
          "icon": "edit",
          "binds": [
            { "keys": ["CTRL", "U"], "description": "Delete to Start of Line" },
            { "keys": ["CTRL", "K"], "description": "Delete to End of Line" },
            { "keys": ["CTRL", "W"], "description": "Delete Word Before Cursor" },
            { "keys": ["ALT", "D"], "description": "Delete Word After Cursor" },
            { "keys": ["ALT", "Backspace"], "description": "Delete Word Before Cursor" },
            { "keys": ["CTRL", "Y"], "description": "Paste (Yank) Last Deleted Text" },
            { "keys": ["CTRL", "T"], "description": "Swap Previous Two Characters" },
            { "keys": ["ALT", "T"], "description": "Swap Previous Two Words" },
            { "keys": ["ALT", "U"], "description": "Uppercase Word After Cursor" },
            { "keys": ["ALT", "L"], "description": "Lowercase Word After Cursor" },
            { "keys": ["ALT", "C"], "description": "Capitalize Word After Cursor" },
            { "keys": ["CTRL", "_"], "description": "Undo Last Edit" }
          ]
        },
        {
          "name": "Process Control",
          "icon": "player-stop",
          "binds": [
            { "keys": ["CTRL", "C"], "description": "Interrupt / Cancel Process (SIGINT)" },
            { "keys": ["CTRL", "Z"], "description": "Suspend Process to Background (SIGTSTP)" },
            { "keys": ["CTRL", "D"], "description": "Exit Shell / EOF" },
            { "keys": ["CTRL", "\\"], "description": "Quit with Core Dump (SIGQUIT)" }
          ]
        },
        {
          "name": "Screen & Output",
          "icon": "terminal",
          "binds": [
            { "keys": ["CTRL", "L"], "description": "Clear Terminal Screen" },
            { "keys": ["CTRL", "S"], "description": "Pause Terminal Output (XOFF)" },
            { "keys": ["CTRL", "Q"], "description": "Resume Terminal Output (XON)" }
          ]
        },
        {
          "name": "Terminal Emulator (General)",
          "icon": "app-window",
          "binds": [
            { "keys": ["CTRL", "SHIFT", "C"], "description": "Copy to Clipboard" },
            { "keys": ["CTRL", "SHIFT", "V"], "description": "Paste from Clipboard" },
            { "keys": ["CTRL", "SHIFT", "T"], "description": "New Tab" },
            { "keys": ["CTRL", "SHIFT", "W"], "description": "Close Tab" },
            { "keys": ["CTRL", "SHIFT", "N"], "description": "New Window" },
            { "keys": ["CTRL", "SHIFT", "Q"], "description": "Close Window / Exit" },
            { "keys": ["CTRL", "SHIFT", "F"], "description": "Find / Search in Terminal" },
            { "keys": ["CTRL", "SHIFT", "+"], "description": "Zoom In" },
            { "keys": ["CTRL", "-"], "description": "Zoom Out" },
            { "keys": ["CTRL", "0"], "description": "Reset Zoom" },
            { "keys": ["F11"], "description": "Toggle Fullscreen" }
          ]
        }
      ]
    },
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
    },
    {
      "name": "Tmux",
      "icon": "terminal",
      "subcategories": [
        {
          "name": "General & Sessions",
          "icon": "settings",
          "binds": [
            { "keys": "CTRL + A", "description": "Prefix Trigger" },
            { "keys": "CTRL + A, D", "description": "Detach Session" },
            { "keys": "CTRL + A, S", "description": "Interactive Session List" },
            { "keys": "CTRL + A, $", "description": "Rename Session" },
            { "keys": "CTRL + A, (", "description": "Previous Session" },
            { "keys": "CTRL + A, )", "description": "Next Session" },
            { "keys": "CTRL + A, :", "description": "Command Prompt" },
            { "keys": "CTRL + A, ?", "description": "List All Keybindings" },
            { "keys": "CTRL + A, R", "description": "Reload Configuration" }
          ]
        },
        {
          "name": "Windows",
          "icon": "app-window",
          "binds": [
            { "keys": "CTRL + A, C", "description": "New Window" },
            { "keys": "CTRL + A, N", "description": "Next Window" },
            { "keys": "CTRL + A, P", "description": "Previous Window" },
            { "keys": "CTRL + A, L", "description": "Last Active Window" },
            { "keys": "CTRL + A, W", "description": "Interactive Window Tree" },
            { "keys": "CTRL + A, F", "description": "Find Window by Name" },
            { "keys": "CTRL + A, ,", "description": "Rename Window" },
            { "keys": "CTRL + A, .", "description": "Move Window Index" },
            { "keys": "CTRL + A, &", "description": "Close Window" }
          ]
        },
        {
          "name": "Panes & Layouts",
          "icon": "layout",
          "binds": [
            { "keys": "CTRL + A, |", "description": "Split Horizontal (Current Dir)" },
            { "keys": "CTRL + A, -", "description": "Split Vertical (Current Dir)" },
            { "keys": "CTRL + A, Space", "description": "Cycle Built-in Layouts" },
            { "keys": "CTRL + A, Z", "description": "Toggle Zoom / Maximize" },
            { "keys": "CTRL + A, Q", "description": "Show Pane Numbers & Jump" },
            { "keys": "CTRL + A, {", "description": "Swap with Previous Pane" },
            { "keys": "CTRL + A, }", "description": "Swap with Next Pane" },
            { "keys": "CTRL + A, !", "description": "Break Pane to New Window" },
            { "keys": "CTRL + A, O", "description": "Cycle to Next Pane" },
            { "keys": "CTRL + A, X", "description": "Close Pane" },
            { "keys": "CTRL + A, SHIFT + H/J/K/L", "description": "Resize Pane Left/Down/Up/Right" },
            { "keys": "CTRL + A, T", "description": "Big Digital Clock" }
          ]
        }
      ]
    }
  ]
}]=]

return presets
