import Foundation

extension SessionStore {
    /// A first ink block can reach disk before its row reaches the session record. Only consider
    /// the names the app hands out, and leave links, other files, and listed pairs alone.
    public static func unlistedInk(in folder: SessionFolder, manifest: Manifest) -> [InkFiles] {
        let directory = folder.url.appendingPathComponent("ink", isDirectory: true)
        func type(of url: URL) -> FileAttributeType? {
            (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType
        }
        guard type(of: directory) == .typeDirectory,
              let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return [] }
        let listed = Set(listedFiles(in: manifest).map { $0.lowercased() })
        let namesOnDisk = Set(names.map { $0.lowercased() })
        let exactNames = Set(names)
        return names.sorted().compactMap { name in
            guard name.hasPrefix("ink-"), name.hasSuffix(".drawing") else { return nil }
            let stem = name.dropLast(".drawing".count)
            let digits = stem.dropFirst("ink-".count)
            guard digits.count >= 4, digits.count == 4 || digits.first != "0",
                  digits.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let number = Int(digits), number > 0, number < Int.max else { return nil }
            let picture = "\(stem).png"
            let files = InkFiles(picture: "ink/\(picture)", data: "ink/\(name)")
            guard !listed.contains(files.picture), !listed.contains(files.data),
                  type(of: directory.appendingPathComponent(name)) == .typeRegular else { return nil }
            if namesOnDisk.contains(picture) {
                guard exactNames.contains(picture),
                      type(of: directory.appendingPathComponent(picture)) == .typeRegular else { return nil }
            }
            return files
        }
    }
}
