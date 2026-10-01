import Foundation

public struct GitCommit: Sendable, Equatable, Identifiable {
    public let id: String
    public let hash: String
    public let message: String
    public let author: String
    public let date: Date

    public init(hash: String, message: String, author: String, date: Date) {
        self.id = hash
        self.hash = hash
        self.message = message
        self.author = author
        self.date = date
    }
}

public struct GitStatus: Sendable, Equatable {
    public var hasChanges: Bool
    public var modifiedFiles: [String]
    public var untrackedFiles: [String]
    public var stagedFiles: [String]

    public init(hasChanges: Bool = false, modifiedFiles: [String] = [], untrackedFiles: [String] = [], stagedFiles: [String] = []) {
        self.hasChanges = hasChanges
        self.modifiedFiles = modifiedFiles
        self.untrackedFiles = untrackedFiles
        self.stagedFiles = stagedFiles
    }
}

public enum GitSyncError: Error, Equatable {
    case notAGitRepo
    case commandFailed(String)
}

public final class GitSync: @unchecked Sendable {
    private let directory: URL

    public init(directory: URL) {
        self.directory = directory.resolvingSymlinksInPath()
    }

    public func initRepo() throws {
        _ = try run(["init"])
    }

    public func config(user: String, email: String) throws {
        _ = try run(["config", "user.name", user])
        _ = try run(["config", "user.email", email])
    }

    public func addAndCommit(message: String) throws {
        _ = try run(["add", "-A"])
        _ = try run(["commit", "-m", message])
    }

    public func log(limit: Int) throws -> [GitCommit] {
        guard FileManager.default.fileExists(atPath: directory.appendingPathComponent(".git").path) else {
            throw GitSyncError.notAGitRepo
        }
        let separator = "___COMMIT_SEP___"
        let output = try run(["log", "--format=\(separator)%H|%an|%ad|%s", "--date=iso", "-\(limit)"])
        let lines = output.split(separator: "\n").map(String.init).filter { !$0.isEmpty }

        var commits: [GitCommit] = []
        for line in lines {
            guard line.hasPrefix(separator) else { continue }
            let entry = String(line.dropFirst(separator.count))
            let parts = entry.split(separator: "|", maxSplits: 3).map(String.init)
            guard parts.count == 4 else { continue }
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
            let date = formatter.date(from: parts[2]) ?? Date()
            commits.append(GitCommit(hash: parts[0], message: parts[3], author: parts[1], date: date))
        }
        return commits
    }

    public func status() throws -> GitStatus {
        guard FileManager.default.fileExists(atPath: directory.appendingPathComponent(".git").path) else {
            throw GitSyncError.notAGitRepo
        }
        let output = try run(["status", "--porcelain"])
        let lines = output.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
        var modified: [String] = []
        var untracked: [String] = []
        var staged: [String] = []
        for line in lines {
            let indexStatus = line.prefix(2)
            let file = String(line.dropFirst(3))
            if indexStatus == "??" {
                untracked.append(file)
            } else if indexStatus == " M" {
                modified.append(file)
            } else if indexStatus == "A " || indexStatus == "M " {
                staged.append(file)
            } else if indexStatus.contains("M") {
                modified.append(file)
            }
        }
        return GitStatus(
            hasChanges: !lines.isEmpty,
            modifiedFiles: modified,
            untrackedFiles: untracked,
            stagedFiles: staged
        )
    }

    private func run(_ args: [String]) throws -> String {
        let process = Process()
        process.currentDirectoryURL = directory
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = args

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        let env = ProcessInfo.processInfo.environment
        var gitEnv = env
        gitEnv["GIT_COMMITTER_NAME"] = "Test"
        gitEnv["GIT_COMMITTER_EMAIL"] = "test@example.com"
        process.environment = gitEnv

        try process.run()
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let output = String(data: outData, encoding: .utf8) ?? ""
        let stderr = String(data: errData, encoding: .utf8) ?? ""

        if process.terminationStatus != 0 {
            throw GitSyncError.commandFailed("\(args.joined(separator: " ")): \(stderr) \(output)")
        }

        return output
    }
}
