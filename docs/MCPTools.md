# MCP tool reference

Shuttle OSS bundles `shuttle-oss-mcp`, a local stdio server for inspecting and previewing presets. In the app, choose **Help → Copy MCP Configuration** to get the command for your installed copy. This `mcpServers` example uses the path for an app installed in `/Applications`.

```json
{
  "mcpServers": {
    "shuttle-oss": {
      "command": "/Applications/Shuttle OSS.app/Contents/MacOS/shuttle-oss-mcp"
    }
  }
}
```

See the [user guide](UserGuide.md#connect-an-mcp-harness) for client-specific setup and for installing the bundled `shuttle-presets` skill.

| Tool | Arguments | Result |
| --- | --- | --- |
| `describe_preset_schema` | None | Native backup and approved-edit proposal schemas, supported controls and action kinds, and examples |
| `get_preset_starting_point` | `starting_point` (`blank` or `all_applications`) and optional `models` (defaults to all models) | Starting device mappings and a portable backup with dependencies |
| `list_presets` | None | Saved profile IDs, names, target apps, and device models |
| `lookup_app_shortcuts` | `query` and either `profile_id` or `bundle_id` | Local keyboard shortcuts for an app command, with sources and app-declared documentation URLs |
| `search_app_shortcuts` | One to eight `terms` and either `profile_id` or `bundle_id` | Local keyboard shortcuts relevant to a workflow, with sources and app-declared documentation URLs |
| `export_preset` | `profile_id` | A saved preset as native backup JSON, including linked profiles and macros |
| `validate_backup` | Absolute `path` to a local `.contourshuttle` file | Native codec validation and counts |
| `preview_import` | Absolute `path` to a local `.contourshuttle`, `.shuttleSettings`, or `.contourmmcfgm` file | Changes a full import would make to saved profiles, defaults, and macros, plus an omission count |

The shortcut tools check live menus and bundled Help. The `documentation_urls` field lists references declared by the installed app that a client can use for further research.

Use `describe_preset_schema` to plan a mapping, `validate_backup` to check the draft, and `preview_import` to inspect its effects. Apply the reviewed file in **Settings Files → Import Settings** or follow the guide for [approved live preset edits](UserGuide.md#apply-approved-preset-edits).
