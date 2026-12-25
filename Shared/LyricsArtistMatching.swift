import Foundation

enum LyricsArtistMatching {
    private static let aliases: [[String]] = [
        ["王以太", "Yitai Wang", "Wang Yitai", "3HO"],
        ["艾热", "艾热 AIR", "AIR 艾热"],
        ["谢帝", "Boss Shady", "Fat Shady", "Xie Di"],
        ["马思唯", "Ma Siwei", "Masiwei"],
        ["邓典果", "邓典果DDG", "DDG", "Deng Dianguo"],
        ["成都集团", "Chengdu Corporation", "Chengdu Group", "CDC"],
        ["华云龙", "华云龙KLE", "华云龙 KLE", "Hua Yunlong", "Hua Yunlong KLE"],
        ["艾志恒", "艾志恒Asen", "艾志恒 Asen", "Asen"],
        ["雾都", "雾都L4WUDU", "雾都 L4WUDU", "L4WUDU"],
        ["王齐铭", "王齐铭WatchMe", "王齐铭 WatchMe", "WatchMe"]
    ]

    static func normalize(_ value: String) -> String {
        let simplified = value.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? value
        return simplified.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                  locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func containsHan(_ value: String) -> Bool {
        value.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) }
    }

    private static func group(for value: String) -> [String]? {
        let key = normalize(value)
        return aliases.first { $0.contains { normalize($0) == key } }
    }

    static func searchNames(_ name: String) -> [String] {
        let normalized = normalize(name)
        var names = [String]()
        for candidate in [group(for: name)?.first, normalized, chineseNameWithoutLatinTag(normalized)].compactMap({ $0 })
            where !candidate.isEmpty && !names.contains(candidate) {
            names.append(candidate)
        }
        return names
    }

    static func sameTitle(_ a: String, _ b: String) -> Bool {
        let left = titleKey(a)
        return !left.isEmpty && left == titleKey(b)
    }

    static func matchesRecording(title: String?, artist: String?, duration: Double?, track: Playback) -> Bool {
        guard let title, let artist, let duration, duration > 0, abs(duration - track.duration) < 3,
              sameTitle(title, track.title) else { return false }
        let catalogArtists = [artist] + artist.split(whereSeparator: { ",，、&/".contains($0) }).map(String.init)
        let spotifyArtists = track.creditedArtists ?? [track.artist]
        return catalogArtists.contains { credit in spotifyArtists.contains { sameArtist(credit, $0) } }
    }

    private static func titleKey(_ value: String) -> String {
        let title = normalize(value)
        // Some catalogs put featured artist credits in the track title.
        let featureSuffix = #"\s*[(\[]\s*(?:feat\.?|ft\.?|featuring)\s+[^()\[\]]+[)\]]$"#
        return comparisonKey(title.replacingOccurrences(of: featureSuffix, with: "", options: .regularExpression))
    }

    private static func comparisonKey(_ normalized: String) -> String {
        normalized.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }

    private static func chineseNameWithoutLatinTag(_ name: String) -> String? {
        let han = name.filter { character in
            character.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) }
        }
        guard han.count >= 2, name.range(of: "[a-z]", options: .regularExpression) != nil else { return nil }
        // Only drop Latin tags. A slash, ampersand or comma can separate independent artists.
        guard name.range(of: #"^[\p{Han}a-z0-9 ._()（）-]+$"#, options: .regularExpression) != nil else { return nil }
        return han
    }

    static func sameArtist(_ a: String, _ b: String) -> Bool {
        let left = normalize(a)
        let right = normalize(b)
        guard !left.isEmpty, !right.isEmpty else { return false }
        let leftKey = comparisonKey(left)
        let rightKey = comparisonKey(right)
        if left == right || (!leftKey.isEmpty && leftKey == rightKey)
            || group(for: a)?.contains(where: { normalize($0) == right }) == true { return true }
        if chineseNameWithoutLatinTag(left) == right || chineseNameWithoutLatinTag(right) == left { return true }
        // Compare pinyin only across scripts. Different Chinese names sharing
        // the same pronunciation should not match each other automatically.
        guard containsHan(left) != containsHan(right) else { return false }
        let han = containsHan(left) ? left : right
        let latin = containsHan(left) ? right : left
        let chineseName = chineseNameWithoutLatinTag(han) ?? han
        guard let pinyin = chineseName.applyingTransform(.mandarinToLatin, reverse: false) else { return false }
        func words(_ value: String) -> [String] {
            normalize(value).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        }
        let latinWords = words(latin)
        let pinyinWords = words(pinyin)
        return pinyinWords.joined() == latinWords.joined()
            || (pinyinWords.count > 1 && (Array(pinyinWords.dropFirst()) + [pinyinWords[0]]).joined() == latinWords.joined())
    }
}
