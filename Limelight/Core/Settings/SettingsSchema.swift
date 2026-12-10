//
//  SettingsSchema.swift
//  Starlight (Core)
//
//  The stream and controller settings as one definition for every device: which options exist, their names,
//  their values, how they're grouped and in what order (StreamSettings.json, next to this file). Settings and
//  the stream menu on iPhone, iPad and Apple TV are drawn from it, and the Apple TV's Settings app page is built
//  from it (tools/gen_tv_settings.py), so an option is added, renamed or moved in one place.
//  The values themselves stay on each device (StreamSettings).
//

import Foundation

/// One setting, by its id in StreamSettings.json
enum SettingKey: String, CaseIterable {
    case resolution, framerate, bitrate, codec, hdr, framePacing
    case audioChannels, audioOnPC
    case optimizeGames, statsOverlay
    case controllerLayout, touchMode, onScreenGamepad, multiController, swapABXY, btMouse, alwaysShowMenuButton
}

/// What the device has, for the options that need it
struct SettingsDevice {
    /// A touch screen: touch mode, the on-screen gamepad and its layout, the menu button
    var touch: Bool

    static var current: SettingsDevice {
        #if os(tvOS)
        return SettingsDevice(touch: false)
        #else
        return SettingsDevice(touch: true)
        #endif
    }

    func has(_ need: String?) -> Bool {
        switch need {
        case nil: return true
        case "touch": return touch
        default: return false
        }
    }
}

struct SettingsSchema: Decodable {
    struct Page: Decodable {
        let id: String
        let title: String
        let footer: String?
    }

    struct Section: Decodable, Identifiable {
        let id: String
        let title: String
        /// The stream menu page it's on: "settings" (Stream Settings) or "controls" (Controls)
        let page: String
        let footer: String?
        let items: [SettingKey]

        private enum CodingKeys: String, CodingKey { case id, title, page, footer, items }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            title = try c.decode(String.self, forKey: .title)
            page = try c.decode(String.self, forKey: .page)
            footer = try c.decodeIfPresent(String.self, forKey: .footer)
            items = try c.decode([String].self, forKey: .items).map { name in
                guard let key = SettingKey(rawValue: name) else {
                    throw DecodingError.dataCorruptedError(forKey: .items, in: c, debugDescription: "Unknown setting \(name)")
                }
                return key
            }
        }

        init(id: String, title: String, page: String, footer: String?, items: [SettingKey]) {
            self.id = id
            self.title = title
            self.page = page
            self.footer = footer
            self.items = items
        }
    }

    /// A value and its name, written [value, "Name"] in the JSON
    struct Choice: Decodable, Hashable {
        let value: Int
        let title: String

        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            value = try c.decode(Int.self)
            title = try c.decode(String.self)
        }
    }

    struct Steps: Decodable {
        let first: Int
        let from: Int
        let through: Int
        let by: Int
    }

    /// Where the Apple TV keeps the value (Moonlight's keys) and, when they differ, its own choices
    struct AppleTV: Decodable {
        let key: String
        let choices: [Choice]?
    }

    struct Item: Decodable {
        let title: String
        let type: String
        /// Changing it during a stream needs the stream to reconnect
        let reconnect: Bool
        let choices: [Choice]?
        let steps: Steps?
        /// What the device must have for it to show ("touch")
        let needs: String?
        let tv: AppleTV?

        var isToggle: Bool { type == "toggle" }
    }

    let pages: [Page]
    let sections: [Section]
    let items: [SettingKey: Item]

    private enum CodingKeys: String, CodingKey { case pages, sections, items }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pages = try c.decode([Page].self, forKey: .pages)
        sections = try c.decode([Section].self, forKey: .sections)
        var items: [SettingKey: Item] = [:]
        for (name, item) in try c.decode([String: Item].self, forKey: .items) {
            if let key = SettingKey(rawValue: name) { items[key] = item }
        }
        self.items = items
    }

    static let shared: SettingsSchema = {
        guard let url = Bundle.main.url(forResource: "StreamSettings", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            fatalError("StreamSettings.json is missing from the app (add it to the target's resources)")
        }
        do {
            return try JSONDecoder().decode(SettingsSchema.self, from: data)
        } catch {
            fatalError("StreamSettings.json can't be read: \(error)")
        }
    }()

    // MARK: Reading it

    func item(_ key: SettingKey) -> Item {
        guard let item = items[key] else { fatalError("StreamSettings.json has no item \(key.rawValue)") }
        return item
    }

    func title(_ key: SettingKey) -> String { item(key).title }
    func reconnects(_ key: SettingKey) -> Bool { item(key).reconnect }
    func choices(_ key: SettingKey) -> [Choice] { item(key).choices ?? [] }
    func values(_ key: SettingKey) -> [Int] { choices(key).map(\.value) }

    func label(_ key: SettingKey, _ value: Int) -> String? {
        choices(key).first { $0.value == value }?.title
    }

    /// The bitrates to choose from, in kbps (5 Mbps, then 10 to 300 in steps of 10)
    var bitrateSteps: [Int] {
        guard let s = item(.bitrate).steps else { return [] }
        return [s.first] + Array(stride(from: s.from, through: s.through, by: s.by))
    }

    func page(_ id: String) -> Page? { pages.first { $0.id == id } }

    /// The sections, in order, with only the options this device has; on a stream menu page when `page` is given
    func sections(page: String? = nil, device: SettingsDevice = .current) -> [Section] {
        sections.compactMap { section in
            guard page == nil || section.page == page else { return nil }
            let shown = section.items.filter { device.has(item($0).needs) }
            guard !shown.isEmpty else { return nil }
            return Section(id: section.id, title: section.title, page: section.page, footer: section.footer, items: shown)
        }
    }
}
