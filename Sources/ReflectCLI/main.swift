import Foundation
import Reflect

@main
struct ReflectCLIEntrypoint {
    static func main() async {
        await run()
    }

    @MainActor
    static func run() {
        do {
            let output = try ReflectCLI.run(Array(CommandLine.arguments.dropFirst()))
            if !output.isEmpty {
                print(output)
            }
            exit(0)
        } catch let error as ReflectCLI.CLIError {
            FileHandle.standardError.write(Data("reflect: \(error)\n".utf8))
            exit(1)
        } catch {
            FileHandle.standardError.write(Data("reflect: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
}
