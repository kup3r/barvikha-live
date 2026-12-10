import Foundation

enum ExternalClient {
    static let downloadURL = URL(string: "https://resa-mp.com/download?platform=ios")!

    static func joinLink(for server: Server) -> URL? {
        let octets = server.host.split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4, (1...65535).contains(server.port),
              octets.allSatisfy({ part in
                  !part.isEmpty && part.count <= 3 && part.utf8.allSatisfy({ (48...57).contains($0) }) &&
                  Int(part).map({ (0...255).contains($0) }) == true
              }) else { return nil }
        var components = URLComponents()
        components.scheme = "resa"
        components.host = "connect"
        // The official join page sends these fields only; the nickname stays in ReSA.
        components.queryItems = [URLQueryItem(name: "host", value: server.host),
                                 URLQueryItem(name: "port", value: String(server.port))]
        return components.url
    }
}
