---
name: shuttle-presets
description: Create, review, edit, or port Shuttle OSS presets for ShuttleXpress and ShuttlePRO. Use for live preset edits, standalone .contourshuttle presets, selective edits to a complete Shuttle OSS backup, or native presets derived from Contour v4 or v5 exports.
---

# Shuttle OSS presets

## Edit saved presets with ACP

Prefer the Shuttle OSS Agent Client Protocol (ACP) agent for live binding edits, renames, and copies when the current session can use its review workflow. Use the configured Shuttle OSS agent in an ACP client, or launch the installed app's `Contents/MacOS/shuttle-oss-agent acp` from a local harness that can speak ACP over stdio. Setup is in **Help → Agent Edit Setup**. ACP drafting requires Apple Intelligence enabled on an eligible Mac running macOS 26 or later. Confirm access to drafting by requesting a review of the intended edit.

Give ACP the saved preset name, device scope, exact controls, and verified shortcuts. When numbers differ across models, name each model and its button number or describe the shared physical position. Check the proposed before-and-after rows against the request and follow the client's approval decision. If the settings changed during review, check the regenerated review before applying. Use `export_preset` when available to verify the saved bindings.

When ACP is unavailable or cannot draft the requested changes, use the local `shuttle-oss-agent` command if the task allows it. Use `edit_proposal` from `describe_preset_schema` to build the JSON batch, run `prepare <file>`, check the review, and run `apply <review-id>` with the applicable authorization. Report which path applied the edits. If the user requires ACP, report the blocker and get their agreement before switching paths. For a file-only task, use the artifact workflow below.

## Use Shuttle OSS MCP when connected

In Shuttle OSS, open **Help → MCP Setup** for setup instructions. **Help → Copy MCP Configuration** copies the stdio configuration for this copy of the app. **Help → Show Preset Skill in Finder** reveals the skill folder to load into the harness.

When `describe_preset_schema` is available, call it before turning a request into new native JSON. Use the target model's control keys, the requested action kind's fields and allowed values, and the combination rules to draft the mapping. Use the native format reference below when the tool is unavailable.

Use `list_presets` to resolve saved preset IDs and `export_preset` with `profile_id` to get a native backup object in `backup`. Save that object as JSON with a `.contourshuttle` extension if a file is needed. A user-supplied file remains the source for a file-edit task.

For a new preset, use `get_preset_starting_point` after the user chooses `blank` or `all_applications`. Omit `models` for all supported models or pass the model IDs in scope. For a portable preset, start with `backup`, identify the starter profile by `profile_id`, and set its name and target app. Keep its referenced profiles and macros. For a preset used on this installation that should inherit live All Applications combinations, replace the starter's device maps with the returned `devices` before editing them.

For an app-specific command, call `lookup_app_shortcuts` with a `query` and either a `profile_id` or a `bundle_id`. Use `search_app_shortcuts` with workflow `terms` when you need to discover command names. Both tools check live menus and bundled Help. Copy a confirmed match's `shortcut` into the native binding and report its `source`. If you need more evidence, use your available research tools and treat `documentation_urls` as leads from the installed app. Confirm the macOS keys and cite the relevant page before drafting a binding. Ask the user for context or keys when the shortcut remains ambiguous or unverified.

Use `validate_backup` on the absolute path to the staged native file. The path must be accessible to the helper on the Mac running Shuttle OSS. Use `preview_import` on an absolute path to show how a native, v4, or v5 file would merge into the saved settings. The preview covers the entire supplied file. Create a scoped native file to preview only selected mappings. Apply reviewed imports through Shuttle OSS Settings when requested.

Use the file workflow below for user-supplied backups and portable presets. A scoped import can also apply a file when live edit tools are unavailable and the import supports the requested change.

## Choose the artifact

Ask whether to start with a blank preset or inherit All Applications when the user asks for a new preset and has not specified a starting point. A requested duplicate or an explicit base preset already establishes the starting mappings. Use the selected app's display name for a new app-bound preset unless the user supplies another. Ask for a name when creating an unbound preset and the user has not supplied one. For a blank file seed, use an empty action map and `inheritsCombinations: false` for each model in scope. When a complete backup is the source, take All Applications mappings and their referenced macros from that file. Without MCP or a supplied backup, use an **Export All Settings** file. Snapshot inherited combinations when preparing a portable preset.

- **Standalone preset** — start with a native **Export Current Profile** file, extract a profile from a full backup, or build a new profile using the [native format reference](references/native-format.md). Package complete mappings for the devices in scope and include referenced macros and sibling profiles when needed. Apply the requested device scope to those siblings as well. Use an empty `defaults` object unless the request includes All Applications mappings.
- **Complete backup** — start with the supplied native file or an **Export All Settings** file from the intended installation. Locate the profiles by ID and target bundle ID. Patch the requested devices and controls in a copy. Preserve the remaining profiles, defaults, macros, fields, and order. Keep the original for rollback and review the diff before replacing a file.
- **Contour source** — use `preview_import` or the app's import preview for `.shuttleSettings` (v4) or `.contourmmcfgm` (v5). Check target apps, model coverage, macro references, and omissions. For the native mapping data, start with a Shuttle OSS export of the selected settings after an authorized import. A source checkout also provides the `SettingsFormat` decoder for offline conversion. Use the native format for combinations.

A native file edit and an import into a running installation are separate operations. When the task includes applying the result, use **Settings Files → Import Settings → Shuttle OSS Backup** and check the replacement preview. Import merges data by profile ID and replaces the supplied models' action maps. A one-button change in an existing device map therefore needs that device's other actions too. Import keeps an existing profile's name and leaves omitted profiles in place. Use Settings to rename or remove existing live profiles.

## Identify the preset and its controls

- Edit a preset using its existing ID. For a separate layout for the same app, give it a distinct ID and set `targetBundleID` to the verified app bundle ID. Check the installed app's `CFBundleIdentifier` or a trusted existing mapping when application editions or aliases differ. Preserve automatic selection unless the user asks to change it.
- Move actions by copying the complete binding object, including notes, modifiers, repeat behavior, and referenced IDs. Verify new shortcuts against the app's built-in menus or official shortcut reference. Check macOS virtual key codes and the user's keyboard layout when deriving a binding from a character or key label.
- Keep jog direction, ring zones, and directed ring transitions distinct. Treat a held-button wheel combination and that button's standalone action as separate mappings. See the [native format reference](references/native-format.md) for keys, inheritance, and dependency handling.

## Match shared positions when requested

For a wheel-first layout shared across devices, use these corresponding positions.

| Model | Left side | Above the wheel left | Above the wheel center | Above the wheel right | Right side |
| --- | --- | --- | --- | --- | --- |
| ShuttlePRO v2 | 14 | 6 | 7 | 8 | 15 |
| ShuttlePRO v1 | 5 | 6 | 7 | 8 | 9 |
| ShuttleXpress | 1 | 2 | 3 | 4 | 5 |

Put the frequent primary action in the center and keep opposing actions together, such as Undo/Redo, Previous/Next, or Mark In/Out. Use the app's workflow to decide what deserves a shared slot. Prefer swaps when both actions fit on a Pro model. Xpress has five standalone buttons, so surface the actions displaced by that limit. For an explicitly requested held-wheel gesture, translate the held button number for each model and check the base wheel action and the combined wheel action separately.

## Verify the result

- Compare the before and after JSON by profile, model, and control. Check expected additions and removals, profile identity, automatic selection, button ranges, and macro or profile references. For a shared layout, compare complete bindings across the corresponding positions.
- For a staged file, prefer MCP `validate_backup` when connected. With just the app, open the staged file in **Settings Files → Import Settings → Shuttle OSS Backup** and inspect the preview before applying it. With a source checkout and Swift command-line tools, another option is to run `bash .agents/skills/shuttle-presets/scripts/validate-native.sh /path/to/Preset.contourshuttle` from the repo root. Keep the structural diff, since decoding can ignore unknown fields. If only JSON checks are available, report that limit.
- Return the edited artifact for file tasks. Summarize the affected profiles, devices, and important behavior changes. Include any import omissions, uncertain shortcuts, or relevant verification limits.
