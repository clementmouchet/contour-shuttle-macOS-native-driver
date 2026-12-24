# Shared source lists for the app build and the screenshot runner.
report_source="$root/Sources/ShuttleCore/ShuttleReport.swift"
core_sources=("$root"/Sources/ShuttleCore/*.swift)
shared_sources=("$root"/Sources/ShuttleShared/*.swift)
settings_format_sources=("$root"/Sources/ShuttleApp/SettingsFiles/{SettingsFiles,LegacyV4,LegacyV5}.swift)
mcp_sources=("$root"/Sources/ShuttleMCP/{MCPServer,PresetTools,PresetActionSchema,PresetFileSchema}.swift)
shortcut_sources=("$root"/Sources/ShuttleShared/{AppShortcut,AppShortcutLookup,AppShortcutDocumentation,AppShortcutGuideOrigins,DriverIPC}.swift)

# The screenshot runner uses the Settings features with its own app lifecycle.
settings_root="$root/Sources/ShuttleApp"
settings_sources=("$report_source" "${shared_sources[@]}")
while IFS= read -r -d '' source; do
    settings_sources+=("$source")
done < <(/usr/bin/find -s "$settings_root" -type f -name '*.swift' \
    ! -path "$settings_root/main.swift" ! -path "$settings_root/Application/*" -print0)

application_sources=("${settings_sources[@]}" "$settings_root"/Application/*.swift "$settings_root/main.swift")
agent_sources=("$report_source" "$root"/Sources/ShuttleShared/{Bindings,ShuttleCombinations,SharedDriverSettings,AppShortcut,PresetEditProtocol,PresetEditTransport}.swift
    "$root"/Sources/ShuttleAgent/*.swift)
driver_sources=("${core_sources[@]}" "${shared_sources[@]}")
while IFS= read -r -d '' source; do
    driver_sources+=("$source")
done < <(/usr/bin/find -s "$root/Sources/ShuttleDriver" -type f -name '*.swift' -print0)
