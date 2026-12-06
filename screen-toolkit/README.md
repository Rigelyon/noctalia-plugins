# Screen Toolkit

Unified desktop screen utility plugin for Noctalia providing screenshots (fullscreen, area, active window), Tesseract OCR text extraction, ZBar QR code scanning, and hardware-accelerated screen recording with an optional replay buffer. Uses a hybrid Quickshell region selector for shader dimming and frozen-screen cropping alongside native Noctalia overlays, panel history, and dynamic theme colors.

## Plugin

| Field | Value |
| --- | --- |
| ID | `rigelyon/screen-toolkit` |
| Entries | Service: `service`; bar widgets: `widget`, `record_controls`; panel: `panel`; layers: `recording_region`, `recording_pill`, `toast_overlay` |

## Requirements

Install the required CLI utilities on `PATH`:

- `grim` — Wayland screenshot capture (`fullscreen`, `active`, live `area`, and freeze frames)
- `wl-copy` — Copy PNG screenshots, OCR/QR text, and recording URIs to the Wayland clipboard
- `gpu-screen-recorder` — Hardware-accelerated screen recording and instant replay buffer (native or Flatpak `com.dec05eba.gpu_screen_recorder`)
- `tesseract` — OCR text extraction (with language packs matching `ocr_languages`, e.g., `eng`, `ind`)
- `zbarimg` — QR code decoding from captured regions
- `magick` — ImageMagick grayscale/contrast preprocessing for OCR (and crop fallback)
- `satty` — Screenshot annotation and quick editing (or configure another editor command)
- `quickshell` — Interactive shader-dimmed region selector (`region-selector.qml`)
- `slurp` — Fallback region selector when `region_backend` is set to `slurp` or Quickshell selector is absent
- `hyprctl` — Hyprland active window geometry inspection (`screenshot_active`, `record_active`)
- `wpctl` — WirePlumber microphone mute status and toggle inside the recording pill and panel

## Usage

1. Enable `rigelyon/screen-toolkit` in Noctalia Settings (`Plugins`) and optionally add `widget` (main launcher/status) and/or `record_controls` (active-only recording/replay bar controls) to your bar.
2. Open the quick-actions and capture history panel from the bar widget or via IPC:

```sh
noctalia msg panel-toggle rigelyon/screen-toolkit:panel
```

3. Main bar widget (`widget`) controls:
   - **Left click / Right click:** Toggle the `panel`.
   - **Middle click:** Start an area screenshot.
4. Selecting **Area** actions launches `quickshell --path <quickshell_selector_path>` (or `slurp`) with `REGION_OUT_FILE`, `SELECTOR_MODE`, and optional `FREEZE_IMAGE`. Right-click or `Escape` cancels cleanly.
5. During active recording or replay buffering, `recording_region` dims the outer screen (click-through, themed border) and `recording_pill` shows the live timer, region dimensions, mic mute toggle, Save Replay button (during replay), and Stop button.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `region_backend` | `select` | `quickshell` | Region picker backend: `quickshell` (shader + freeze) or `slurp`. |
| `quickshell_selector_path` | `file` | `""` | Optional custom `region-selector.qml` path. Leave empty to use the bundled `quickshell/region-selector.qml`. |
| `screenshot_freeze` | `bool` | `true` | Capture an uncompressed freeze frame before picking an area screenshot and crop locally. |
| `screenshot_dir` | `folder` | `~/Pictures/Screenshots` | Directory where saved and annotated screenshots are stored. |
| `screenshot_filename_pattern` | `string` | `Screenshot_%Y-%m-%d_%H-%M-%S` | `strftime` filename stem for saved screenshots (`.png` appended). |
| `screenshot_auto_save` | `bool` | `true` | Automatically save fullscreen and active-window screenshots to disk. |
| `screenshot_area_auto_save` | `bool` | `false` | Automatically save area screenshots to disk instead of clipboard-only with a Save action. |
| `screenshot_editor` | `string` | `satty` | Annotation editor command used for `Annotate` actions. |
| `ocr_languages` | `string` | `eng+ind` | Tesseract `-l` language specification (e.g., `eng+ind`). |
| `ocr_preprocess` | `bool` | `true` | Apply ImageMagick grayscale, normalize, and sharpen before running `tesseract`. |
| `ocr_auto_copy` | `bool` | `true` | Automatically copy extracted OCR text to the clipboard. |
| `ocr_open_result` | `select` | `none` | Post-OCR action: `none`, `panel`, or `editor`. |
| `ocr_editor_command` | `string` | `kitty -e micro` | Editor command used when opening OCR text files. |
| `qr_auto_copy` | `bool` | `true` | Automatically copy decoded QR code text to the clipboard. |
| `qr_open_url` | `select` | `notify` | Behavior when QR content is an HTTP/HTTPS URL: `notify`, `auto`, or `panel`. |
| `record_dir` | `folder` | `~/Videos/Recordings` | Output directory for screen recordings and replay clips. |
| `record_filename_pattern` | `string` | `Recording_%Y-%m-%d_%H-%M-%S` | `strftime` filename stem for recorded videos. |
| `record_fps` | `int` | `60` | Capture frame rate (`1`–`240` FPS). |
| `record_video_codec` | `select` | `auto` | Video codec (`auto`, `h264`, `hevc`, `av1`, `vp8`, `vp9`). |
| `record_quality` | `select` | `very_high` | Encoding quality preset (`medium`, `high`, `very_high`, `ultra`). |
| `record_container` | `select` | `mp4` | Output container format (`mp4` or `mkv`). |
| `record_audio_source` | `select` | `both` | Audio capture stream (`both`, `default_output`, `default_input`, `none`). |
| `record_audio_codec` | `select` | `aac` | Audio codec when audio is enabled (`aac`, `opus`, `flac`). |
| `record_mute_mic_on_start` | `bool` | `true` | Automatically mute the microphone when recording begins without unmuting an already-muted mic, restoring unmuted mics on stop. |
| `record_show_cursor` | `bool` | `true` | Include the mouse cursor in recordings. |
| `record_copy_to_clipboard` | `bool` | `true` | Copy saved recording `file://` URIs to the clipboard. |
| `record_replay_duration` | `int` | `60` | Instant Replay buffer duration in seconds (`5`–`3600`). |
| `record_overlay_enabled` | `bool` | `true` | Show the native `recording_region` dimmer and `recording_pill` control overlay. |
| `record_pill_position` | `select` | `bottom_right` | Fallback pill corner for fullscreen or tight regions (`bottom_right`, `bottom_left`, `top_right`, `top_center`). |
| `hide_widget_when_idle` | `bool` | `false` | Hide the bar widget whenever idle. |
| `toast_style` | `select` | `custom` | Notification display mode: `custom` (themed overlay with image preview), `system`, or `both`. |
| `toast_position` | `select` | `auto` | Custom toast overlay corner (`auto` follows Noctalia's notification setting, `top_right`, `top_center`, `bottom_right`, `bottom_left`). |
| `toast_duration_seconds` | `int` | `3` | Auto-hide duration in seconds for custom toasts (`0`–`30`; `0` stays open until dismissed). |
| `toast_enable_screenshot` | `bool` | `true` | Enable notification toasts for screenshots. |
| `toast_enable_ocr` | `bool` | `true` | Enable notification toasts for OCR scans. |
| `toast_enable_qr` | `bool` | `true` | Enable notification toasts for QR code scans. |
| `toast_enable_recording` | `bool` | `true` | Enable notification toasts when screen recordings finish saving. |
| `toast_enable_replay` | `bool` | `true` | Enable notification toasts when instant replay clips finish saving or stop. |
| `history_limit` | `int` | `20` | Maximum recent captures retained in panel history (`5`–`100`). |

## IPC

All actions target the singleton background `service`:

```sh
noctalia msg plugin rigelyon/screen-toolkit:service all screenshot_fullscreen [all]
noctalia msg plugin rigelyon/screen-toolkit:service all screenshot_area [freeze|nofreeze]
noctalia msg plugin rigelyon/screen-toolkit:service all screenshot_active
noctalia msg plugin rigelyon/screen-toolkit:service all ocr_scan
noctalia msg plugin rigelyon/screen-toolkit:service all qr_scan
noctalia msg plugin rigelyon/screen-toolkit:service all record_fullscreen [seconds]
noctalia msg plugin rigelyon/screen-toolkit:service all record_area [seconds]
noctalia msg plugin rigelyon/screen-toolkit:service all record_active [seconds]
noctalia msg plugin rigelyon/screen-toolkit:service all record_toggle [fullscreen|area|active]
noctalia msg plugin rigelyon/screen-toolkit:service all record_stop
noctalia msg plugin rigelyon/screen-toolkit:service all record_replay_start [fullscreen|area|active]
noctalia msg plugin rigelyon/screen-toolkit:service all record_replay_stop
noctalia msg plugin rigelyon/screen-toolkit:service all record_replay_toggle [fullscreen|area|active]
noctalia msg plugin rigelyon/screen-toolkit:service all record_replay_save
noctalia msg plugin rigelyon/screen-toolkit:service all mic_toggle
noctalia msg plugin rigelyon/screen-toolkit:service all open_panel
```

## Notes

- **Hybrid Quickshell Picker:** `quickshell/region-selector.qml` (plus `quickshell/dimming.frag.qsb`) is bundled directly in the plugin directory (with optional override via `quickshell_selector_path`). It is invoked per area selection with `REGION_OUT_FILE`, `SELECTOR_MODE`, and optional `FREEZE_IMAGE` environment variables, returning exit code `0` with `x,y WxH` written to `REGION_OUT_FILE` or non-zero on cancellation.
- **Persistent Data & Logs:** Panel history (`history.json`), temporary unsaved captures (`tmp/`), and OCR text outputs (`ocr/`) live inside `noctalia.pluginDataDir()`. Subprocess logs (`gpu-screen-recorder.log` and `quickshell-picker.log`) are written to `${XDG_STATE_HOME:-~/.local/state}/noctalia/screen_toolkit/`.
- **Clipboard Handling:** PNG screenshots are copied directly with `wl-copy --type image/png`, OCR/QR outputs via `text/plain`, and saved video paths via `text/uri-list`.
- **Recording Teardown:** Reloading or disabling the plugin sends `SIGINT` (with a delayed `SIGKILL` fallback) to stop active `gpu-screen-recorder` processes cleanly and hides both layer overlays.
