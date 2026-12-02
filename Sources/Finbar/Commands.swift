import Foundation
import FinbarCore

/// Command-line commands that do not start the app.
enum Commands {
    static func loadConfig(_ store: ConfigStore) -> FinbarConfig {
        do {
            return try store.loadOrCreate()
        } catch {
            fail("\(error)")
        }
    }

    /// `finbar send <state>`: asks the running app to show a state.
    static func send(state: String) -> Int32 {
        let config = loadConfig(ConfigStore(paths: .standard()))
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(config.port)/event")!, timeoutInterval: 3)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("generic", forHTTPHeaderField: "X-Finbar-Source")
        if config.requireToken { request.setValue(config.token, forHTTPHeaderField: "X-Finbar-Token") }
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["state": state, "session": "cli"])

        let done = DispatchSemaphore(value: 0)
        var status = -1
        var failure: String?
        URLSession.shared.dataTask(with: request) { _, response, error in
            status = (response as? HTTPURLResponse)?.statusCode ?? -1
            failure = error?.localizedDescription
            done.signal()
        }.resume()
        done.wait()

        switch status {
        case 204:
            print("Sent '\(state)'.")
            return 0
        case -1:
            FileHandle.standardError.write(Data("error: Finbar is not running on port \(config.port) (\(failure ?? "no response")).\n".utf8))
            return 1
        default:
            FileHandle.standardError.write(Data("error: Finbar answered HTTP \(status).\n".utf8))
            return 1
        }
    }
}
