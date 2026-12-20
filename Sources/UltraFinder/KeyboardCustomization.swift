import AppKit
import SwiftUI

struct KeyChord: Codable, Equatable {
    var key: String
    var modifiers: UInt
    init(_ key: String, _ flags: NSEvent.ModifierFlags) {
        self.key = key.lowercased()
        modifiers = flags.intersection([.command, .option, .shift, .control]).rawValue
    }
    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }
    var label: String {
        let symbols: [(NSEvent.ModifierFlags,String)] = [(.control,"⌃"),(.option,"⌥"),(.shift,"⇧"),(.command,"⌘")]
        let names = ["\u{8}":"⌫", "\u{f700}":"↑", "\u{f701}":"↓", "\u{f702}":"←", "\u{f703}":"→"]
        return symbols.filter { flags.contains($0.0) }.map(\.1).joined() + (names[key] ?? key.uppercased())
    }
}

@MainActor
enum KeyboardBindings {
    static let storage = "uf.keyBindings"
    static var defaults = [String:KeyChord]()
    static var items = [String:NSMenuItem]()
    static var overrides: [String:KeyChord] {
        guard let data = UserDefaults.standard.data(forKey: storage) else { return [:] }
        return (try? JSONDecoder().decode([String:KeyChord].self, from: data)) ?? [:]
    }
    static func register(_ item: NSMenuItem, key: String, flags: NSEvent.ModifierFlags) {
        guard !key.isEmpty else { return }
        defaults[item.title] = KeyChord(key, flags)
        items[item.title] = item
        if let custom = overrides[item.title] {
            item.keyEquivalent = custom.key
            item.keyEquivalentModifierMask = custom.flags
        }
    }
    static func save(_ values: [String:KeyChord]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(values), forKey: storage)
        NSApp.mainMenu = MainMenuBuilder.build()
    }
    static func route(_ event: NSEvent) -> Bool? {
        guard !overrides.isEmpty, let key = event.charactersIgnoringModifiers else { return nil }
        let chord = KeyChord(key, event.modifierFlags)
        if let title = overrides.first(where: { $0.value == chord })?.key, let item = items[title], let action = item.action {
            return NSApp.sendAction(action, to: item.target, from: item)
        }
        if defaults.contains(where: { $0.value == chord && overrides[$0.key] != nil }) { return false }
        return nil
    }
}

struct KeyboardCustomization: View {
    @EnvironmentObject private var state: AppState
    @State private var recording: String?
    @State private var monitor: Any?
    @State private var bindings = KeyboardBindings.overrides
    @State private var message = ""
    var body: some View {
        SheetCard(title: "Customize Shortcuts", subtitle: "Assign a key combination to a menu command.", icon: "keyboard", width: 460) {
        VStack(alignment: .leading, spacing: 14) {
            Text("Choose a command, then press a shortcut containing Command.")
                .font(.caption).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(KeyboardBindings.defaults.keys.sorted(), id: \.self) { title in
                        HStack {
                            Text(title)
                            Spacer()
                            Button(recording == title ? "Press keys…" : (bindings[title] ?? KeyboardBindings.defaults[title])?.label ?? "Set") {
                                recording = recording == title ? nil : title
                                message = ""
                            }.buttonStyle(.bordered)
                        }.padding(.horizontal, 8)
                    }
                }.padding(8)
            }.frame(height: 300)
            if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.orange) }
            HStack {
                Button("Restore Defaults") { bindings = [:]; recording = nil }
                Spacer()
                Button("Cancel") { state.activeSheet = .shortcuts }
                Button("Save") { KeyboardBindings.save(bindings); state.activeSheet = .shortcuts }.buttonStyle(.borderedProminent)
            }
        }
        }
        .onAppear {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard let title = recording else { return event }
                if event.keyCode == 53 { recording = nil; return nil }
                guard event.modifierFlags.contains(.command), let key = event.charactersIgnoringModifiers, !key.isEmpty else {
                    message = "Include Command in the shortcut."; return nil
                }
                let chord = KeyChord(key, event.modifierFlags)
                let effective = KeyboardBindings.defaults.merging(bindings) { _, new in new }
                if let conflict = effective.first(where: { $0.key != title && $0.value == chord })?.key {
                    message = "Already used by \(conflict)."; return nil
                }
                bindings[title] = chord
                recording = nil
                message = ""
                return nil
            }
        }
        .onDisappear { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
    }
}
