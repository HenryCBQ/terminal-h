import AppKit

extension MarkdownRenderer {
    func localImage(_ reference: URL) -> NSAttributedString? {
        guard let file = Self.localFile(reference, relativeTo: documentURL), Self.isSafeImagePath(file),
            let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .volumeIsLocalKey]),
            values.isRegularFile == true, values.volumeIsLocal != false, let size = values.fileSize,
            size <= MarkdownStyle.maximumImageBytes,
            let image = ImageDecoder.decode(file, maximumPixelSize: MarkdownStyle.maximumImagePixelSize)?.image,
            image.size.width > 0, image.size.height > 0
        else { return nil }
        let limit = MarkdownStyle.maximumImageSize
        let scale = min(1, limit.width / image.size.width, limit.height / image.size.height)
        let attachment = MarkdownImageAttachment(
            image: image, size: NSSize(width: image.size.width * scale, height: image.size.height * scale))
        return NSAttributedString(attachment: attachment)
    }

    static func isSafeImagePath(_ file: URL) -> Bool {
        let path = file.standardizedFileURL.path
        return !["/dev/", "/net/", "/Network/", "/automount/"].contains { path.hasPrefix($0) }
    }

    static func localFile(_ reference: URL, relativeTo document: URL?) -> URL? {
        if reference.isFileURL { return reference }
        guard reference.scheme == nil, let document else { return nil }
        let path = reference.relativeString.removingPercentEncoding ?? reference.relativeString
        guard !path.isEmpty else { return nil }
        if path.hasPrefix("/") { return URL(fileURLWithPath: path) }
        return URL(fileURLWithPath: path, relativeTo: document.deletingLastPathComponent()).standardizedFileURL
    }
}
