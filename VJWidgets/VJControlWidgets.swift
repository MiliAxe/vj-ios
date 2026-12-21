import AppIntents
import SwiftUI
import WidgetKit

// MARK: - App Intents

@available(iOS 18.0, *)
struct OpenRecordIntent: AppIntent {
    static let title: LocalizedStringResource = "Record vj Entry"
    static let openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        VJAppGroup.defaults.set("vj://record", forKey: "vj_pending_deeplink")
        return .result()
    }
}

@available(iOS 18.0, *)
struct OpenSyncIntent: AppIntent {
    static let title: LocalizedStringResource = "Sync vj Journal"
    static let openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        VJAppGroup.defaults.set("vj://sync", forKey: "vj_pending_deeplink")
        return .result()
    }
}

@available(iOS 18.0, *)
struct OpenRandomIntent: AppIntent {
    static let title: LocalizedStringResource = "Random vj Memory"
    static let openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        VJAppGroup.defaults.set("vj://random", forKey: "vj_pending_deeplink")
        return .result()
    }
}

@available(iOS 18.0, *)
struct ToggleOSDIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Toggle Retro OSD"

    @Parameter(title: "Enabled")
    var value: Bool

    func perform() async throws -> some IntentResult {
        VJSharedStore.setRetroOSD(value)
        ControlCenter.shared.reloadAllControls()
        return .result()
    }
}

@available(iOS 18.0, *)
struct OSDValueProvider: ControlValueProvider {
    var previewValue: Bool { true }
    func currentValue() async throws -> Bool {
        VJSharedStore.getRetroOSD()
    }
}

// MARK: - Control Center Widgets (iOS 18+ / iOS 26)

@available(iOS 18.0, *)
struct RecordControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.miliaxe.vj.control.record") {
            ControlWidgetButton(action: OpenRecordIntent()) {
                Label("Record", systemImage: "video.fill")
            }
        }
        .displayName("Record vj")
        .description("Launch vj straight into recording.")
    }
}

@available(iOS 18.0, *)
struct SyncControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.miliaxe.vj.control.sync") {
            ControlWidgetButton(action: OpenSyncIntent()) {
                Label("Sync vj", systemImage: "arrow.triangle.2.circlepath")
            }
        }
        .displayName("Sync Journal")
        .description("Open vj and refresh your timeline & stats.")
    }
}

@available(iOS 18.0, *)
struct ToggleOSDControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.miliaxe.vj.control.osd", provider: OSDValueProvider()) { isOn in
            ControlWidgetToggle(
                "Retro OSD",
                isOn: isOn,
                action: ToggleOSDIntent()
            ) { value in
                Label(value ? "OSD On" : "OSD Off", systemImage: value ? "viewfinder.circle.fill" : "viewfinder.circle")
            }
        }
        .displayName("Retro OSD")
        .description("Toggle the retro viewfinder overlay.")
    }
}

@available(iOS 18.0, *)
struct RandomMemoryControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.miliaxe.vj.control.random") {
            ControlWidgetButton(action: OpenRandomIntent()) {
                Label("Random", systemImage: "shuffle")
            }
        }
        .displayName("Random Memory")
        .description("Jump into a random past journal entry.")
    }
}
