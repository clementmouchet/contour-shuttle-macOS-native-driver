import Darwin
import Foundation
import Security

/// The user-space USB driver is part of the app bundle. Installation copies that signed bundle.
struct DriverInstaller {
    static let applicationName = "Shuttle OSS.app"
    static let userApplications = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Applications", isDirectory: true)

    let source: URL
    var applicationsDirectory = Self.userApplications

    var destination: URL {
        applicationsDirectory.appendingPathComponent(Self.applicationName, isDirectory: true)
    }

    var isRunningFromApplications: Bool {
        let current = source.resolvingSymlinksInPath().standardizedFileURL
        let places = [URL(fileURLWithPath: "/Applications", isDirectory: true), Self.userApplications]
        return places.contains { directory in
            let components = directory.resolvingSymlinksInPath().standardizedFileURL.pathComponents
            return current.pathComponents.count > components.count
                && current.pathComponents.starts(with: components)
        }
    }

    var destinationExists: Bool {
        destination.withUnsafeFileSystemRepresentation { path in
            guard let path else { return false }
            var info = stat()
            return lstat(path, &info) == 0 || errno == EACCES
        }
    }

    /// An existing app can be reopened if it has the same code identity as the current build.
    func existingDriver() throws -> URL {
        let reference = try checkedCode(at: source)
        let existing = try checkedCode(at: destination)
        guard try codeIdentity(reference) == codeIdentity(existing) else { throw Failure.occupied(destination) }
        return destination
    }

    func install() throws -> URL {
        let reference = try checkedCode(at: source)
        guard !destinationExists else { throw Failure.occupied(destination) }
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: applicationsDirectory, withIntermediateDirectories: true)

        // Stage on the same volume, then publish with a rename that refuses to overwrite any item.
        let stagingDirectory = applicationsDirectory.appendingPathComponent(".ShuttleOSS-\(UUID())", isDirectory: true)
        try fileManager.createDirectory(at: stagingDirectory, withIntermediateDirectories: false,
                                        attributes: [.posixPermissions: 0o700])
        defer { try? fileManager.removeItem(at: stagingDirectory) }

        let staged = stagingDirectory.appendingPathComponent(Self.applicationName, isDirectory: true)
        try fileManager.copyItem(at: source, to: staged)
        let copied = try checkedCode(at: staged)
        guard try codeIdentity(reference) == codeIdentity(copied) else { throw Failure.invalidSignature(staged) }

        let issue = staged.withUnsafeFileSystemRepresentation { from in
            destination.withUnsafeFileSystemRepresentation { to -> Int32 in
                guard let from, let to else { return EINVAL }
                return renamex_np(from, to, UInt32(RENAME_EXCL)) == 0 ? 0 : errno
            }
        }
        if issue == EEXIST { throw Failure.occupied(destination) }
        if issue != 0 { throw POSIXError(POSIXErrorCode(rawValue: issue) ?? .EIO) }
        return destination
    }

    private func checkedCode(at url: URL) throws -> SecStaticCode {
        guard let resourceValues = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey]),
              resourceValues.isSymbolicLink == false, resourceValues.isDirectory == true,
              let identifier = Bundle(url: source)?.bundleIdentifier,
              Bundle(url: url)?.bundleIdentifier == identifier else { throw Failure.occupied(url) }

        var code: SecStaticCode?
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess,
              let code, SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess else {
            throw Failure.invalidSignature(url)
        }
        return code
    }

    private func codeIdentity(_ code: SecStaticCode) throws -> Data {
        var information: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(code, flags, &information) == errSecSuccess,
              let identity = (information as? [String: Any])?[kSecCodeInfoUnique as String] as? Data else {
            throw Failure.missingIdentity
        }
        return identity
    }

    private enum Failure: LocalizedError {
        case occupied(URL)
        case invalidSignature(URL)
        case missingIdentity

        var errorDescription: String? {
            switch self {
            case .occupied(let url):
                String(localized: "An existing item at \(url.path) cannot be used as this driver. Choose a different location for that item before installing.")
            case .invalidSignature(let url):
                String(localized: "The app at \(url.path) has an invalid code signature.")
            case .missingIdentity:
                String(localized: "The app’s code identity could not be verified.")
            }
        }
    }
}
