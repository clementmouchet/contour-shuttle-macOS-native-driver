# Shuttle OSS native preset format

A standalone preset and a complete backup use the same version 1 JSON envelope and the `.contourshuttle` extension. Call MCP `describe_preset_schema` for the installed version's supported action kinds, action payload fields, enum values, and model controls. Use `validate_backup` to check the assembled file against the app's decoder.

This is a minimal standalone example with one shortcut on ShuttleXpress.

```json
{
  "version": 1,
  "mappings": {
    "defaults": {},
    "profiles": [
      {
        "id": "com.example.editor",
        "name": "Example Editor",
        "devices": {
          "express": {
            "actions": {
              "button-3": {
                "kind": "shortcut",
                "scrollDirection": "down",
                "scrollLines": 3,
                "repeatsWhileHeld": false,
                "shortcut": { "keyCode": 49, "modifiers": 0, "keyLabel": "Space" },
                "note": "Play or pause"
              }
            }
          }
        }
      }
    ]
  }
}
```

## Profiles and device maps

- `defaults` maps model IDs to All Applications bindings. `profiles` is an array. `macros` is an optional array. A full backup contains these mapping settings. App preferences such as the menu bar icon and window settings are stored separately.
- A profile needs `id`, `name`, and `devices`. For the main application profile, the ID can be the app bundle ID. With an alternate ID, put the bundle ID in `targetBundleID`. Keep profile IDs unique case-insensitively. For an existing profile or referenced ID, preserve the stored spelling.
- Automatic selection matches the target app and the device model. `isAutomaticDefault: true` explicitly selects a variant for that app on import. Otherwise ordering and the available device maps matter. Preserve the profile array order when editing a full backup.
- The supported model IDs are `express` (buttons 1–5), `proV1` (1–13), and `proV2` (1–15). Each provided device has an `actions` object. A missing device map falls back to All Applications. A missing control inside a present device map is unassigned.
- Each action needs `kind`, `scrollDirection`, `scrollLines`, and `repeatsWhileHeld` in JSON, even for non-scroll actions. Add the payload for its kind. A keyboard shortcut stores a macOS virtual `keyCode`, the event flag bitmask in `modifiers`, and a display `keyLabel`. For other action kinds, copy a working action of the same kind from a native export. If an example is needed, configure the action in Shuttle OSS Settings and export the preset as a Shuttle OSS Backup to see its payload.

## Control keys and combinations

| Input | Key |
| --- | --- |
| Button 3 | `button-3` |
| Counterclockwise or clockwise jog | `jog-left` or `jog-right` |
| Ring at Left 7, Center, or Right 7 | `shuttle--7`, `shuttle-0`, or `shuttle-7` |
| Ring moving from Left 2 to Center | `shuttle-transition:-2:0` |

Ordinary keys go in `actions`. Combination keys go in the optional `combinations` object of the same device map. For example, `1+5` is a button-only combination, `14|shuttle--1` combines Pro v2 Button 14 with the Left 1 ring zone, and `1+5|jog-right` combines Buttons 1 and 5 with a clockwise jog. Ring positions range from −7 to 7. Transition endpoints must differ and the order determines the direction. Combination keys use ascending, unique button numbers valid for the model. A button-only combination needs at least two buttons. A wheel combination needs at least one button and exactly one jog direction, ring position, or transition. The held set must match exactly.

Profiles inherit All Applications combinations by default. A local action wins for the same key. A fully formed local `"kind": "none"` action masks an inherited combination. Removing the local entry permits inheritance again. Use `inheritsCombinations: false` with an explicit effective combination map when the standalone preset should carry its own behavior to a new installation. On import, omitting both combination fields preserves existing local combinations for the supplied model. An explicit empty `combinations` object clears the local map, subject to inheritance.

A smooth-scroll ring zone uses `kind: "scroll"`, the requested `scrollDirection`, `smoothShuttleScroll: true`, and `repeatsWhileHeld: true`. Omit `repeatIntervalMilliseconds` for smooth scrolling. For a shared alternate axis, check all fourteen noncenter positions on each target model. Keep an existing Center action unless the task changes it. A button that participates in combinations can defer its standalone action until release, so check tap behavior as well as the wheel override.

## Dependencies and import checks

- Follow `macroID` from ordinary actions and combinations. Include the referenced macro definitions in a standalone export and retain their IDs. Inspect the actions in their groups for other dependencies.
- Follow named `profileTarget` references from actions, combinations, and macro steps. Use the actual destination profile ID, including its case. A missing target cycles profiles according to the switch direction. An empty target selects automatic mode. Scan these references even when starting with **Export Current Profile**.
- Check the import preview for target app changes. A same-ID import can rebind the preset to another app.
- For a legacy source, inspect Contour v4 or v5 importer omissions before designing a replacement. Native backups support all three models and combinations. The v5 exporter skips Pro v1 and the v4 and v5 exporters skip combinations.

## Source checkout reference

The app and bundled MCP helper can perform the workflows above. If a source checkout is available, the paths below are relative to its repo root.

- `Sources/ShuttleApp/SettingsFiles/SettingsFiles.swift` — versioned native envelope, import merge, export scoping, and structural combination validation.
- `Sources/ShuttleShared/Bindings.swift` and `Sources/ShuttleShared/ShuttleCombinations.swift` — control keys, action payloads, defaults, model-specific combinations, and inheritance.
- `Sources/ShuttleApp/SettingsFiles/LegacyV4.swift` and `Sources/ShuttleApp/SettingsFiles/LegacyV5.swift` — legacy translators and omissions.
- `Tests/SettingsFilesTests/` — import, backup, and combination behavior. `docs/UserGuide.md` — in-app import and export workflow.
