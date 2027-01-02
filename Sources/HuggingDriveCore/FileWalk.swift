import Foundation

/// Every regular file under a folder, hidden ones included.
///
/// Not FileManager's enumerators: those leave out every file whose name begins with "._", without a
/// word. macOS keeps a file's extended attributes in such files on a network drive, so a drive's
/// cache holds many (2,334 on 2027-01-02), and some of them can be waiting to upload.
enum FileWalk {
    /// Calls `visit` with each file's path from `folder` on, and what `lstat` says of it. Links are
    /// not followed. False when the folder is there and something in it could not be read.
    @discardableResult
    static func files(in folder: URL, _ visit: (_ name: String, _ info: stat) -> Void) -> Bool {
        let root = folder.path
        guard let start = strdup(root) else { return false }
        defer { free(start) }
        var paths: [UnsafeMutablePointer<CChar>?] = [start, nil]
        guard let walk = fts_open(&paths, FTS_PHYSICAL | FTS_NOCHDIR, nil) else { return false }
        defer { fts_close(walk) }
        var complete = true
        errno = 0
        while let entry = fts_read(walk) {
            switch Int32(entry.pointee.fts_info) {
            case FTS_F:
                visit(String(String(cString: entry.pointee.fts_path).dropFirst(root.count + 1)), entry.pointee.fts_statp.pointee)
            case FTS_DNR, FTS_ERR, FTS_NS:
                // Gone while looking is no failure: a running drive's cache changes all the time.
                if entry.pointee.fts_errno != ENOENT { complete = false }
            default: break
            }
            errno = 0
        }
        return complete && errno == 0
    }
}
