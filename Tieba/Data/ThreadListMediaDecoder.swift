import Foundation

/// Both FRS and personalized ThreadInfo payloads use the same verified media
/// submessages. Isolate bad media without discarding readable thread metadata.
enum ThreadListMediaDecoder {
    static func decode(media: [Data], video: Data?) -> ThreadListMedia {
        let images = media.compactMap { raw -> ThreadListImage? in
            guard let fields = try? ProtoField.readAll(from: raw),
                  fields.firstVarint(for: 1) == 3 else { return nil }
            return .confirmed(thumbnail: string(3, fields), galleryPreview: string(8, fields),
                              original: string(15, fields))
        }
        let clip = video.flatMap { raw -> ThreadListVideo? in
            guard let fields = try? ProtoField.readAll(from: raw) else { return nil }
            return .confirmed(playback: string(2, fields), poster: string(6, fields))
        }
        return .init(images: images, video: clip)
    }

    private static func string(_ field: Int, _ fields: [ProtoField]) -> String {
        fields.firstBytes(for: field).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}
